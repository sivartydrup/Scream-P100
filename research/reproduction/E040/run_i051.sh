#!/bin/bash
# I051: chunk-aligned serving resume on the production fixture.
#
# A (a-seg):  FNX_SEG_ALL=1 on both arms. The cold read prefills in segments ending at
#             every message boundary, so its state at the cached 8,149/32,663 boundary
#             comes from the same segment as the base checkpoint; the resumed tail then
#             uses the same message-boundary segments through the production windows.
# B (b-align): FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1 on both arms. Checkpoints on every
#             absolute FNX_PF_ROWS=4096 boundary; the resume prefers the last aligned
#             checkpoint (4,096 at 8K; 28,672 at 32K when run) and re-reads the rest.
#
# Gate: bitwise (max |dlogit| 0, KL 0 at every step of both declared paths).
# usage: bash run_i051.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail

ROOT=${1:?usage: run_i051.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-19200}
HERE=$(cd "$(dirname "$0")" && pwd)
WT_ENGINE=${WT_ENGINE:-/home/trav/p100-research/i051}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
PY=${PY:-python3}
PYV=${PYV:-$STRATA_DIR/.venv/bin/python}
MATRIX_A=${MATRIX_A:-$ROOT/a-seg}
MATRIX_B=${MATRIX_B:-$ROOT/b-align}

mkdir -p "$ROOT" "$MATRIX_A" "$MATRIX_B"
[ -x "$EXE" ] || { echo "missing I051 binary $EXE" >&2; exit 1; }
got=$(sha256sum "$EXE" | cut -d' ' -f1)
if [ -n "${EXPECT_SHA:-}" ] && [ "$got" != "$EXPECT_SHA" ]; then
  echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1
fi
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
{
  echo "# I051 preflight $(date -Is)"
  echo "engine_worktree=$WT_ENGINE head=$(git -C "$WT_ENGINE" rev-parse HEAD)"
  echo "exe=$EXE sha256=$got"
  echo "placement_sha256=$(sha256sum "$PLACEMENT" | cut -d' ' -f1)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
} > "$ROOT/preflight.txt" 2>&1

# production natural paths (the arms' own I048/I049 answers, padded with newlines)
cat > "$ROOT/paths-8k.json" <<'JSON'
{"paths": [
  {"id": "control", "tokens": [16, 198, 198, 198, 198], "source": "1", "arm": "control"},
  {"id": "reuse", "tokens": [18, 19, 22, 198, 198], "source": "347", "arm": "reuse"}
]}
JSON
cat > "$ROOT/paths-32k.json" <<'JSON'
{"paths": [
  {"id": "control", "tokens": [19, 19, 22, 198, 198], "source": "447", "arm": "control"},
  {"id": "reuse", "tokens": [19, 18, 22, 198, 198], "source": "437", "arm": "reuse"}
]}
JSON

n=0
valid() {
  "$PY" - "$1" <<'PY'
import json, sys
try:
    sys.exit(0 if json.load(open(sys.argv[1])).get("valid") else 1)
except Exception:
    sys.exit(1)
PY
}
check_idle() {
  local busy
  busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$busy" ] || { echo "cards busy before arm: $busy" >&2; exit 1; }
}
run_one() {
  local matrix=$1 paths=$2 scenario=$3 stratum=$4 arm=$5 extra=${6:-}
  local obs="$matrix/$scenario/$stratum/$arm"
  if [ "${RESUME:-1}" = "1" ] && [ -f "$obs/result.json" ] && valid "$obs/result.json"; then
    echo "=== $(date -Is) $scenario/$stratum/$arm ($matrix) already valid; skip"; return 0
  fi
  check_idle
  local port=$((PORT_BASE + n)); n=$((n + 1))
  echo "=== $(date -Is) matrix=$matrix scenario=$scenario stratum=$stratum arm=$arm port=$port extra=$extra"
  set +e
  # shellcheck disable=SC2086
  "$PY" "$HERE/i050_matrix.py" --worktree "$WT_ENGINE" --exe "$EXE" --out-root "$matrix" \
    --strata-dir "$STRATA_DIR" --shared-profile "$SHARED_PROFILE" --placement "$PLACEMENT" \
    --scenario "$scenario" --stratum "$stratum" --arm "$arm" --port "$port" \
    --logit-trajectory --paths-spec "$paths" $extra \
    2>&1 | tee "$matrix/${scenario}-${stratum}-${arm}.log"
  local rc=${PIPESTATUS[0]}
  set -e
  echo "--- $(date -Is) exit=$rc"
  sleep 8
}

# A: message-boundary segments, production read path
run_one "$MATRIX_A" "$ROOT/paths-8k.json"  branch 8k  reuse \
  "--extra-env FNX_SEG_ALL=1 --expect-cache-n 8149"
run_one "$MATRIX_A" "$ROOT/paths-8k.json"  branch 8k  control \
  "--extra-env FNX_SEG_ALL=1"
run_one "$MATRIX_A" "$ROOT/paths-32k.json" branch 32k reuse \
  "--extra-env FNX_SEG_ALL=1 --expect-cache-n 32663"
run_one "$MATRIX_A" "$ROOT/paths-32k.json" branch 32k control \
  "--extra-env FNX_SEG_ALL=1"

# B: aligned checkpoints, 8K first
run_one "$MATRIX_B" "$ROOT/paths-8k.json" branch 8k reuse \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --expect-cache-n 4096"
run_one "$MATRIX_B" "$ROOT/paths-8k.json" branch 8k control \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1"

# B 32K: the aligned set stores more checkpoints, so this arm raises the
# conversation cache from the shared 2,000 MiB to 6,000 MiB (declared profile diff)
if [ "${WITH_B32:-1}" = "1" ]; then
  run_one "$MATRIX_B" "$ROOT/paths-32k.json" branch 32k reuse \
    "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --expect-cache-n 28672 --cache-mib 6000"
  run_one "$MATRIX_B" "$ROOT/paths-32k.json" branch 32k control \
    "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --cache-mib 6000"
fi

"$PYV" "$HERE/i050_compare.py" --root "$MATRIX_A" --label "I051 A seg-all" > "$ROOT/compare-a.log" 2>&1 || true
"$PYV" "$HERE/i050_compare.py" --root "$MATRIX_B" --label "I051 B ckpt-align" > "$ROOT/compare-b.log" 2>&1 || true
"$PYV" "$HERE/s4_manifest.py" --root "$ROOT" > /dev/null 2>&1 || true
echo "i051 done $(date -Is)" > "$ROOT/DONE"

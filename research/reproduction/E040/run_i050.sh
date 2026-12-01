#!/bin/bash
# I050: natural-continuation trajectory (production fixture) and chunk-aligned
# resume (corpus nudged so the base message boundary is 8192/32768 tokens).
#
# The continuation paths are each arm's own greedy answer tokens from I048/I049,
# padded with newline tokens to five tokens (six dumps including step 0):
#   8K  control 1 -> 16,198,198,198,198 ; reuse 347 -> 18,19,22,198,198
#   32K control 447 -> 19,19,22,198,198 ; reuse 437 -> 19,18,22,198,198
# Every arm receives every path. Both matrices use the I048 diagnostic binary.
#
# usage: bash run_i050.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail

ROOT=${1:?usage: run_i050.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-19100}
HERE=$(cd "$(dirname "$0")" && pwd)
WT_ENGINE=${WT_ENGINE:-/home/trav/p100-research/i048}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
EXPECT_SHA=${EXPECT_SHA:-88c5da641edc35d5b303806386a6789c20776aa69ca040a773ba62a50d604b7d}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
PY=${PY:-python3}
PYV=${PYV:-$STRATA_DIR/.venv/bin/python}
MATRIX_N=${MATRIX_N:-$ROOT/r01}
MATRIX_S=${MATRIX_S:-$ROOT/aligned}
ALIGNED_8K_CHARS=${ALIGNED_8K_CHARS:-29356}
ALIGNED_32K_CHARS=${ALIGNED_32K_CHARS:-105881}

mkdir -p "$ROOT"
[ -x "$EXE" ] || { echo "missing I048 binary $EXE" >&2; exit 1; }
got=$(sha256sum "$EXE" | cut -d' ' -f1)
[ "$got" = "$EXPECT_SHA" ] || { echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1; }
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
{
  echo "# I050 preflight $(date -Is)"
  echo "engine_worktree=$WT_ENGINE head=$(git -C "$WT_ENGINE" rev-parse HEAD)"
  echo "exe=$EXE sha256=$got"
  echo "aligned_chars_8k=$ALIGNED_8K_CHARS aligned_chars_32k=$ALIGNED_32K_CHARS"
  echo "placement_sha256=$(sha256sum "$PLACEMENT" | cut -d' ' -f1)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
} > "$ROOT/preflight.txt" 2>&1

# path specs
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

# Matrix N: natural continuation, production fixture (measured 8201/32715 tokens)
run_one "$MATRIX_N" "$ROOT/paths-8k.json"  branch   8k  reuse
run_one "$MATRIX_N" "$ROOT/paths-8k.json"  branch   8k  control
run_one "$MATRIX_N" "$ROOT/paths-32k.json" branch   32k reuse
run_one "$MATRIX_N" "$ROOT/paths-32k.json" branch   32k control
run_one "$MATRIX_N" "$ROOT/paths-8k.json"  rollback 8k  reuse
run_one "$MATRIX_N" "$ROOT/paths-8k.json"  rollback 8k  control

# Matrix S: chunk-aligned resume; the base message boundary is a 4096-row multiple.
# FNX_READ_WINDOWS=0 on both arms: the resumed 46-row tail would otherwise take the
# decode-window shortcut while the cold read's same 46 rows are the last chunk of a
# prompt-path segment. The bitwise gate compares the same arithmetic path.
run_one "$MATRIX_S" "$ROOT/paths-8k.json"  branch 8k  reuse \
  "--chars $ALIGNED_8K_CHARS --expect-cache-n 8192 --extra-env FNX_READ_WINDOWS=0"
run_one "$MATRIX_S" "$ROOT/paths-8k.json"  branch 8k  control \
  "--chars $ALIGNED_8K_CHARS --extra-env FNX_READ_WINDOWS=0"
run_one "$MATRIX_S" "$ROOT/paths-32k.json" branch 32k reuse \
  "--chars $ALIGNED_32K_CHARS --expect-cache-n 32768 --extra-env FNX_READ_WINDOWS=0"
run_one "$MATRIX_S" "$ROOT/paths-32k.json" branch 32k control \
  "--chars $ALIGNED_32K_CHARS --extra-env FNX_READ_WINDOWS=0"

"$PYV" "$HERE/i050_compare.py" --root "$MATRIX_N" --label production > "$ROOT/compare-r01.log" 2>&1 || true
"$PYV" "$HERE/i050_compare.py" --root "$MATRIX_S" --label aligned > "$ROOT/compare-aligned.log" 2>&1 || true
"$PYV" "$HERE/s4_manifest.py" --root "$ROOT" > /dev/null 2>&1 || true
echo "i050 done $(date -Is)" > "$ROOT/DONE"

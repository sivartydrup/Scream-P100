#!/bin/bash
# I055: minimal aligned-checkpoint retention.
#
# FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1 on both arms; the I055 build keeps only the
# last aligned boundary before the body plus one older (FNX_CKPT_ALIGN_OLD=1), while
# every aligned boundary remains a segment boundary (I054's chunk shape). The arms
# run at the shared 2,000 MiB conversation cache, the target for 32K.
#
# Gate: bitwise vs the stock I050 cold read at 8K/32K; 32K parked bytes <= 2,000 MiB
# with no eviction; TTFT below the full read.
# usage: bash run_i055.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail

ROOT=${1:?usage: run_i055.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-19400}
HERE=$(cd "$(dirname "$0")" && pwd)
WT_ENGINE=${WT_ENGINE:-/home/trav/p100-research/i055}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
STOCK=${STOCK:-/home/trav/p100-research/artifacts/I050/r01}
PY=${PY:-python3}
PYV=${PYV:-$STRATA_DIR/.venv/bin/python}
MATRIX=${MATRIX:-$ROOT/fix}

mkdir -p "$ROOT" "$MATRIX"
[ -x "$EXE" ] || { echo "missing I055 binary $EXE" >&2; exit 1; }
got=$(sha256sum "$EXE" | cut -d' ' -f1)
if [ -n "${EXPECT_SHA:-}" ] && [ "$got" != "$EXPECT_SHA" ]; then
  echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1
fi
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
{
  echo "# I055 preflight $(date -Is)"
  echo "engine_worktree=$WT_ENGINE head=$(git -C "$WT_ENGINE" rev-parse HEAD)"
  echo "exe=$EXE sha256=$got"
  echo "placement_sha256=$(sha256sum "$PLACEMENT" | cut -d' ' -f1)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
} > "$ROOT/preflight.txt" 2>&1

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

# last aligned + one older, shared 2,000 MiB cache
run_one "$MATRIX" "$ROOT/paths-8k.json" branch 8k reuse \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --expect-cache-n 4096"
run_one "$MATRIX" "$ROOT/paths-8k.json" branch 8k control \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1"
run_one "$MATRIX" "$ROOT/paths-32k.json" branch 32k reuse \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --expect-cache-n 28672"
run_one "$MATRIX" "$ROOT/paths-32k.json" branch 32k control \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1"

# optional last-only revision at 32K (run with LAST_ONLY=1 if the last+older set evicts)
if [ "${LAST_ONLY:-0}" = "1" ]; then
  ML=$ROOT/fix-last
  mkdir -p "$ML"
  run_one "$ML" "$ROOT/paths-32k.json" branch 32k reuse \
    "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_OLD=0 --expect-cache-n 28672"
  run_one "$ML" "$ROOT/paths-32k.json" branch 32k control \
    "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_OLD=0"
  "$PYV" "$HERE/i051_stock.py" --stock "$STOCK" --root "$ROOT" --cells fix-last:32k \
    > "$ROOT/compare-stock-last.log" 2>&1 || true
fi

"$PYV" "$HERE/i050_compare.py" --root "$MATRIX" --label "I055 minimal aligned checkpoints" > "$ROOT/compare-fix.log" 2>&1 || true
"$PYV" "$HERE/i051_stock.py" --stock "$STOCK" --root "$ROOT" --cells fix:8k,fix:32k \
  > "$ROOT/compare-stock.log" 2>&1 || true
"$PYV" "$HERE/s4_manifest.py" --root "$ROOT" > /dev/null 2>&1 || true
echo "i055 done $(date -Is)" > "$ROOT/DONE"

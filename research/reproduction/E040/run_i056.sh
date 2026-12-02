#!/bin/bash
# I056: adaptive aligned retention / last-only headroom at 32K.
#
# 1. last32:  the normal 32K branch with FNX_CKPT_ALIGN_OLD=0 (last aligned checkpoint
#    only), at the shared 2,000 MiB cache; expects cache_n 28,672, stock-bitwise, and
#    the parked bytes with one fewer state.
# 2. br-outer / br-last: a branch prompt that shares only 26,094 tokens with the 32K
#    base (corpus truncated to 87,500 chars + BASE_ASK), so the base checkpoints
#    16,384 / 24,576 / 28,672 straddle the shared prefix. OLD=1 resumes at 24,576;
#    OLD=0 falls back to 16,384 (the FNX_CKPT_EVERY aligned checkpoint). Both must be
#    bitwise with their own cold read; the TTFT delta is the older checkpoint's value.
#
# Gate: bitwise reuse vs control in all cells; normal last-only stock-bitwise;
# 32K last-only parked bytes <= 95% of 2,000 MiB; no eviction.
# usage: bash run_i056.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail

ROOT=${1:?usage: run_i056.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-19500}
HERE=$(cd "$(dirname "$0")" && pwd)
WT_ENGINE=${WT_ENGINE:-/home/trav/p100-research/i055}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
STOCK=${STOCK:-/home/trav/p100-research/artifacts/I050/r01}
PY=${PY:-python3}
PYV=${PYV:-$STRATA_DIR/.venv/bin/python}
BRANCH_CHARS=${BRANCH_CHARS:-87500}   # shared prefix ~26,094 tokens (tokenizer calibration)

mkdir -p "$ROOT"
[ -x "$EXE" ] || { echo "missing I055 binary $EXE" >&2; exit 1; }
got=$(sha256sum "$EXE" | cut -d' ' -f1)
if [ -n "${EXPECT_SHA:-}" ] && [ "$got" != "$EXPECT_SHA" ]; then
  echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1
fi
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
{
  echo "# I056 preflight $(date -Is)"
  echo "engine_worktree=$WT_ENGINE head=$(git -C "$WT_ENGINE" rev-parse HEAD)"
  echo "exe=$EXE sha256=$got"
  echo "branch_chars=$BRANCH_CHARS"
  echo "placement_sha256=$(sha256sum "$PLACEMENT" | cut -d' ' -f1)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
} > "$ROOT/preflight.txt" 2>&1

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
  local matrix=$1 scenario=$2 stratum=$3 arm=$4 extra=${5:-}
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
    --branch-chars "$BRANCH_CHARS" --logit-trajectory --paths-spec "$ROOT/paths-32k.json" $extra \
    2>&1 | tee "$matrix/${scenario}-${stratum}-${arm}.log"
  local rc=${PIPESTATUS[0]}
  set -e
  echo "--- $(date -Is) exit=$rc"
  sleep 8
}

# normal 32K, last aligned checkpoint only
run_one "$ROOT/last32" branch 32k reuse \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_OLD=0 --expect-cache-n 28672"
run_one "$ROOT/last32" branch 32k control \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_OLD=0"

# branch shared prefix 26,094: last + older resumes at 24,576
run_one "$ROOT/br-outer" branch_trunc 32k reuse \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --expect-cache-n 24576"
run_one "$ROOT/br-outer" branch_trunc 32k control \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1"

# same branch, last only: falls back to the 16,384 aligned checkpoint
run_one "$ROOT/br-last" branch_trunc 32k reuse \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_OLD=0 --expect-cache-n 16384"
run_one "$ROOT/br-last" branch_trunc 32k control \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_OLD=0"

"$PYV" "$HERE/i050_compare.py" --root "$ROOT/last32" --label "I056 last-only normal 32K" > "$ROOT/compare-last32.log" 2>&1 || true
"$PYV" "$HERE/i050_compare.py" --root "$ROOT/br-outer" --label "I056 branch last+older" > "$ROOT/compare-outer.log" 2>&1 || true
"$PYV" "$HERE/i050_compare.py" --root "$ROOT/br-last" --label "I056 branch last-only" > "$ROOT/compare-last.log" 2>&1 || true
"$PYV" "$HERE/i051_stock.py" --stock "$STOCK" --root "$ROOT" --cells last32:32k > "$ROOT/compare-stock.log" 2>&1 || true
"$PYV" "$HERE/s4_manifest.py" --root "$ROOT" > /dev/null 2>&1 || true
echo "i056 done $(date -Is)" > "$ROOT/DONE"

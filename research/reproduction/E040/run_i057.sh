#!/bin/bash
# I057: budget-aware aligned retention.
#
# FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1 FNX_CKPT_ALIGN_ADAPT=1 FNX_CKPT_ALIGN_MARGIN=5.
# The read still creates the older aligned checkpoint; at park the engine keeps it only
# when the projected bytes (full state + all checkpoints) fit the budget less 5%, and
# otherwise prunes it (the last aligned, message and FNX_CKPT_EVERY checkpoints stay).
#
#   adapt2g    normal 32K, shared 2,000 MiB: expected drop (1,729,540,096 B, 82.5%)
#   adapt3g    normal 32K, 3,000 MiB:        expected keep (2,075,406,336 B, 65.9%)
#   adapt3g-br the 26,094-token branch, 3,000 MiB: expected keep, resume 24,576
#
# Gate: bitwise reuse vs control; normal cells stock-bitwise; no eviction; 2,000 MiB
# margin >=5%; the retention log records kept/dropped.
# usage: bash run_i057.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail

ROOT=${1:?usage: run_i057.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-19600}
HERE=$(cd "$(dirname "$0")" && pwd)
WT_ENGINE=${WT_ENGINE:-/home/trav/p100-research/i057}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
STOCK=${STOCK:-/home/trav/p100-research/artifacts/I050/r01}
PY=${PY:-python3}
PYV=${PYV:-$STRATA_DIR/.venv/bin/python}
BRANCH_CHARS=${BRANCH_CHARS:-87500}

mkdir -p "$ROOT"
[ -x "$EXE" ] || { echo "missing I057 binary $EXE" >&2; exit 1; }
got=$(sha256sum "$EXE" | cut -d' ' -f1)
if [ -n "${EXPECT_SHA:-}" ] && [ "$got" != "$EXPECT_SHA" ]; then
  echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1
fi
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
{
  echo "# I057 preflight $(date -Is)"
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

mkdir -p "$ROOT/adapt2g/branch/32k" "$ROOT/adapt3g/branch/32k" "$ROOT/adapt3g-br/branch_trunc/32k"
ADAPT="--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_ADAPT=1 --extra-env FNX_CKPT_ALIGN_MARGIN=5"

# 2,000 MiB: the projection exceeds the 95% limit, so the older checkpoint is dropped
run_one "$ROOT/adapt2g" branch 32k reuse "$ADAPT --expect-cache-n 28672"
run_one "$ROOT/adapt2g" branch 32k control "$ADAPT"

# 3,000 MiB: the same projection fits, so the older checkpoint is kept
run_one "$ROOT/adapt3g" branch 32k reuse "$ADAPT --expect-cache-n 28672 --cache-mib 3000"
run_one "$ROOT/adapt3g" branch 32k control "$ADAPT --cache-mib 3000"

# 3,000 MiB branch between 16,384 and 24,576: the kept older resumes at 24,576
run_one "$ROOT/adapt3g-br" branch_trunc 32k reuse "$ADAPT --expect-cache-n 24576 --cache-mib 3000"
run_one "$ROOT/adapt3g-br" branch_trunc 32k control "$ADAPT --cache-mib 3000"

# Revision (I057-r01): the exact projection is 1,319 MiB, not the transient 1,979 MiB, so 2,000 MiB
# keeps the older. 1,300 MiB is below the 95% limit and exercises the drop path; the resume stays at
# the last aligned checkpoint (28,672) and should remain bitwise.
if [ "${RUN_13G:-1}" = "1" ]; then
  mkdir -p "$ROOT/adapt13g/branch/32k"
  run_one "$ROOT/adapt13g" branch 32k reuse "$ADAPT --expect-cache-n 28672 --cache-mib 1300"
  run_one "$ROOT/adapt13g" branch 32k control "$ADAPT --cache-mib 1300"
  "$PYV" "$HERE/i050_compare.py" --root "$ROOT/adapt13g" --label "I057 adaptive 1.3G" > "$ROOT/compare-13g.log" 2>&1 || true
fi

"$PYV" "$HERE/i050_compare.py" --root "$ROOT/adapt2g" --label "I057 adaptive 2G" > "$ROOT/compare-2g.log" 2>&1 || true
"$PYV" "$HERE/i050_compare.py" --root "$ROOT/adapt3g" --label "I057 adaptive 3G" > "$ROOT/compare-3g.log" 2>&1 || true
"$PYV" "$HERE/i050_compare.py" --root "$ROOT/adapt3g-br" --label "I057 adaptive 3G branch" > "$ROOT/compare-br.log" 2>&1 || true
"$PYV" "$HERE/i051_stock.py" --stock "$STOCK" --root "$ROOT" --cells adapt2g:32k,adapt3g:32k,adapt13g:32k \
  > "$ROOT/compare-stock.log" 2>&1 || true
"$PYV" "$HERE/s4_manifest.py" --root "$ROOT" > /dev/null 2>&1 || true
echo "i057 done $(date -Is)" > "$ROOT/DONE"

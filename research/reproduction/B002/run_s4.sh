#!/bin/bash
# B002 S4: two predeclared cells on engine 06845f0b (I058 tip), learned placement + DYN 15.
#
#   normal32k   normal 32K branch, 2,000 MiB, FNX_CKPT_ALIGN=1 FNX_RESUME_ALIGN=1
#               FNX_CKPT_ALIGN_OLD=0 (last-only); expects cache_n 28,672, stock-transparent,
#               no eviction, exact parked bytes and >=5% effective margin.
#   branch26k   the 26,094-token branch, 3,000 MiB, FNX_CKPT_ALIGN_OLD=1 (last + older);
#               expects cache_n 24,576.
#
# Each cell runs reuse + cold control, one fresh engine load per observation. The gates are
# bitwise reuse/control 12/12, stock transparency (normal32k), no eviction, exact parked
# bytes, and the 2,000 MiB effective margin. The paused I055-I058 adaptive drop cells are
# not run.
# usage: bash run_s4.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail
ROOT=${1:?usage: run_s4.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-19820}
HERE=$(cd "$(dirname "$0")" && pwd)
HARNESS=${HARNESS:-/home/trav/p100-research/e040/research/reproduction/E040}
WT_ENGINE=${WT_ENGINE:-/home/trav/p100-research/b002}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
STOCK=${STOCK:-/home/trav/p100-research/artifacts/I050/r01}
PY=${PY:-python3}
PYV=${PYV:-$STRATA_DIR/.venv/bin/python}
BRANCH_CHARS=${BRANCH_CHARS:-87500}
EXPECT_HEAD=${EXPECT_HEAD:-06845f0b}

[ -x "$EXE" ] || { echo "missing B002 binary $EXE" >&2; exit 1; }
head=$(git -C "$WT_ENGINE" rev-parse HEAD)
case "$head" in "$EXPECT_HEAD"*) ;; *) echo "worktree head $head is not $EXPECT_HEAD" >&2; exit 1 ;; esac
got=$(sha256sum "$EXE" | cut -d' ' -f1)
if [ -n "${EXPECT_SHA:-}" ] && [ "$got" != "$EXPECT_SHA" ]; then
  echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1
fi
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }

mkdir -p "$ROOT/s4"
{
  echo "# B002 S4 preflight $(date -Is)"
  echo "engine_worktree=$WT_ENGINE head=$head"
  echo "exe=$EXE sha256=$got"
  echo "harness=$HARNESS head=$(git -C "$HARNESS/../../.." rev-parse HEAD 2>/dev/null || echo unknown)"
  echo "branch_chars=$BRANCH_CHARS"
  echo "placement_sha256=$(sha256sum "$PLACEMENT" | cut -d' ' -f1)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
} > "$ROOT/s4/preflight.txt" 2>&1

cat > "$ROOT/s4/paths-32k.json" <<'JSON'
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
  local b
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy before arm: $b" >&2; exit 1; }
}
run_one() {
  local matrix=$1 scenario=$2 stratum=$3 arm=$4 extra=${5:-}
  local obs="$matrix/$scenario/$stratum/$arm"
  mkdir -p "$matrix"
  if [ "${RESUME:-1}" = "1" ] && [ -f "$obs/result.json" ] && valid "$obs/result.json"; then
    echo "=== $(date -Is) $scenario/$stratum/$arm ($matrix) already valid; skip"; return 0
  fi
  check_idle
  local port=$((PORT_BASE + n)); n=$((n + 1))
  echo "=== $(date -Is) matrix=$matrix scenario=$scenario stratum=$stratum arm=$arm port=$port extra=$extra"
  set +e
  # shellcheck disable=SC2086
  "$PY" "$HARNESS/i050_matrix.py" --worktree "$WT_ENGINE" --exe "$EXE" --out-root "$matrix" \
    --strata-dir "$STRATA_DIR" --shared-profile "$SHARED_PROFILE" --placement "$PLACEMENT" \
    --scenario "$scenario" --stratum "$stratum" --arm "$arm" --port "$port" \
    --branch-chars "$BRANCH_CHARS" --logit-trajectory --paths-spec "$ROOT/s4/paths-32k.json" $extra \
    2>&1 | tee "$matrix/${scenario}-${stratum}-${arm}.log"
  local rc=${PIPESTATUS[0]}
  set -e
  echo "--- $(date -Is) exit=$rc"
  sleep 8
}

# normal 32K, last aligned checkpoint only, shared 2,000 MiB
run_one "$ROOT/s4/normal32k" branch 32k reuse \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_OLD=0 --expect-cache-n 28672 --cache-mib 2000"
run_one "$ROOT/s4/normal32k" branch 32k control \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_OLD=0 --cache-mib 2000"

# branch shared prefix 26,094, last + older, 3,000 MiB
run_one "$ROOT/s4/branch26k" branch_trunc 32k reuse \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_OLD=1 --expect-cache-n 24576 --cache-mib 3000"
run_one "$ROOT/s4/branch26k" branch_trunc 32k control \
  "--extra-env FNX_CKPT_ALIGN=1 --extra-env FNX_RESUME_ALIGN=1 --extra-env FNX_CKPT_ALIGN_OLD=1 --cache-mib 3000"

"$PYV" "$HARNESS/i050_compare.py" --root "$ROOT/s4/normal32k" --label "B002 normal 32K last-only 2G" \
  > "$ROOT/s4/compare-normal32k.log" 2>&1 || true
"$PYV" "$HARNESS/i050_compare.py" --root "$ROOT/s4/branch26k" --label "B002 26,094 branch older 3G" \
  > "$ROOT/s4/compare-branch26k.log" 2>&1 || true
"$PYV" "$HARNESS/i051_stock.py" --stock "$STOCK" --root "$ROOT/s4" --cells normal32k:32k \
  > "$ROOT/s4/compare-stock.log" 2>&1 || true
"$PYV" "$HARNESS/s4_manifest.py" --root "$ROOT/s4" > /dev/null 2>&1 || true
"$PY" "$(dirname "$0")/analyze_s4.py" --root "$ROOT" | tee "$ROOT/s4/summary-gate.md"
echo "B002 S4 done $(date -Is)" > "$ROOT/s4/DONE"

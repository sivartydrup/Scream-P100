#!/bin/bash
# I049: broader continuation set with the matched read path (FNX_READ_WINDOWS=0) — the I048 cells
# continuations (347...; 1...; V redu....) and six steps each.
#
# usage: bash run_i049.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail

ROOT=${1:?usage: run_i048.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-18900}
HERE=$(cd "$(dirname "$0")" && pwd)
WT_ENGINE=${WT_ENGINE:-/home/trav/p100-research/i048}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
PY=${PY:-python3}
PYV=${PYV:-$STRATA_DIR/.venv/bin/python}
CONTS="18,19,22,198,198;16,198,198,16,198;53,3475,13,198,198"

mkdir -p "$ROOT"
[ -x "$EXE" ] || { echo "missing I049 binary $EXE" >&2; exit 1; }
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
{
  echo "# I049 preflight $(date -Is)"
  echo "engine_worktree=$WT_ENGINE head=$(git -C "$WT_ENGINE" rev-parse HEAD)"
  echo "exe=$EXE sha256=$(sha256sum "$EXE" | cut -d' ' -f1)"
  echo "continuations=$CONTS"
  echo "placement_sha256=$(sha256sum "$PLACEMENT" | cut -d' ' -f1)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
} > "$ROOT/preflight.txt" 2>&1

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
run_one() {
  local scenario=$1 stratum=$2 arm=$3 prompt=$4
  local obs="$ROOT/$scenario/$stratum/$arm"
  if [ "${RESUME:-1}" = "1" ] && [ -f "$obs/result.json" ] && valid "$obs/result.json"; then
    echo "=== $(date -Is) $scenario/$stratum/$arm already valid; skip"; return 0
  fi
  local port=$((PORT_BASE + n)); n=$((n + 1))
  echo "=== $(date -Is) scenario=$scenario stratum=$stratum arm=$arm port=$port prompt=$prompt"
  set +e
  "$PY" "$HERE/i045_matrix.py" --worktree "$WT_ENGINE" --exe "$EXE" --out-root "$ROOT" \
    --strata-dir "$STRATA_DIR" --shared-profile "$SHARED_PROFILE" --placement "$PLACEMENT" \
    --scenario "$scenario" --stratum "$stratum" --arm "$arm" --port "$port" \
    --logit-trajectory --logit-prompt "$prompt" --logit-continuations "$CONTS" --extra-env FNX_READ_WINDOWS=0 \
    2>&1 | tee "$ROOT/${scenario}-${stratum}-${arm}.log"
  local rc=${PIPESTATUS[0]}
  set -e
  echo "--- $(date -Is) exit=$rc"
  sleep 5
}

for s in 8k 32k; do
  if [ "$s" = 8k ]; then prompt=8201; else prompt=32715; fi
  run_one branch "$s" reuse "$prompt"
  run_one branch "$s" control "$prompt"
done
run_one rollback 8k reuse 8201
run_one rollback 8k control 8201
run_one evict 8k reuse 8201
run_one evict 8k control 8201

"$PYV" "$HERE/i048_compare.py" --root "$ROOT" > "$ROOT/compare.log" 2>&1
"$PYV" "$HERE/s4_manifest.py" --root "$ROOT" > /dev/null 2>&1 || true
echo "i048 done $(date -Is)" > "$ROOT/DONE"

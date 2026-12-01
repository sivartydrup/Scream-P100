#!/bin/bash
# I047: later-token logit gate — branch 8K/32K, rollback 8K, eviction 8K; reuse + cold
# control each, with FNX_LOGIT_TRAJECTORY on the measured prompt (steps 0..3: the next
# token, then the fixed continuation 3,4,7).
#
# usage: bash run_i047.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail

ROOT=${1:?usage: run_i047.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-18700}
HERE=$(cd "$(dirname "$0")" && pwd)
WT_ENGINE=${WT_ENGINE:-/home/trav/p100-research/i047}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
PY=${PY:-python3}
PYV=${PYV:-$STRATA_DIR/.venv/bin/python}

mkdir -p "$ROOT"
[ -x "$EXE" ] || { echo "missing trajectory binary $EXE" >&2; exit 1; }
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
{
  echo "# I047 preflight $(date -Is)"
  echo "engine_worktree=$WT_ENGINE head=$(git -C "$WT_ENGINE" rev-parse HEAD)"
  echo "exe=$EXE sha256=$(sha256sum "$EXE" | cut -d' ' -f1)"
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
    --logit-trajectory --logit-prompt "$prompt" --logit-tokens 18,19,22 \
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

"$PYV" "$HERE/i047_compare.py" --root "$ROOT" > "$ROOT/compare.log" 2>&1
"$PYV" "$HERE/s4_manifest.py" --root "$ROOT" > /dev/null 2>&1 || true
echo "i047 done $(date -Is)" > "$ROOT/DONE"

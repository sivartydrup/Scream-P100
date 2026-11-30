#!/bin/bash
# I044: in-process save/reload isolation. One full and one parked observation at 8K and
# 32K with the diagnostic binary (FNX_RELOAD_PROBE), then the comparator and manifest.
#
# usage: bash run_i044.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail

ROOT=${1:?usage: run_i044.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-18400}
HERE=$(cd "$(dirname "$0")" && pwd)
WT_ENGINE=${WT_ENGINE:-/home/trav/p100-research/i044}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
PY=${PY:-python3}
PYV=${PYV:-$STRATA_DIR/.venv/bin/python}

mkdir -p "$ROOT"
[ -x "$EXE" ] || { echo "missing probe binary $EXE" >&2; exit 1; }
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
{
  echo "# I044 preflight $(date -Is)"
  echo "engine_worktree=$WT_ENGINE head=$(git -C "$WT_ENGINE" rev-parse HEAD)"
  echo "harness_worktree=$(cd "$HERE/../../.." && pwd) head=$(git -C "$HERE/../../.." rev-parse HEAD)"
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
  local s=$1 mode=$2
  local obs="$ROOT/$s/pair-01/$mode"
  if [ "${RESUME:-1}" = "1" ] && [ -f "$obs/result.json" ] && valid "$obs/result.json"; then
    echo "=== $(date -Is) $obs already valid; skip"; return 0
  fi
  local port=$((PORT_BASE + n)); n=$((n + 1))
  echo "=== $(date -Is) stratum=$s mode=$mode port=$port"
  set +e
  "$PY" "$HERE/s4_fixture.py" --worktree "$WT_ENGINE" --exe "$EXE" --out-root "$ROOT" \
    --strata-dir "$STRATA_DIR" --shared-profile "$SHARED_PROFILE" --placement "$PLACEMENT" \
    --stratum "$s" --mode "$mode" --pair 1 --port "$port" --reload-probe \
    2>&1 | tee "$ROOT/${s}-${mode}.log"
  local rc=${PIPESTATUS[0]}
  set -e
  echo "--- $(date -Is) exit=$rc"
  sleep 5
}

for s in 8k 32k; do
  for mode in full park; do run_one "$s" "$mode"; done
done

"$PYV" "$HERE/i044_compare.py" --root "$ROOT" > "$ROOT/compare.log" 2>&1
"$PYV" "$HERE/s4_manifest.py" --root "$ROOT" > /dev/null 2>&1 || true
echo "i044 done $(date -Is)" > "$ROOT/DONE"

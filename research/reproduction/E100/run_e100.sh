#!/bin/bash
# E100-r01 S5 baseline: 1/2/4 independent sessions x five repetitions, alternating
# client-count order, one fresh B002 engine load per cell. No engine change.
# usage: bash run_e100.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail
ROOT=${1:?usage: run_e100.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-20000}
HERE=$(cd "$(dirname "$0")" && pwd)
WT=${WT:-/home/trav/p100-research/b002}
EXE=${EXE:-$WT/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
mkdir -p "$ROOT"
[ -x "$EXE" ] || { echo "missing B002 binary $EXE" >&2; exit 1; }
{
  echo "# E100-r01 preflight $(date -Is)"
  echo "worktree=$WT head=$(git -C "$WT" rev-parse HEAD)"
  echo "exe=$EXE sha256=$(sha256sum "$EXE" | cut -d' ' -f1)"
  echo "strata=$STRATA_DIR sha=$(git -C "$STRATA_DIR" rev-parse HEAD)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
} > "$ROOT/preflight.txt" 2>&1

check_idle() {
  local b
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy: $b" >&2; exit 1; }
}
port=$PORT_BASE
n=0
for rep in 1 2 3 4 5; do
  if [ $((rep % 2)) -eq 1 ]; then order="1 2 4"; else order="4 2 1"; fi
  for c in $order; do
    out="$ROOT/cell-$c/rep-$(printf '%02d' "$rep")"
    if [ -f "$out/result.json" ] && python3 - "$out/result.json" <<'PY'
import json, sys
try: sys.exit(0 if json.load(open(sys.argv[1])).get("valid") else 1)
except Exception: sys.exit(1)
PY
    then echo "=== $out already valid; skip"; port=$((port+1)); continue; fi
    check_idle
    echo "=== cell=${c}c rep=$rep port=$port $(date -Is)"
    python3 "$HERE/s5.py" --worktree "$WT" --exe "$EXE" --out-root "$ROOT" --clients "$c" --rep "$rep" \
      --port "$port" --strata-dir "$STRATA_DIR" --shared-profile "$SHARED_PROFILE" --placement "$PLACEMENT" \
      2>&1 | tee "$ROOT/cell-${c}-rep-${rep}.log"
    port=$((port+1))
    sleep 5
  done
done
python3 "$HERE/summarize_e100.py" "$ROOT" | tee "$ROOT/summary.md"
echo "E100-r01 done $(date -Is)" > "$ROOT/DONE"

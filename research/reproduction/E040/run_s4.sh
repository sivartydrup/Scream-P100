#!/bin/bash
# E040 S4 fixed-prefix/replay schedule: two arms (full re-prefill, parked reuse) x five
# alternating pairs x each stratum, one fresh engine load per observation.
#
# usage: bash run_s4.sh ARTIFACT_ROOT [PORT_BASE] [STRATA] [PAIRS]
#   STRATA: "8k,32k" (default), "smoke", or a list
#   PAIRS:  number of pairs per stratum (default 5)
#
# The harness lives in this worktree; the engine runs from ENGINE_WT (default: this
# worktree) with EXE (default: $ENGINE_WT/build/split/strata-split-2). E040 measures the
# I034 stack, so point both at the existing i034 worktree/binary when this branch is a
# harness-only checkout:
#   ENGINE_WT=/home/trav/p100-research/i034 bash run_s4.sh <root>
# SHARED_PROFILE, PLACEMENT and PY may be overridden in the environment.
set -euo pipefail

ROOT=${1:?usage: run_s4.sh ARTIFACT_ROOT [PORT_BASE] [STRATA] [PAIRS]}
PORT_BASE=${2:-18240}
STRATA=${3:-8k,32k}
PAIRS=${4:-5}

HERE=$(cd "$(dirname "$0")" && pwd)
WT=$(cd "$HERE/../../.." && pwd)
WT_ENGINE=${WT_ENGINE:-${ENGINE_WT:-$WT}}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
PY=${PY:-python3}
CONTROL=380f77ab17fb5387cb0c3afc4f752b6fc7d1c47b

mkdir -p "$ROOT"
cd "$WT"

{
  echo "# E040 preflight $(date -Is)"
  echo "harness_worktree=$WT head=$(git rev-parse HEAD) branch=$(git rev-parse --abbrev-ref HEAD)"
  echo "harness_status:"; git status --porcelain=v1
  echo "eng_bench_changes_since_i034=$(git rev-list --count "$CONTROL"..HEAD -- engine bench)"
  echo "engine_worktree=$WT_ENGINE head=$(git -C "$WT_ENGINE" rev-parse HEAD) status=$(git -C "$WT_ENGINE" status --porcelain | wc -l) dirty_files"
  echo "exe=$EXE sha256=$(sha256sum "$EXE" | cut -d' ' -f1)"
  echo "placement=$PLACEMENT sha256=$(sha256sum "$PLACEMENT" | cut -d' ' -f1)"
  echo "strata=$(git -C "$STRATA_DIR" rev-parse HEAD)"
  echo "shared_profile=$(sha256sum "$SHARED_PROFILE")"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.total,memory.used,utilization.gpu,clocks.sm,temperature.gpu,power.draw --format=csv
  echo "mem:"; awk '/MemTotal|MemAvailable|Cached/ {print}' /proc/meminfo
  echo "load:"; cat /proc/loadavg
} > "$ROOT/preflight.txt" 2>&1

busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
[ "$(git rev-list --count "$CONTROL"..HEAD -- engine bench)" = "0" ] || {
  echo "engine/bench sources differ from I034 $CONTROL in $WT: this is not the recorded control stack" >&2; exit 1; }
[ "$(git -C "$WT_ENGINE" rev-parse HEAD)" = "$CONTROL" ] || {
  echo "engine worktree $WT_ENGINE is not at I034 $CONTROL: E040-r01 measures that stack" >&2; exit 1; }
[ -x "$EXE" ] || { echo "engine binary missing: $EXE" >&2; exit 1; }

IFS=',' read -r -a SLIST <<< "$STRATA"
n=0
for s in "${SLIST[@]}"; do
  for p in $(seq 1 "$PAIRS"); do
    # alternate which arm loads first: odd pairs full->park, even pairs park->full
    if (( p % 2 == 1 )); then ORDER=(full park); else ORDER=(park full); fi
    for mode in "${ORDER[@]}"; do
      port=$((PORT_BASE + n)); n=$((n + 1))
      obs="$ROOT/$s/pair-$(printf %02d "$p")/$mode"
      if [ "${RESUME:-1}" = "1" ] && [ -f "$obs/result.json" ] &&
         "$PY" -c "import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get(\"valid\") else 1)" "$obs/result.json"; then
        echo "=== $(date -Is) stratum=$s pair=$p mode=$mode already valid; skip"
        continue
      fi
      log="$ROOT/${s}-pair-$(printf %02d "$p")-${mode}.log"
      echo "=== $(date -Is) stratum=$s pair=$p mode=$mode port=$port -> $log"
      set +e
      "$PY" "$HERE/s4_fixture.py" --worktree "$WT_ENGINE" --exe "$EXE" --out-root "$ROOT" \
        --strata-dir "$STRATA_DIR" --shared-profile "$SHARED_PROFILE" --placement "$PLACEMENT" \
        --stratum "$s" --mode "$mode" --pair "$p" --port "$port" 2>&1 | tee "$log"
      rc=${PIPESTATUS[0]}
      set -e
      echo "--- $(date -Is) stratum=$s pair=$p mode=$mode exit=$rc"
      sleep 5
    done
  done
done

"$PY" "$HERE/s4_summary.py" --root "$ROOT" | tee "$ROOT/summary.log"

#!/bin/bash
# E040 S4 fixed-prefix/replay schedule: two arms (full re-prefill, parked reuse) x five
# alternating pairs x each stratum, one fresh engine load per observation.
#
# usage: bash run_s4.sh ARTIFACT_ROOT [PORT_BASE] [STRATA] [PAIRS]
#   STRATA: "8k,32k" (default), "smoke", or a list
#   PAIRS:  number of pairs per stratum (default 5)
#
# The engine worktree is this script's repository; SHARED_PROFILE and PLACEMENT may be
# overridden in the environment. Each observation writes under
# $ARTIFACT_ROOT/<stratum>/pair-<NN>/<full|park>/ and the summary lands in $ARTIFACT_ROOT.
set -euo pipefail

ROOT=${1:?usage: run_s4.sh ARTIFACT_ROOT [PORT_BASE] [STRATA] [PAIRS]}
PORT_BASE=${2:-18240}
STRATA=${3:-8k,32k}
PAIRS=${4:-5}

HERE=$(cd "$(dirname "$0")" && pwd)
WT=$(cd "$HERE/../../.." && pwd)
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
PY=${PY:-python3}

mkdir -p "$ROOT"
cd "$WT"

{
  echo "# E040 preflight $(date -Is)"
  echo "worktree=$WT head=$(git rev-parse HEAD) branch=$(git rev-parse --abbrev-ref HEAD)"
  echo "status:"; git status --porcelain=v1
  echo "engine_changes_since_i034=$(git rev-list --count 380f77ab17fb5387cb0c3afc4f752b6fc7d1c47b..HEAD -- engine bench)"
  echo "exe=$(sha256sum build/split/strata-split-2 2>/dev/null || echo missing)"
  echo "placement=$(sha256sum "$PLACEMENT")"
  echo "strata=$(git -C "$STRATA_DIR" rev-parse HEAD)"
  echo "shared_profile=$(sha256sum "$SHARED_PROFILE")"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.total,memory.used,utilization.gpu,clocks.sm,temperature.gpu,power.draw --format=csv
  echo "mem:"; awk '/MemTotal|MemAvailable|Cached/ {print}' /proc/meminfo
  echo "load:"; cat /proc/loadavg
} > "$ROOT/preflight.txt" 2>&1

# A busy card invalidates the window; say so before spending a load.
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
[ "$(git rev-list --count 380f77ab17fb5387cb0c3afc4f752b6fc7d1c47b..HEAD -- engine bench)" = "0" ] || {
  echo "engine/bench sources differ from I034 380f77a: this is not the recorded control stack" >&2; exit 1; }

IFS=',' read -r -a SLIST <<< "$STRATA"
n=0
for s in "${SLIST[@]}"; do
  for p in $(seq 1 "$PAIRS"); do
    # alternate which arm loads first: odd pairs full->park, even pairs park->full
    if (( p % 2 == 1 )); then ORDER=(full park); else ORDER=(park full); fi
    for mode in "${ORDER[@]}"; do
      port=$((PORT_BASE + n)); n=$((n + 1))
      log="$ROOT/${s}-pair-$(printf '%02d' "$p")-${mode}.log"
      echo "=== $(date -Is) stratum=$s pair=$p mode=$mode port=$port -> $log"
      set +e
      "$PY" "$HERE/s4_fixture.py" --worktree "$WT" --out-root "$ROOT" --strata-dir "$STRATA_DIR" \
        --shared-profile "$SHARED_PROFILE" --placement "$PLACEMENT" \
        --stratum "$s" --mode "$mode" --pair "$p" --port "$port" 2>&1 | tee "$log"
      rc=${PIPESTATUS[0]}
      set -e
      echo "--- $(date -Is) stratum=$s pair=$p mode=$mode exit=$rc"
      sleep 5
    done
  done
done

"$PY" "$HERE/s4_summary.py" --root "$ROOT" | tee "$ROOT/summary.log"

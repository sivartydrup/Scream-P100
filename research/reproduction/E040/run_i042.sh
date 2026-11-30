#!/bin/bash
# I042 schedule: first-token logit parity, full re-prefill vs parked restore.
#   production profile: 3 alternating pairs at 8K and 3 at 32K
#   matched path (FNX_READ_WINDOWS=0): 1 pair at each depth, under <root>/rw0
# One fresh engine load per observation; the engine's FNX_DUMP_FIRST_LOGITS is passive.
#
# usage: bash run_i042.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail

ROOT=${1:?usage: run_i042.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-18300}
HERE=$(cd "$(dirname "$0")" && pwd)
WT=$(cd "$HERE/../../.." && pwd)
WT_ENGINE=${WT_ENGINE:-${ENGINE_WT:-$WT}}
EXE=${EXE:-$WT_ENGINE/build/split/strata-split-2}
STRATA_DIR=${STRATA_DIR:-/home/trav/inference/scream-flash-next/strata-v0.2.9}
SHARED_PROFILE=${SHARED_PROFILE:-/home/trav/inference/scream-flash-next/profile.json}
PLACEMENT=${PLACEMENT:-/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin}
PY=${PY:-python3}
PY_TOK=${PY_TOK:-$STRATA_DIR/.venv/bin/python}   # strata_tokenizer imports regex, which lives in the Strata venv
CONTROL=380f77ab17fb5387cb0c3afc4f752b6fc7d1c47b

mkdir -p "$ROOT"
cd "$WT"
{
  echo "# I042 preflight $(date -Is)"
  echo "harness_worktree=$WT head=$(git rev-parse HEAD) branch=$(git rev-parse --abbrev-ref HEAD)"
  echo "eng_bench_changes_since_i034=$(git rev-list --count "$CONTROL"..HEAD -- engine bench)"
  echo "engine_worktree=$WT_ENGINE head=$(git -C "$WT_ENGINE" rev-parse HEAD) status=$(git -C "$WT_ENGINE" status --porcelain | wc -l) dirty_files"
  echo "exe=$EXE sha256=$(sha256sum "$EXE" | cut -d' ' -f1)"
  echo "placement=$PLACEMENT sha256=$(sha256sum "$PLACEMENT" | cut -d' ' -f1)"
  echo "strata=$(git -C "$STRATA_DIR" rev-parse HEAD)"
  echo "shared_profile=$(sha256sum "$SHARED_PROFILE")"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.total,memory.used,utilization.gpu,clocks.sm,temperature.gpu,power.draw --format=csv
  echo "mem:"; awk '/MemTotal|MemAvailable|Cached/ {print}' /proc/meminfo
} > "$ROOT/preflight.txt" 2>&1

busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
[ "$(git rev-list --count "$CONTROL"..HEAD -- engine bench)" = "0" ] || { echo "engine/bench differs from I034" >&2; exit 1; }
[ "$(git -C "$WT_ENGINE" rev-parse HEAD)" = "$CONTROL" ] || { echo "engine worktree is not at I034" >&2; exit 1; }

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

run_obs() {   # out-root stratum pair mode extra...
  local root=$1 s=$2 p=$3 mode=$4; shift 4
  local obs="$root/$s/pair-$(printf %02d "$p")/$mode"
  if [ "${RESUME:-1}" = "1" ] && [ -f "$obs/result.json" ] && valid "$obs/result.json"; then
    echo "=== $(date -Is) $obs already valid; skip"; return 0
  fi
  local port=$((PORT_BASE + n)); n=$((n + 1))
  echo "=== $(date -Is) root=$root stratum=$s pair=$p mode=$mode port=$port extra=$*"
  set +e
  "$PY" "$HERE/s4_fixture.py" --worktree "$WT_ENGINE" --exe "$EXE" --out-root "$root" \
    --strata-dir "$STRATA_DIR" --shared-profile "$SHARED_PROFILE" --placement "$PLACEMENT" \
    --stratum "$s" --mode "$mode" --pair "$p" --port "$port" --dump-first-logits "$@" \
    2>&1 | tee "$ROOT/${s}-pair-$(printf %02d "$p")-${mode}$( [ $# -gt 0 ] && echo '-rw0' ).log"
  local rc=${PIPESTATUS[0]}
  set -e
  echo "--- $(date -Is) exit=$rc"
  sleep 5
}

for s in 8k 32k; do
  for p in 1 2 3; do
    if (( p % 2 == 1 )); then ORDER=(full park); else ORDER=(park full); fi
    for mode in "${ORDER[@]}"; do run_obs "$ROOT" "$s" "$p" "$mode"; done
  done
  for mode in full park; do run_obs "$ROOT/rw0" "$s" 1 "$mode" --extra-env FNX_READ_WINDOWS=0; done
done

"$PY_TOK" "$HERE/i042_compare.py" --root "$ROOT" --strata-dir "$STRATA_DIR" > "$ROOT/compare.log" 2>&1
"$PY" "$HERE/s4_manifest.py" --root "$ROOT" >> "$ROOT/compare.log" 2>&1
echo "i042 done $(date -Is)" > "$ROOT/DONE"

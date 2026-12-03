#!/bin/bash
# I065-r01: S1 on the best growing-cell candidate, 3 fresh loads at the I067 agent profile
# (5,000 MiB, agent toggles) on the I065 binary. The control is I067-r01's 5,000 MiB S1 arm.
# usage: bash run_s1.sh ARTIFACT_ROOT VARIANT [K=V ...]
set -euo pipefail
ROOT=${1:?usage: run_s1.sh ARTIFACT_ROOT VARIANT [K=V ...]}
VARIANT=${2:?variant label}
shift 2
EXTRA=("$@")
HERE=$(cd "$(dirname "$0")" && pwd)
WT=/home/trav/p100-research/i065
EXE=$WT/build/split/strata-split-2
STRATA=/home/trav/inference/scream-flash-next/strata-v0.2.9
SHARED=/home/trav/inference/scream-flash-next/profile.json
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin
[ -x "$EXE" ] || { echo "missing $EXE" >&2; exit 1; }

check_idle() {
  local b l
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy: $b" >&2; exit 1; }
  l=$( { pgrep -ax strata-split-2 || true; pgrep -af '[s]erve/server.py' || true; } )
  [ -z "$l" ] || { echo "engine already running: $l" >&2; exit 1; }
}

mkdir -p "$ROOT/s1"
{
  echo "# I065-r01 S1 preflight $(date -Is)"
  echo "host=$(hostname)"
  echo "worktree=$WT head=$(git -C "$WT" rev-parse HEAD)"
  echo "exe=$EXE sha256=$(sha256sum "$EXE" | cut -d' ' -f1)"
  echo "variant=$VARIANT extra=${EXTRA[*]:-none}"
  echo "shared_profile=$(sha256sum "$SHARED" | cut -d' ' -f1)"
  echo "placement=$(sha256sum "$PLC" | cut -d' ' -f1)"
  echo "meminfo:"; grep -E "MemTotal|MemAvailable|Cached|SwapTotal" /proc/meminfo
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used,utilization.gpu --format=csv
  echo "engines:"; pgrep -ax strata-split-2 || echo none
} > "$ROOT/s1/preflight.txt" 2>&1

PORT=20500
for rep in 1 2 3; do
  dir=$ROOT/s1/$VARIANT/repeat-$(printf '%02d' "$rep")
  if [ -f "$dir/done" ] && [ -f "$dir/bench.json" ]; then echo "$dir done; skip"; PORT=$((PORT + 1)); continue; fi
  check_idle
  ! ss -ltn 2>/dev/null | grep -q ":$PORT " || { echo "port $PORT busy" >&2; exit 1; }
  echo "=== S1 $VARIANT rep $rep port $PORT $(date -Is)"
  rm -rf "$dir"; mkdir -p "$dir"
  bash "$HERE/i065_s1_arm.sh" "$dir" "$PORT" 5000 "${EXTRA[@]}" > "$dir/driver.log" 2>&1
  python3 - "$dir/bench.json" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
missing = [k for k in ("fresh", "edit", "long", "medium") if k not in b]
if missing:
    raise SystemExit(f"bench.json missing {missing}")
PY
  [ -z "$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')" ] || { echo "cards busy after rep $rep" >&2; exit 1; }
  touch "$dir/done"
  PORT=$((PORT + 1))
  sleep 3
done
echo "I065-r01 S1 ($VARIANT) done $(date -Is)"

#!/bin/bash
# I069-r01: S1 on both arms, 3 fresh loads an arm, interleaved; same I040 stack and agent toggles.
# usage: bash run_s1.sh ARTIFACT_ROOT
set -euo pipefail
ROOT=${1:?usage: run_s1.sh ARTIFACT_ROOT}
HERE=$(cd "$(dirname "$0")" && pwd)
CTRL_WT=/home/trav/p100-research/b002
B_WT=/home/trav/p100-research/i065
CTRL_EXE=$CTRL_WT/build/split/strata-split-2
B_EXE=$B_WT/build/split/strata-split-2
CTRL_SHA=ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f
B_SHA=${I069_DUAL_SHA:-10c49b9b7409b67d48671a14377e5452f6af86678bcb399a8e667d8724cc2f23}
SHARED=/home/trav/inference/scream-flash-next
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin

[ "$(sha256sum "$CTRL_EXE" | cut -d' ' -f1)" = "$CTRL_SHA" ] || { echo "control binary sha mismatch" >&2; exit 1; }
[ "$(sha256sum "$B_EXE" | cut -d' ' -f1)" = "$B_SHA" ] || { echo "B binary sha mismatch" >&2; exit 1; }
[ "$(sha256sum "$CTRL_WT/bench/bench.py" | cut -d' ' -f1)" = "$(sha256sum "$B_WT/bench/bench.py" | cut -d' ' -f1)" ] \
  || { echo "bench.py differs between the arms; stop" >&2; exit 1; }

check_idle() {
  local b l
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy: $b" >&2; exit 1; }
  l=$( { pgrep -ax strata-split-2 || true; pgrep -af '[s]erve/server.py' || true; } )
  [ -z "$l" ] || { echo "engine already running: $l" >&2; exit 1; }
}

mkdir -p "$ROOT/s1"
{
  echo "# I069-r01 S1 preflight $(date -Is)"
  echo "host=$(hostname)"
  echo "control_worktree=$CTRL_WT head=$(git -C "$CTRL_WT" rev-parse HEAD)"
  echo "B_worktree=$B_WT head=$(git -C "$B_WT" rev-parse HEAD)"
  echo "control_exe=$CTRL_EXE sha256=$(sha256sum "$CTRL_EXE" | cut -d' ' -f1)"
  echo "B_exe=$B_EXE sha256=$(sha256sum "$B_EXE" | cut -d' ' -f1)"
  echo "bench_py_control=$(sha256sum "$CTRL_WT/bench/bench.py" | cut -d' ' -f1) B=$(sha256sum "$B_WT/bench/bench.py" | cut -d' ' -f1)"
  echo "shared_profile=$(sha256sum "$SHARED/profile.json" | cut -d' ' -f1)"
  echo "placement=$(sha256sum "$PLC" | cut -d' ' -f1)"
  echo "meminfo:"; grep -E "MemTotal|MemAvailable|Cached|SwapTotal" /proc/meminfo
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used,utilization.gpu --format=csv
  echo "engines:"; pgrep -ax strata-split-2 || echo none
} > "$ROOT/s1/preflight.txt" 2>&1

PORT=21700
run_one() {  # arm rep
  local arm=$1 rep=$2
  local dir=$ROOT/s1/$arm/repeat-$(printf '%02d' "$rep")
  if [ -f "$dir/done" ] && [ -f "$dir/bench.json" ]; then echo "$dir done; skip"; PORT=$((PORT + 1)); return 0; fi
  check_idle
  ! ss -ltn 2>/dev/null | grep -q ":$PORT " || { echo "port $PORT busy" >&2; exit 1; }
  echo "=== S1 $arm rep $rep port $PORT $(date -Is)"
  rm -rf "$dir"; mkdir -p "$dir"
  bash "$HERE/i069_s1_arm.sh" "$dir" "$PORT" 5000 "$arm" > "$dir/driver.log" 2>&1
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
}

REPS=${REPS:-3}
for rep in $(seq 1 "$REPS"); do
  if [ $((rep % 2)) -eq 1 ]; then run_one control "$rep"; run_one dual "$rep"
  else run_one dual "$rep"; run_one control "$rep"; fi
done
echo "I069-r01 S1 matrix done $(date -Is)"

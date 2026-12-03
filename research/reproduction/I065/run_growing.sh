#!/bin/bash
# I065-r01: I043 growing cell (10 turns, 32,769-token base, teacher-forced) at the 5,000 MiB
# agent profile on the I065 binary. Arms: control (stock switches), A (FNX_CKPT_BASEEND=1),
# B (FNX_CKPT_TURN=1); 3 interleaved reps each, one fresh engine load per rep.
# usage: bash run_growing.sh ARTIFACT_ROOT [control|A|B ...]
set -euo pipefail
ROOT=${1:?usage: run_growing.sh ARTIFACT_ROOT [arms ...]}; shift || true
if [ $# -gt 0 ]; then ARMS=("$@"); else ARMS=(control A B); fi
HERE=$(cd "$(dirname "$0")" && pwd)
WT=/home/trav/p100-research/i065
EXE=$WT/build/split/strata-split-2
STRATA=/home/trav/inference/scream-flash-next/strata-v0.2.9
SHARED=/home/trav/inference/scream-flash-next/profile.json
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin
TRANSCRIPT=/home/trav/p100-research/artifacts/I043/r01/record/transcript.json
EXPECT_TRANSCRIPT=2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b
[ -f "$EXE" ] || { echo "missing $EXE" >&2; exit 1; }
[ "$(sha256sum "$TRANSCRIPT" | cut -d' ' -f1)" = "$EXPECT_TRANSCRIPT" ] || { echo "transcript sha mismatch" >&2; exit 1; }

arm_env() {  # variant -> extra env args
  case "$1" in
    control) echo "" ;;
    A) echo "FNX_CKPT_BASEEND=1" ;;
    B) echo "FNX_CKPT_TURN=1" ;;
    A2) echo "FNX_CKPT_BASEEND=2" ;;
    *) echo "unknown arm $1" >&2; return 2 ;;
  esac
}

check_idle() {
  local b l
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy: $b" >&2; exit 1; }
  l=$( { pgrep -ax strata-split-2 || true; pgrep -af '[s]erve/server.py' || true; } )
  [ -z "$l" ] || { echo "engine already running: $l" >&2; exit 1; }
}

PORT=20400
run_one() {  # variant rep
  local v=$1 rep=$2
  local tag="growing/$v/rep-$(printf '%02d' "$rep")"
  local dir=$ROOT/$tag
  if [ -f "$dir/result.json" ]; then echo "$dir done; skip"; PORT=$((PORT + 1)); return 0; fi
  check_idle
  ! ss -ltn 2>/dev/null | grep -q ":$PORT " || { echo "port $PORT busy" >&2; exit 1; }
  echo "=== $v rep $rep port $PORT $(date -Is)"
  mkdir -p "$dir"
  local extra=()
  local ev
  ev=$(arm_env "$v")
  [ -z "$ev" ] || extra=(--extra-env "$ev")
  python3 "$HERE/i043_session.py" --worktree "$WT" --out-root "$ROOT" --strata-dir "$STRATA" \
    --shared-profile "$SHARED" --placement "$PLC" --cell growing --arm park --rep "$rep" --port "$PORT" \
    --cache-mib 5000 --ckpt-old 0 --transcript "$TRANSCRIPT" --host-ram --run-tag "$tag" "${extra[@]}" \
    2>&1 | tee "$dir/driver.log"
  PORT=$((PORT + 1))
  sleep 3
}

for rep in 1 2 3; do
  if [ $((rep % 2)) -eq 1 ]; then
    for v in "${ARMS[@]}"; do run_one "$v" "$rep"; done
  else
    for ((i=${#ARMS[@]}-1; i>=0; i--)); do run_one "${ARMS[$i]}" "$rep"; done
  fi
done
echo "I065-r01 growing matrix done $(date -Is)"

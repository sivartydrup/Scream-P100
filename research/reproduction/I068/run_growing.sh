#!/bin/bash
# I068-r01: I043 growing cell, control vs B, at the 5,000 MiB agent profile.
# Control: b002 worktree at 06845f0b, binary ebb8ad20 (I067 agent profile).
# B: i068-b worktree at 85ac16c, binary rebuilt from it, FNX_CKPT_TURN=1, same profile.
# 3 interleaved reps, one fresh engine load per rep, I043 transcript.
# usage: bash run_growing.sh ARTIFACT_ROOT [control|B ...]
set -euo pipefail
ROOT=${1:?usage: run_growing.sh ARTIFACT_ROOT [arms ...]}; shift || true
if [ $# -gt 0 ]; then ARMS=("$@"); else ARMS=(control B); fi
HERE=$(cd "$(dirname "$0")" && pwd)
CTRL_WT=/home/trav/p100-research/b002
CTRL_EXE=$CTRL_WT/build/split/strata-split-2
CTRL_SHA=ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f
B_WT=/home/trav/p100-research/i068-b
B_EXE=$B_WT/build/split/strata-split-2
B_SHA=${I068_B_SHA:-90bda05fe9d47c6c9d127e60a9b42cf01865bd18635d67c03b8272535bce6140}  # rebuilt from 85ac16c (I065's 5a74ded8 binary was overwritten by A2; embedded paths differ)
STRATA=/home/trav/inference/scream-flash-next/strata-v0.2.9
SHARED=/home/trav/inference/scream-flash-next/profile.json
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin
TRANSCRIPT=/home/trav/p100-research/artifacts/I043/r01/record/transcript.json
EXPECT_TRANSCRIPT=2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b

[ -f "$TRANSCRIPT" ] || { echo "missing I043 transcript" >&2; exit 1; }
[ "$(sha256sum "$TRANSCRIPT" | cut -d' ' -f1)" = "$EXPECT_TRANSCRIPT" ] || { echo "transcript sha mismatch" >&2; exit 1; }
[ "$(sha256sum "$CTRL_EXE" | cut -d' ' -f1)" = "$CTRL_SHA" ] || { echo "control binary sha mismatch" >&2; exit 1; }
[ "$(sha256sum "$B_EXE" | cut -d' ' -f1)" = "$B_SHA" ] || { echo "B binary sha mismatch" >&2; exit 1; }
case "$(git -C "$CTRL_WT" rev-parse HEAD)" in 06845f0b*) ;; *) echo "control worktree head is not 06845f0b" >&2; exit 1 ;; esac
case "$(git -C "$B_WT" rev-parse HEAD)" in 85ac16c*) ;; *) echo "B worktree head is not 85ac16c" >&2; exit 1 ;; esac

arm_wt()  { case "$1" in control) echo "$CTRL_WT";; B) echo "$B_WT";; *) echo "unknown arm $1" >&2; return 2;; esac; }
arm_exe() { case "$1" in control) echo "$CTRL_EXE";; B) echo "$B_EXE";; *) echo "unknown arm $1" >&2; return 2;; esac; }
arm_env() { case "$1" in control) echo "";; B) echo "FNX_CKPT_TURN=1";; *) echo "unknown arm $1" >&2; return 2;; esac; }

check_idle() {
  local b l
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy: $b" >&2; exit 1; }
  l=$( { pgrep -ax strata-split-2 || true; pgrep -af '[s]erve/server.py' || true; } )
  [ -z "$l" ] || { echo "engine already running: $l" >&2; exit 1; }
}

PORT=20600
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
  python3 "$HERE/i043_session.py" --worktree "$(arm_wt "$v")" --exe "$(arm_exe "$v")" --out-root "$ROOT" \
    --strata-dir "$STRATA" --shared-profile "$SHARED" --placement "$PLC" --cell growing --arm park --rep "$rep" \
    --port "$PORT" --cache-mib 5000 --ckpt-old 0 --transcript "$TRANSCRIPT" --host-ram --run-tag "$tag" "${extra[@]}" \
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
echo "I068-r01 growing matrix done $(date -Is)"

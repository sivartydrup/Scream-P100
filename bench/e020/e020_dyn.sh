#!/bin/bash
# E020 slot-budget screen: 15 GiB dynamic expert cache vs the default 13, two pairs.
set -uo pipefail
A=/home/trav/p100-research/artifacts/E020
PORT=18085
for i in $(seq 1 360); do grep -qE "E020 SCREEN DONE|FAILED" "$A/screen.log" 2>/dev/null && break; sleep 10; done
for i in $(seq 1 120); do ss -ltn | grep -q ":$PORT " || break; sleep 10; done
ss -ltn | grep -q ":$PORT " && { echo "port busy: aborting"; exit 1; }
run_arm() {
  local dir=$1 extra=$2
  echo "=== start $dir $(date -Is)"
  if ! bash "$A/e020_arm.sh" "$A/$dir" "$PORT" "$extra"; then echo "FAILED $dir"; exit 1; fi
  local busy
  busy=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | awk '$1 > 1000' | wc -l)
  [ "$busy" = 0 ] || { echo "GPU busy after $dir"; exit 1; }
  ss -ltn | grep -q ":$PORT " && { echo "port busy after $dir"; exit 1; }
  echo "=== ok $dir $(date -Is)"
}
run_arm dyn-pair-01/control ""
run_arm dyn-pair-01/dyn15 "FNX_EXPERT_DYN_GIB=15"
run_arm dyn-pair-02/dyn15 "FNX_EXPERT_DYN_GIB=15"
run_arm dyn-pair-02/control ""
echo "E020 DYN DONE $(date -Is)"

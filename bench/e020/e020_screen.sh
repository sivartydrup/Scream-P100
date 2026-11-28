#!/bin/bash
# E020 screening: control, decode budget, prefill budget, combined; two alternating orders.
set -uo pipefail
A=/home/trav/p100-research/artifacts/E020
PORT=18085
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
run_arm pair-01/control ""
run_arm pair-01/decode "FNX_PREFETCH_MIN_T=16"
run_arm pair-01/prefill "FNX_PF_TAIL_MIB=3400"
run_arm pair-01/combined "FNX_PREFETCH_MIN_T=16 FNX_PF_TAIL_MIB=3400"
run_arm pair-02/combined "FNX_PREFETCH_MIN_T=16 FNX_PF_TAIL_MIB=3400"
run_arm pair-02/prefill "FNX_PF_TAIL_MIB=3400"
run_arm pair-02/decode "FNX_PREFETCH_MIN_T=16"
run_arm pair-02/control ""
echo "E020 SCREEN DONE $(date -Is)"

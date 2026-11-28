#!/bin/bash
# P010 diagnostics: isolate copy exposure (no overlap) and prefetch value, both with FNX_PROF=1.
set -uo pipefail
A=/home/trav/p100-research/artifacts/P010
PORT=18085
for i in $(seq 1 240); do ss -ltn | grep -q ":$PORT " || break; sleep 10; done
if ss -ltn | grep -q ":$PORT "; then echo "port busy: aborting"; exit 1; fi
run_arm() {
  local dir=$1 extra=$2
  echo "=== start $dir $extra $(date -Is)"
  if ! bash "$A/p010_arm.sh" "$A/$dir" "$PORT" 1 "$extra"; then echo "FAILED $dir"; exit 1; fi
  local busy
  busy=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | awk '$1 > 1000' | wc -l)
  [ "$busy" = 0 ] || { echo "GPU busy after $dir"; exit 1; }
  ss -ltn | grep -q ":$PORT " && { echo "port busy after $dir"; exit 1; }
  echo "=== ok $dir $(date -Is)"
}
run_arm diag-noover "FNX_P100_DMA=0 FNX_OVER_MIN_T=100"
run_arm diag-noprefetch "FNX_PREFETCH=0"
echo "DIAG DONE $(date -Is)"

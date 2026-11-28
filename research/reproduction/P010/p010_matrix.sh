#!/bin/bash
# P010 matrix: three pairs, alternating order off/on, on/off, off/on. Fresh load per arm.
set -uo pipefail
A=/home/trav/p100-research/artifacts/P010
PORT=18085
i=1
for arm in off on on off off on; do
  R=$A/pair-0$i/$arm
  echo "=== start pair-0$i/$arm $(date -Is)"
  if ! bash "$A/p010_arm.sh" "$R" "$PORT" "$([ "$arm" = on ] && echo 1 || echo 0)"; then
    echo "FAILED pair-0$i/$arm $(date -Is)"; exit 1
  fi
  busy=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | awk '$1 > 1000' | wc -l)
  if [ "$busy" != 0 ]; then echo "GPU busy after pair-0$i/$arm"; exit 1; fi
  if ss -ltn | grep -q ":$PORT "; then echo "port busy after pair-0$i/$arm"; exit 1; fi
  echo "=== ok pair-0$i/$arm $(date -Is)"
  i=$((i+1))
done
echo "ALL DONE $(date -Is)"

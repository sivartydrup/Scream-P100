#!/bin/bash
# B001 repeats 2-5: sequential fresh-load runs, aborting if a run fails or leaves the host busy.
set -uo pipefail
A=/home/trav/p100-research/artifacts/B001
PORT=18085
# wait for repeat-01's engine to finish and its port to close
for i in $(seq 1 360); do ss -ltn | grep -q ":$PORT " || break; sleep 10; done
if ss -ltn | grep -q ":$PORT "; then echo "port $PORT still busy: aborting"; exit 1; fi
for n in 02 03 04 05; do
  R=$A/repeat-$n/control
  echo "=== start repeat-$n $(date -Is)"
  if ! bash "$A/run_repeat.sh" "$R" "$PORT"; then echo "FAILED repeat-$n $(date -Is)"; exit 1; fi
  busy=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | awk '$1 > 1000' | wc -l)
  if [ "$busy" != 0 ]; then echo "GPU still busy after repeat-$n: aborting"; exit 1; fi
  if ss -ltn | grep -q ":$PORT "; then echo "port busy after repeat-$n: aborting"; exit 1; fi
  echo "=== ok repeat-$n $(date -Is)"
done
echo "ALL DONE $(date -Is)"

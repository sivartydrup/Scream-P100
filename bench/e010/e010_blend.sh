#!/bin/bash
# E010 revision screen: 50/50 stock/trace placement vs stock, two alternating pairs.
set -uo pipefail
A=/home/trav/p100-research/artifacts/E010
BIN=/home/trav/p100-research/b001-control/build/split/strata-split-2
PORT=18085
for i in $(seq 1 120); do ss -ltn | grep -q ":$PORT " || break; sleep 10; done
ss -ltn | grep -q ":$PORT " && { echo "port busy: aborting"; exit 1; }
i=1
for kind in stock blend blend stock; do
  dir="blend-pair-0$i/$kind"
  echo "=== start $dir $(date -Is)"
  bash "$A/e010_arm.sh" "$A/$dir" "$PORT" "$kind" "$BIN" "" "fresh,edit,long,medium" || { echo "FAILED $dir"; exit 1; }
  busy=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | awk '$1 > 1000' | wc -l)
  [ "$busy" = 0 ] || { echo "GPU busy after $dir"; exit 1; }
  ss -ltn | grep -q ":$PORT " && { echo "port busy after $dir"; exit 1; }
  echo "=== ok $dir $(date -Is)"
  i=$((i+1))
done
echo "E010 BLEND DONE $(date -Is)"

#!/bin/bash
# E010 confirmation: two more stock/learned pairs (07-10) after a promising screening result.
set -uo pipefail
A=/home/trav/p100-research/artifacts/E010
BIN=/home/trav/p100-research/b001-control/build/split/strata-split-2
PORT=18085
i=7
for kind in stock learned learned stock; do
  dir="pair-0$i/$kind"
  echo "=== start $dir $(date -Is)"
  bash "$A/e010_arm.sh" "$A/$dir" "$PORT" "$kind" "$BIN" "" "fresh,edit,long,medium" || { echo "FAILED $dir"; exit 1; }
  busy=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | awk '$1 > 1000' | wc -l)
  [ "$busy" = 0 ] || { echo "GPU busy after $dir"; exit 1; }
  ss -ltn | grep -q ":$PORT " && { echo "port busy after $dir"; exit 1; }
  echo "=== ok $dir $(date -Is)"
  i=$((i+1))
done
echo "E010 CONFIRM DONE $(date -Is)"

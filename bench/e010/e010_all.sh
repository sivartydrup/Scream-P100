#!/bin/bash
# E010 end-to-end: wait for build, train placement, time 3 stock/learned pairs, run miss/prefetch probes.
set -uo pipefail
A=/home/trav/p100-research/artifacts/E010
BASE=/home/trav/p100-research/b001-control
EXP=/home/trav/p100-research/e010
PORT=18085
CTRL_BIN=$BASE/build/split/strata-split-2
EXP_BIN=$EXP/build/split/strata-split-2

# 1. build
for i in $(seq 1 180); do kill -0 "$(cat $A/build.pid)" 2>/dev/null || break; sleep 10; done
[ -x "$EXP_BIN" ] || { echo "experiment build missing"; exit 1; }
echo "=== build done $(date -Is)"
sha256sum "$CTRL_BIN" "$EXP_BIN"

# 2. training trace
bash "$A/e010_train.sh" || { echo "training failed"; exit 1; }
[ -s "$A/train/route-counts.bin" ] || { echo "no route counts"; exit 1; }
echo "=== training done $(date -Is)"
python3 "$A/build_profile.py" > "$A/placement.log" 2>&1 || { echo "profile build failed"; exit 1; }
[ -s "$A/placement/expert-routes-e010.bin" ] || { echo "no learned placement"; exit 1; }

# 3. timing matrix, control binary
run_arm() {
  local dir=$1 kind=$2 bin=$3 extra=$4 tests=$5
  echo "=== start $dir $kind $(date -Is)"
  if ! bash "$A/e010_arm.sh" "$A/$dir" "$PORT" "$kind" "$bin" "$extra" "$tests"; then echo "FAILED $dir"; exit 1; fi
  local busy
  busy=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | awk '$1 > 1000' | wc -l)
  [ "$busy" = 0 ] || { echo "GPU busy after $dir"; exit 1; }
  ss -ltn | grep -q ":$PORT " && { echo "port busy after $dir"; exit 1; }
  echo "=== ok $dir $(date -Is)"
}
i=1
for kind in stock learned learned stock stock learned; do
  run_arm "pair-0$i/$kind" "$kind" "$CTRL_BIN" "" "fresh,edit,long,medium"
  i=$((i+1))
done

# 4. probe arms with prefetch counters, experiment binary, edit path only
run_arm probe-stock stock "$EXP_BIN" "FNX_PREFETCH_PROBE=1 FNX_PROBE_FILE=$A/probe-stock/probe.bin" "edit"
run_arm probe-learned learned "$EXP_BIN" "FNX_PREFETCH_PROBE=1 FNX_PROBE_FILE=$A/probe-learned/probe.bin" "edit"
echo "E010 ALL DONE $(date -Is)"

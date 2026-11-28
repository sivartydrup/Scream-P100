#!/bin/bash
# E020 mechanism probe: DYN=15 edit run with prefetch counters (experiment binary from E010).
set -euo pipefail
A=/home/trav/p100-research/artifacts/E020
EXP=/home/trav/p100-research/e010/build/split/strata-split-2
PORT=18085
for i in $(seq 1 360); do grep -q "E020 DYN CONFIRM DONE" "$A/dyn-confirm.log" 2>/dev/null && break; sleep 10; done
for i in $(seq 1 120); do ss -ltn | grep -q ":$PORT " || break; sleep 10; done
ss -ltn | grep -q ":$PORT " && { echo "port busy: aborting"; exit 1; }
mkdir -p "$A/probe-dyn15"
bash /home/trav/p100-research/artifacts/E010/e010_arm.sh "$A/probe-dyn15" "$PORT" stock "$EXP" \
  "FNX_EXPERT_DYN_GIB=15 FNX_PREFETCH_PROBE=1 FNX_PROBE_FILE=$A/probe-dyn15/probe.bin" "edit"
echo "E020 PROBE DONE $(date -Is)"

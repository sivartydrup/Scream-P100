#!/bin/bash
# P010 tail 2: rerun the fixed PLE cache probe, then the topology/copy check.
set -uo pipefail
A=/home/trav/p100-research/artifacts/P010
bash "$A/p010_cold.sh" > "$A/cold.log" 2>&1 || { echo "cold probe failed"; exit 1; }
echo "=== cold probe done $(date -Is)"
mkdir -p "$A/preflight"
python3 /home/trav/p100-research/b001-control/tune/check.py --data /home/trav/inference/scream-flash-next \
  --models /home/trav/inference/models/scream-flash-next-iq3_s \
  --json "$A/preflight/check.json" --out "$A/preflight/check.md" > "$A/preflight/check.log" 2>&1 \
  || { echo "check.py failed"; exit 1; }
echo "TAIL2 DONE $(date -Is)"

#!/bin/bash
# P010 tail: after the matrix, run diagnostics, the PLE cache probe, and the topology/copy re-check.
set -uo pipefail
A=/home/trav/p100-research/artifacts/P010
for i in $(seq 1 360); do grep -qE "ALL DONE|FAILED" "$A/matrix.log" 2>/dev/null && break; sleep 10; done
if ! grep -q "ALL DONE" "$A/matrix.log"; then echo "matrix did not finish: aborting tail"; exit 1; fi
echo "=== matrix done $(date -Is)"
bash "$A/p010_diag.sh" > "$A/diag.log" 2>&1 || { echo "diag failed"; exit 1; }
echo "=== diag done $(date -Is)"
bash "$A/p010_cold.sh" > "$A/cold.log" 2>&1 || { echo "cold probe failed"; exit 1; }
echo "=== cold probe done $(date -Is)"
mkdir -p "$A/preflight"
python3 /home/trav/p100-research/b001-control/tune/check.py --data /home/trav/inference/scream-flash-next \
  --models /home/trav/inference/models/scream-flash-next-iq3_s \
  --json "$A/preflight/check.json" --out "$A/preflight/check.md" > "$A/preflight/check.log" 2>&1 \
  || { echo "check.py failed"; exit 1; }
echo "TAIL DONE $(date -Is)"

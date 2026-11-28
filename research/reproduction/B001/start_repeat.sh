#!/bin/bash
# Detached repeat launcher: survives an ssh disconnect. Prints the driver pid.
# usage: bash start_repeat.sh RUN_DIR PORT [coding]
set -euo pipefail
RUN=$1; PORT=$2; CODING=${3:-}
mkdir -p "$RUN"
setsid nohup bash /home/trav/p100-research/artifacts/B001/run_repeat.sh "$RUN" "$PORT" "$CODING" \
  > "$RUN/driver.log" 2>&1 < /dev/null &
echo $! > "$RUN/driver.pid"
echo "started $! for $RUN"

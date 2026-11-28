#!/bin/bash
# B001 finish: bench + coding against an already loaded server, then clean shutdown.
# usage: bash finish_repeat.sh RUN_DIR PORT SERVER_PID [coding]
set -euo pipefail
RUN=$1; PORT=$2; SRV=$3; CODING=${4:-}
BASE=/home/trav/p100-research/b001-control
STRATA=/home/trav/inference/scream-flash-next/strata-v0.2.9

( while :; do
    printf '%s,' "$(date +%s.%N)"
    nvidia-smi --query-gpu=index,memory.used,utilization.gpu,clocks.sm,temperature.gpu,power.draw \
      --format=csv,noheader,nounits | paste -sd';' -
    sleep 1
  done ) > "$RUN/telemetry-bench.csv" 2>&1 &
TELEM=$!
trap 'kill $TELEM 2>/dev/null || true' EXIT

echo "bench_start=$(date -Is)" >> "$RUN/commands.txt"
set -o pipefail
python3 "$BASE/bench/bench.py" --strata-dir "$STRATA" --url "http://127.0.0.1:$PORT" \
  --wait 30 --ours iq3_s_64gb --tests fresh,edit,long,medium,image --out "$RUN/bench.json" 2>&1 | tee "$RUN/bench.log"
echo "bench_end=$(date -Is)" >> "$RUN/commands.txt"

if [ -n "$CODING" ]; then
  mkdir -p "$RUN/coding"
  cp "$BASE"/bench/coding/*.py "$RUN/coding/"
  for t in f u a; do
    python3 "$RUN/coding/koda_test.py" "http://127.0.0.1:$PORT/v1/chat/completions" strata "$t" \
      2>&1 | tee "$RUN/coding/run-$t.log" || true
  done
fi

kill -INT $SRV 2>/dev/null || true
for i in $(seq 1 120); do kill -0 $SRV 2>/dev/null || break; sleep 1; done
kill -0 $SRV 2>/dev/null && kill -TERM $SRV 2>/dev/null || true
wait $SRV 2>/dev/null || true
kill $TELEM 2>/dev/null || true
sleep 2
{
  echo "stopped=$(date -Is)"
  echo "gpu_after:"; nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits
  echo "leftovers:"; pgrep -af 'strata-split-2|serve/server.py' || true
} >> "$RUN/commands.txt"
echo "done $RUN"

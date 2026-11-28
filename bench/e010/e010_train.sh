#!/bin/bash
# E010 training: collect expert route counts over the held-out S3 coding session.
set -euo pipefail
A=/home/trav/p100-research/artifacts/E010
BASE=/home/trav/p100-research/b001-control
SHARED=/home/trav/inference/scream-flash-next
STRATA=$SHARED/strata-v0.2.9
RUN=$A/train
PORT=18085
mkdir -p "$RUN"
python3 - "$SHARED/profile.json" "$RUN/profile.json" "$BASE" "$RUN" "$PORT" <<'PY'
import json, sys
src, out, base, run, port = sys.argv[1:6]
p = json.load(open(src))
p["exe"] = base + "/build/split/strata-split-2"
p["cwd"] = base + "/engine"
p["log"] = run + "/engine.log"
p["port"] = int(port)
p["api_key"] = "none"
p["env"]["FNX_PROF"] = "0"
p["env"]["FNX_ROUTE_COUNT"] = "1"
p["env"]["FNX_ROUTE_FILE"] = run + "/route-counts.bin"
if "FNX_EXPERT_PROFILE" in p["env"]:
    p["env"]["FNX_EXPERT_PROFILE"] = base + "/engine/data/expert-routes.bin"
json.dump(p, open(out, "w"), indent=1)
PY
cd "$BASE"
echo "train_start=$(date -Is)" > "$RUN/commands.txt"
T0=$(date +%s)
bash run.sh "$RUN" --port "$PORT" --config "$RUN/profile.json" --strata "$STRATA" > "$RUN/server.log" 2>&1 &
SRV=$!
echo "server_pid=$SRV" >> "$RUN/commands.txt"
trap 'kill -TERM $SRV 2>/dev/null || true' EXIT
deadline=$(( $(date +%s) + 1800 ))
until curl -sf "http://127.0.0.1:$PORT/health" | grep -q '"loaded": *true'; do
  kill -0 $SRV 2>/dev/null || { echo "server died"; tail -30 "$RUN/server.log"; exit 1; }
  [ $(date +%s) -lt $deadline ] || { echo "load timeout"; exit 1; }
  sleep 5
done
echo "load_s=$(( $(date +%s) - T0 ))" >> "$RUN/commands.txt"

mkdir -p "$RUN/coding"
cp "$BASE"/bench/coding/*.py "$RUN/coding/"
cd "$RUN/coding"
python3 preveri_naloge.py > verify.log 2>&1 || true
for t in "a" "f spiral slug davcna razdeli delovni" "u zaloga preimenuj valuta razvrsti strani"; do
  python3 koda_test.py "http://127.0.0.1:$PORT/v1/chat/completions" strata $t > "run-$(echo $t | cut -d' ' -f1).log" 2>&1 || true
done
ls -l "$RUN/route-counts.bin" >> "$RUN/commands.txt" 2>&1 || true

kill -INT $SRV 2>/dev/null || true
for i in $(seq 1 10); do kill -0 $SRV 2>/dev/null || break; sleep 1; done
if kill -0 $SRV 2>/dev/null; then
  pkill -TERM -P $SRV 2>/dev/null || true
  kill -TERM $SRV 2>/dev/null || true
  for i in $(seq 1 10); do kill -0 $SRV 2>/dev/null || break; sleep 1; done
fi
kill -KILL $SRV 2>/dev/null || true
wait $SRV 2>/dev/null || true
echo "stopped=$(date -Is)" >> "$RUN/commands.txt"
echo "done $RUN"

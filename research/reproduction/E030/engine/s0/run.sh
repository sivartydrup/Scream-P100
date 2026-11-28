#!/bin/bash
set -euo pipefail
SHARED=/home/trav/inference/scream-flash-next
BASE=/home/trav/p100-research/e030
RUN=/home/trav/p100-research/artifacts/E030/engine/s0
STRATA=$SHARED/strata-v0.2.9
PORT=18085
python3 - "$SHARED/profile.json" "$RUN/profile.json" "$BASE/build-micro/split/strata-split-2" "$BASE/engine" "$RUN" "$PORT" <<PY
import json, sys
src, out, exe, cwd, run, port = sys.argv[1:7]
p = json.load(open(src))
p["exe"] = exe
p["cwd"] = cwd
p["log"] = run + "/engine.log"
p["port"] = int(port)
p["api_key"] = "none"
p["env"]["FNX_EXPERT_PROFILE"] = cwd.rstrip("/") + "/data/expert-routes.bin"
json.dump(p, open(out, "w"), indent=1)
PY
cd "$BASE"
echo "binary=$BASE/build-micro/split/strata-split-2 sha=$(sha256sum $BASE/build-micro/split/strata-split-2 | cut -d" " -f1)" > "$RUN/commands.txt"
T0=$(date +%s)
bash run.sh "$RUN" --port "$PORT" --config "$RUN/profile.json" --strata "$STRATA" > "$RUN/server.log" 2>&1 &
SRV=$!
echo "server_pid=$SRV" >> "$RUN/commands.txt"
for i in $(seq 1 120); do
  curl -sf "http://127.0.0.1:$PORT/health" | grep -q "\"loaded\": *true" && break
  kill -0 $SRV 2>/dev/null || { echo "server died"; tail -30 "$RUN/server.log"; exit 1; }
  sleep 5
done
echo "load_s=$(( $(date +%s) - T0 ))" >> "$RUN/commands.txt"
curl -sf "http://127.0.0.1:$PORT/health" > "$RUN/health.json"
python3 - "$PORT" "$RUN" <<PY
import json, sys, time, urllib.request
port, run = sys.argv[1], sys.argv[2]
body = {"model": "strata", "messages": [{"role": "user", "content": "Na kratko: koliko je 17 krat 23? Odgovori z izračunom."}],
        "max_tokens": 64, "temperature": 0.0, "reasoning_effort": "none"}
req = urllib.request.Request(f"http://127.0.0.1:{port}/v1/chat/completions", data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
t0 = time.time()
out = json.load(urllib.request.urlopen(req, timeout=600))
out["wall_s"] = round(time.time() - t0, 3)
json.dump(out, open(run + "/greedy.json", "w"), indent=1, ensure_ascii=False)
print("greedy:", repr((out["choices"][0]["message"].get("content") or "").strip()[:80]))
PY
kill -INT $SRV 2>/dev/null || true
for i in $(seq 1 120); do kill -0 $SRV 2>/dev/null || break; sleep 1; done
kill -0 $SRV 2>/dev/null && kill -TERM $SRV 2>/dev/null || true
wait $SRV 2>/dev/null || true
sleep 2
{ echo "stopped=$(date -Is)"; nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits; } >> "$RUN/commands.txt"
echo done

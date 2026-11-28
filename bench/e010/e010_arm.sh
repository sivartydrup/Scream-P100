#!/bin/bash
# E010 arm: one fresh load, greedy/stream probes, S1 (fresh,edit,long,medium).
# usage: bash e010_arm.sh RUN_DIR PORT stock|learned BINARY [EXTRA_ENV...]
set -euo pipefail
RUN=$1; PORT=$2; KIND=$3; BINARY=$4; EXTRA=${5:-}; TESTS=${6:-fresh,edit,long,medium}
A=/home/trav/p100-research/artifacts/E010
SHARED=/home/trav/inference/scream-flash-next
BASE=/home/trav/p100-research/b001-control
STRATA=$SHARED/strata-v0.2.9
if [ "$KIND" = learned ]; then
  PROF=$A/placement/expert-routes-e010.bin
elif [ "$KIND" = blend ]; then
  PROF=$A/placement/expert-routes-e010-b50.bin
else
  PROF=$BASE/engine/data/expert-routes.bin
fi
mkdir -p "$RUN"
cd "$BASE"
python3 - "$SHARED/profile.json" "$RUN/profile.json" "$BINARY" "$BASE/engine" "$RUN" "$PORT" "$PROF" "$EXTRA" <<'PY'
import json, sys
src, out, exe, cwd, run, port, prof, extra = sys.argv[1:9]
p = json.load(open(src))
p["exe"] = exe
p["cwd"] = cwd
p["log"] = run + "/engine.log"
p["port"] = int(port)
p["api_key"] = "none"
p["env"]["FNX_PROF"] = "0"
p["env"]["FNX_EXPERT_PROFILE"] = prof
for kv in extra.split():
    k, v = kv.split("=", 1)
    p["env"][k] = v
json.dump(p, open(out, "w"), indent=1)
PY
{
  echo "# E010 arm $(date -Is)"
  echo "run=$RUN port=$PORT kind=$KIND binary=$BINARY profile=$PROF"
  echo "control_sha=1f4d1a046656ac19c4f9c9badb09abe42eab589b"
  echo "binary_sha=$(sha256sum "$BINARY" | cut -d' ' -f1)"
  echo "placement_sha=$(sha256sum "$PROF" | cut -d' ' -f1)"
  echo "strata=$STRATA sha=$(git -C "$STRATA" rev-parse HEAD)"
  echo "profile_json=$(sha256sum "$RUN/profile.json" | cut -d' ' -f1)"
} > "$RUN/commands.txt"

( while :; do
    printf '%s,' "$(date +%s.%N)"
    nvidia-smi --query-gpu=index,memory.used,utilization.gpu,clocks.sm,temperature.gpu,power.draw \
      --format=csv,noheader,nounits | paste -sd';' -
    sleep 1
  done ) > "$RUN/telemetry.csv" 2>&1 &
TELEM=$!
trap 'kill $TELEM 2>/dev/null || true' EXIT

T0=$(date +%s)
bash run.sh "$RUN" --port "$PORT" --config "$RUN/profile.json" --strata "$STRATA" > "$RUN/server.log" 2>&1 &
SRV=$!
echo "server_pid=$SRV" >> "$RUN/commands.txt"
deadline=$(( $(date +%s) + 1800 ))
until curl -sf "http://127.0.0.1:$PORT/health" | grep -q '"loaded": *true'; do
  kill -0 $SRV 2>/dev/null || { echo "server died"; tail -40 "$RUN/server.log"; exit 1; }
  [ $(date +%s) -lt $deadline ] || { echo "load timeout"; exit 1; }
  sleep 5
done
echo "load_s=$(( $(date +%s) - T0 ))" >> "$RUN/commands.txt"
curl -sf "http://127.0.0.1:$PORT/health" > "$RUN/health.json"

python3 - "$PORT" "$RUN" <<'PY'
import json, sys, time, urllib.request
port, run = sys.argv[1], sys.argv[2]
base = f"http://127.0.0.1:{port}"
prompt = "Na kratko: koliko je 17 krat 23? Odgovori z izračunom."
body = {"model": "strata", "messages": [{"role": "user", "content": prompt}], "max_tokens": 64,
        "temperature": 0.0, "reasoning_effort": "none", "stream": False}
t0 = time.time()
req = urllib.request.Request(base + "/v1/chat/completions", data=json.dumps(body).encode(),
                             headers={"Content-Type": "application/json"})
out = json.load(urllib.request.urlopen(req, timeout=600))
out["wall_s"] = round(time.time() - t0, 3)
json.dump(out, open(run + "/greedy.json", "w"), indent=1, ensure_ascii=False)
body["stream"] = True
req = urllib.request.Request(base + "/v1/chat/completions", data=json.dumps(body).encode(),
                             headers={"Content-Type": "application/json"})
t0 = time.time(); first = None; chunks = []; final = None
with urllib.request.urlopen(req, timeout=600) as r:
    for raw in r:
        line = raw.decode("utf-8", "replace").strip()
        if not line.startswith("data: "):
            continue
        data = line[6:]
        if data == "[DONE]":
            break
        try:
            ev = json.loads(data)
        except Exception:
            continue
        chunks.append(ev)
        d = (ev.get("choices") or [{}])[0].get("delta") or {}
        if first is None and (d.get("content") or d.get("reasoning_content")):
            first = time.time() - t0
        if ev.get("timings"):
            final = ev
json.dump({"ttft_s": None if first is None else round(first, 3), "wall_s": round(time.time() - t0, 3),
           "chunks": len(chunks),
           "text": "".join(((c.get("choices") or [{}])[0].get("delta") or {}).get("content") or "" for c in chunks),
           "timings": (final or {}).get("timings")},
          open(run + "/stream.json", "w"), indent=1, ensure_ascii=False)
PY

echo "bench_start=$(date -Is)" >> "$RUN/commands.txt"
set -o pipefail
python3 "$BASE/bench/bench.py" --strata-dir "$STRATA" --url "http://127.0.0.1:$PORT" \
  --wait 30 --ours iq3_s_64gb --tests "$TESTS" --out "$RUN/bench.json" 2>&1 | tee "$RUN/bench.log"
echo "bench_end=$(date -Is)" >> "$RUN/commands.txt"

kill -INT $SRV 2>/dev/null || true
for i in $(seq 1 10); do kill -0 $SRV 2>/dev/null || break; sleep 1; done
if kill -0 $SRV 2>/dev/null; then
  pkill -TERM -P $SRV 2>/dev/null || true
  kill -TERM $SRV 2>/dev/null || true
  for i in $(seq 1 10); do kill -0 $SRV 2>/dev/null || break; sleep 1; done
fi
kill -KILL $SRV 2>/dev/null || true
wait $SRV 2>/dev/null || true
kill $TELEM 2>/dev/null || true
sleep 2
{
  echo "stopped=$(date -Is)"
  echo "gpu_after:"; nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits
  echo "leftovers:"; pgrep -af 'strata-split-2|serve/server.py' || true
} >> "$RUN/commands.txt"
echo "done $RUN"

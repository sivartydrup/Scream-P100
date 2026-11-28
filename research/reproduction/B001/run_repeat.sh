#!/bin/bash
# B001 repeat: one fresh engine load, S0 smoke + greedy/stream probes, S1 bench, optional S3 coding suite.
# usage: bash run_repeat.sh RUN_DIR PORT [coding]
set -euo pipefail
RUN=$1; PORT=${2:?port}; CODING=${3:-}
SHARED=/home/trav/inference/scream-flash-next
BASE=/home/trav/p100-research/b001-control
STRATA=$SHARED/strata-v0.2.9
mkdir -p "$RUN"
cd "$BASE"

# arm profile: shared IQ3_S 256K profile, only exe/cwd/log/port moved into this run
python3 - "$SHARED/profile.json" "$RUN/profile.json" "$BASE/build/split/strata-split-2" "$BASE/engine" "$RUN" "$PORT" <<'PY'
import json, sys
src, out, exe, cwd, run, port = sys.argv[1:7]
p = json.load(open(src))
p["exe"] = exe
p["cwd"] = cwd
p["log"] = run + "/engine.log"
p["port"] = int(port)
p["api_key"] = "none"
if "FNX_EXPERT_PROFILE" in p.get("env", {}):
    p["env"]["FNX_EXPERT_PROFILE"] = cwd.rstrip("/") + "/data/expert-routes.bin"

json.dump(p, open(out, "w"), indent=1)
print("profile:", out)
PY

{
  echo "# B001 repeat $(date -Is)"
  echo "run=$RUN port=$PORT"
  echo "control_sha=1f4d1a046656ac19c4f9c9badb09abe42eab589b"
  echo "worktree=$BASE"
  echo "binary=$BASE/build/split/strata-split-2 sha256=$(sha256sum "$BASE/build/split/strata-split-2" | cut -d' ' -f1)"
  echo "strata=$STRATA sha=$(git -C "$STRATA" rev-parse HEAD)"
  echo "profile=$(sha256sum "$RUN/profile.json" | cut -d' ' -f1)"
} > "$RUN/commands.txt"

# telemetry for the whole loaded window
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
  kill -0 $SRV 2>/dev/null || { echo "server died"; tail -50 "$RUN/server.log"; exit 1; }
  [ $(date +%s) -lt $deadline ] || { echo "load timeout"; tail -50 "$RUN/server.log"; exit 1; }
  sleep 5
done
LOAD_S=$(( $(date +%s) - T0 ))
echo "load_s=$LOAD_S" >> "$RUN/commands.txt"
curl -sf "http://127.0.0.1:$PORT/health" > "$RUN/health.json"
curl -sf "http://127.0.0.1:$PORT/v1/models" > "$RUN/models.json"

# S0/S2 partial: one greedy short request and one streamed request, TTFT from the stream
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
wall = time.time() - t0
out["wall_s"] = round(wall, 3)
json.dump(out, open(run + "/greedy.json", "w"), indent=1, ensure_ascii=False)
text = (out["choices"][0]["message"].get("content") or "").strip()
print("greedy:", repr(text[:80]), f"{wall:.2f}s")
body["stream"] = True
req = urllib.request.Request(base + "/v1/chat/completions", data=json.dumps(body).encode(),
                             headers={"Content-Type": "application/json"})
t0 = time.time(); first = None; final = None; chunks = []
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
res = {"ttft_s": None if first is None else round(first, 3), "wall_s": round(time.time() - t0, 3),
       "chunks": len(chunks), "text": "".join(((c.get("choices") or [{}])[0].get("delta") or {}).get("content") or "" for c in chunks),
       "timings": (final or {}).get("timings")}
json.dump(res, open(run + "/stream.json", "w"), indent=1, ensure_ascii=False)
print("stream:", res["ttft_s"], "s to first token,", res["timings"])
PY

# S1
set -o pipefail
python3 "$BASE/bench/bench.py" --strata-dir "$STRATA" --url "http://127.0.0.1:$PORT" \
  --wait 30 --ours iq3_s_64gb --tests fresh,edit,long,medium,image --out "$RUN/bench.json" 2>&1 | tee "$RUN/bench.log"

# S3 once, in a disposable copy (the runner writes its answer files beside itself)
if [ -n "$CODING" ]; then
  mkdir -p "$RUN/coding"
  cp "$BASE"/bench/coding/*.py "$RUN/coding/"
  for t in f u a; do
    python3 "$RUN/coding/koda_test.py" "http://127.0.0.1:$PORT/v1/chat/completions" strata "$t" \
      2>&1 | tee "$RUN/coding/run-$t.log" || true
  done
fi

# clean shutdown of the owned process tree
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

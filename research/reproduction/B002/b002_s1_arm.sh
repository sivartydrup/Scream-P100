#!/bin/bash
# B002 S1 arm: one fresh engine load on the I040 stack (learned placement + DYN 15) and the
# full S1 in its default order (fresh, edit, long, medium), then the greedy/stream/128-token
# correctness probes. B002's preflight runs S1 on the I034 binary c0edbf9b: the I058
# held-bytes accounting fix changes the S1 conversation-cache eviction path.
# usage: bash b002_s1_arm.sh RUN_DIR PORT learned EXE CWD
set -euo pipefail
RUN=$1; PORT=${2:?port}; KIND=${3:?learned}; EXE=${4:?exe}; CWD=${5:?cwd}
[ "$KIND" = learned ] || { echo "B002 S1 is the learned profile only" >&2; exit 2; }
SHARED=/home/trav/inference/scream-flash-next
STRATA=$SHARED/strata-v0.2.9
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin
DYN=15
mkdir -p "$RUN"
cd "$CWD"

python3 - "$SHARED/profile.json" "$RUN/profile.json" "$EXE" "$CWD" "$RUN" "$PORT" "$PLC" "$DYN" <<'PY'
import json, sys
src, out, exe, cwd, run, port, prof, dyn = sys.argv[1:9]
p = json.load(open(src))
p["exe"] = exe
p["cwd"] = cwd + "/engine"
p["log"] = run + "/engine.log"
p["port"] = int(port)
p["api_key"] = "none"
p["env"]["FNX_PROF"] = "0"   # as E010-r02/B001/I040
p["env"]["FNX_EXPERT_PROFILE"] = prof
p["env"]["FNX_EXPERT_DYN_GIB"] = dyn
json.dump(p, open(out, "w"), indent=1)
PY

{
  echo "# B002 S1 arm $(date -Is)"
  echo "run=$RUN port=$PORT kind=$KIND"
  echo "specs=$(git -C "$CWD" rev-parse HEAD) (engine worktree)"
  echo "worktree=$CWD"
  echo "binary=$EXE sha256=$(sha256sum "$EXE" | cut -d' ' -f1)"
  echo "placement=$PLC sha256=$(sha256sum "$PLC" | cut -d' ' -f1) dyn=$DYN"
  echo "strata=$STRATA sha=$(git -C "$STRATA" rev-parse HEAD)"
  echo "profile=$(sha256sum "$RUN/profile.json" | cut -d' ' -f1)"
  echo "resume_toggles=$(python3 - "$RUN/profile.json" <<'PY'
import json, sys
e = json.load(open(sys.argv[1])).get("env", {})
print(" ".join(f"{k}={e.get(k, 'unset')}" for k in ("FNX_CKPT_ALIGN", "FNX_RESUME_ALIGN", "FNX_CKPT_ALIGN_OLD")))
PY
)"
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
  kill -0 $SRV 2>/dev/null || { echo "server died"; tail -50 "$RUN/server.log"; exit 1; }
  [ $(date +%s) -lt $deadline ] || { echo "load timeout"; tail -50 "$RUN/server.log"; exit 1; }
  sleep 5
done
echo "load_s=$(( $(date +%s) - T0 ))" >> "$RUN/commands.txt"
curl -sf "http://127.0.0.1:$PORT/health" > "$RUN/health.json"

# The full S1 in its default order: fresh, edit, long, medium.
echo "bench_start=$(date -Is)" >> "$RUN/commands.txt"
set -o pipefail
python3 "$CWD/bench/bench.py" --strata-dir "$STRATA" --url "http://127.0.0.1:$PORT" \
  --wait 30 --ours iq3_s_64gb --tests fresh,edit,long,medium --out "$RUN/bench.json" 2>&1 | tee "$RUN/bench.log"
echo "bench_end=$(date -Is)" >> "$RUN/commands.txt"

# Correctness probes after the timed read.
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
text = (out["choices"][0]["message"].get("content") or "").strip()
print("greedy:", repr(text[:80]), f"{out['wall_s']:.2f}s")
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
print("stream:", res["ttft_s"], "s to first token")

prompt2 = ("Napiši Python funkcijo, ki vrne vsoto kvadratov prvih n naravnih števil. "
           "Vrni samo kodo, brez razlage.")
body2 = {"model": "strata", "messages": [{"role": "user", "content": prompt2}], "max_tokens": 128,
         "temperature": 0.0, "reasoning_effort": "none", "stream": False}
t0 = time.time()
req = urllib.request.Request(base + "/v1/chat/completions", data=json.dumps(body2).encode(),
                             headers={"Content-Type": "application/json"})
out2 = json.load(urllib.request.urlopen(req, timeout=600))
out2["wall_s"] = round(time.time() - t0, 3)
text2 = (out2["choices"][0]["message"].get("content") or "").strip()
json.dump(out2, open(run + "/parity.json", "w"), indent=1, ensure_ascii=False)
print("parity:", repr(text2[:120]))
PY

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

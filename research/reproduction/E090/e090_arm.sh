#!/bin/bash
# E090-r01 arm: one fresh engine load of the I034 binary c0edbf9b on the I040 stack profile
# with the arm's declared speculation override, the full S1 in default order, then the fixed
# greedy/stream/128-token correctness probes.
# usage: bash e090_arm.sh RUN_DIR PORT SPEC LOOKUP [ENV=VALUE ...]
set -euo pipefail
RUN=$1; PORT=${2:?port}; SPEC=${3:?spec}; LOOKUP=${4:?lookup}; shift 4
EXTRA=("$@")
WT=/home/trav/p100-research/i034
EXE=$WT/build/split/strata-split-2
SHARED=/home/trav/inference/scream-flash-next
STRATA=$SHARED/strata-v0.2.9
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin
DYN=15
EXPECT_SHA=c0edbf9b8f6d8ea7bfc2b180d731795757385678a4cb2ea4e34663290c611d32

[ -x "$EXE" ] || { echo "missing control binary $EXE" >&2; exit 1; }
got=$(sha256sum "$EXE" | cut -d' ' -f1)
[ "$got" = "$EXPECT_SHA" ] || { echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1; }
mkdir -p "$RUN"
cd "$WT"

python3 - "$SHARED/profile.json" "$RUN/profile.json" "$EXE" "$WT" "$RUN" "$PORT" "$PLC" "$DYN" "$SPEC" "$LOOKUP" "${EXTRA[@]}" <<'PY'
import json, sys
src, out, exe, cwd, run, port, prof, dyn, spec, lookup = sys.argv[1:11]
extra = sys.argv[11:]
p = json.load(open(src))
p["exe"] = exe
p["cwd"] = cwd + "/engine"
p["log"] = run + "/engine.log"
p["port"] = int(port)
p["api_key"] = "none"
p["env"]["FNX_PROF"] = "0"   # as E010-r02/B001/I040
p["env"]["FNX_EXPERT_PROFILE"] = prof
p["env"]["FNX_EXPERT_DYN_GIB"] = dyn
argv = p["args"]
for flag, val in (("--spec", spec), ("--lookup", lookup)):
    i = argv.index(flag)
    argv[i + 1] = val
for kv in extra:
    k, _, v = kv.partition("=")
    if not k or not _:
        raise SystemExit(f"bad env override {kv!r}")
    p["env"][k] = v
json.dump(p, open(out, "w"), indent=1)
PY

{
  echo "# E090-r01 arm $(date -Is)"
  echo "run=$RUN port=$PORT spec=$SPEC lookup=$LOOKUP extra=${EXTRA[*]:-none}"
  echo "worktree=$WT head=$(git -C "$WT" rev-parse HEAD)"
  echo "binary=$EXE sha256=$(sha256sum "$EXE" | cut -d' ' -f1)"
  echo "placement=$PLC sha256=$(sha256sum "$PLC" | cut -d' ' -f1) dyn=$DYN"
  echo "strata=$STRATA sha=$(git -C "$STRATA" rev-parse HEAD)"
  echo "harness=$WT/bench/bench.py sha256=$(sha256sum "$WT/bench/bench.py" | cut -d' ' -f1)"
  echo "profile=$(sha256sum "$RUN/profile.json" | cut -d' ' -f1)"
  echo "effective_spec=$(python3 -c "import json,sys;a=json.load(open(sys.argv[1]))['args'];i=a.index('--spec');print(a[i+1])" "$RUN/profile.json")"
  echo "effective_lookup=$(python3 -c "import json,sys;a=json.load(open(sys.argv[1]))['args'];i=a.index('--lookup');print(a[i+1])" "$RUN/profile.json")"
  echo "draft_env=$(python3 - "$RUN/profile.json" <<'PY2'
import json, sys
e = json.load(open(sys.argv[1])).get("env", {})
print(" ".join(f"{k}={e.get(k, 'unset')}" for k in ("FNX_DRAFT_ADAPT", "FNX_DRAFT_MIN_P", "FNX_DRAFT_COST_LIVE",
      "FNX_MTP_EXPERTS", "FNX_MTP_NORM_STREAMS", "FNX_ROUND_MS", "FNX_DRAFT_ROW_MS", "FNX_DRAFT_CALL_MS")))
PY2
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
python3 "$WT/bench/bench.py" --strata-dir "$STRATA" --url "http://127.0.0.1:$PORT" \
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
  echo "leftovers:"; pgrep -ax strata-split-2 || true
} >> "$RUN/commands.txt"
echo "done $RUN"

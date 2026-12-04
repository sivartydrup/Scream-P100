#!/bin/bash
# I068-r01 S0: the pinned B evaluation profile (5,000 MiB + FNX_CKPT_TURN=1) on the i068-b binary:
# fresh load, health, one short greedy request, clean shutdown.
# usage: bash run_s0.sh ARTIFACT_ROOT
set -euo pipefail
ROOT=${1:?usage: run_s0.sh ARTIFACT_ROOT}
HERE=$(cd "$(dirname "$0")" && pwd)
B_WT=/home/trav/p100-research/i068-b
B_EXE=$B_WT/build/split/strata-split-2
B_SHA=${I068_B_SHA:-90bda05fe9d47c6c9d127e60a9b42cf01865bd18635d67c03b8272535bce6140}  # rebuilt from 85ac16c
STRATA=/home/trav/inference/scream-flash-next/strata-v0.2.9
SHARED=/home/trav/inference/scream-flash-next/profile.json
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin
PORT=20900
DIR=$ROOT/s0
mkdir -p "$DIR"

[ "$(sha256sum "$B_EXE" | cut -d' ' -f1)" = "$B_SHA" ] || { echo "B binary sha mismatch" >&2; exit 1; }
[ -z "$(pgrep -ax strata-split-2 || true)" ] || { echo "engine already running" >&2; exit 1; }
[ -z "$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000')" ] || { echo "cards busy" >&2; exit 1; }
! ss -ltn 2>/dev/null | grep -q ":$PORT " || { echo "port $PORT busy" >&2; exit 1; }

python3 - "$SHARED" "$DIR/profile.json" "$B_EXE" "$B_WT" "$DIR" "$PORT" "$PLC" <<'PY'
import json, sys
src, out, exe, cwd, run, port, prof = sys.argv[1:8]
p = json.load(open(src))
p["exe"] = exe
p["cwd"] = cwd + "/engine"
p["log"] = run + "/engine.log"
p["port"] = int(port)
p["api_key"] = "none"
p["args"][p["args"].index("--conversation-cache-mib") + 1] = "5000"
p["env"]["FNX_PROF"] = "0"
p["env"]["FNX_EXPERT_PROFILE"] = prof
p["env"]["FNX_EXPERT_DYN_GIB"] = "15"
p["env"]["FNX_CKPT_ALIGN"] = "1"
p["env"]["FNX_RESUME_ALIGN"] = "1"
p["env"]["FNX_CKPT_ALIGN_OLD"] = "0"
p["env"]["FNX_CKPT_TURN"] = "1"
json.dump(p, open(out, "w"), indent=1)
PY

{
  echo "# I068-r01 S0 $(date -Is)"
  echo "host=$(hostname)"
  echo "worktree=$B_WT head=$(git -C "$B_WT" rev-parse HEAD)"
  echo "exe=$B_EXE sha256=$(sha256sum "$B_EXE" | cut -d' ' -f1)"
  echo "placement=$PLC sha256=$(sha256sum "$PLC" | cut -d' ' -f1)"
  echo "strata=$STRATA sha=$(git -C "$STRATA" rev-parse HEAD)"
  echo "profile=$(sha256sum "$DIR/profile.json" | cut -d' ' -f1)"
  echo "meminfo:"; grep -E "MemTotal|MemAvailable" /proc/meminfo
  echo "gpu_before:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv,noheader
} > "$DIR/preflight.txt" 2>&1

cd "$B_WT"
T0=$(date +%s)
bash run.sh "$DIR" --port "$PORT" --config "$DIR/profile.json" --strata "$STRATA" > "$DIR/server.log" 2>&1 &
SRV=$!
deadline=$(( $(date +%s) + 1800 ))
until curl -sf "http://127.0.0.1:$PORT/health" | grep -q '"loaded": *true'; do
  kill -0 $SRV 2>/dev/null || { echo "server died"; tail -50 "$DIR/server.log"; exit 1; }
  [ $(date +%s) -lt $deadline ] || { echo "load timeout"; tail -50 "$DIR/server.log"; exit 1; }
  sleep 5
done
echo "load_s=$(( $(date +%s) - T0 ))" >> "$DIR/commands.txt"
curl -sf "http://127.0.0.1:$PORT/health" > "$DIR/health.json"
python3 - "$PORT" "$DIR" <<'PY'
import json, sys, time, urllib.request
port, run = sys.argv[1], sys.argv[2]
body = {"model": "strata", "messages": [{"role": "user", "content": "Reply with the single word ready."}],
        "max_tokens": 16, "temperature": 0.0, "reasoning_effort": "none", "stream": False}
t0 = time.time()
req = urllib.request.Request(f"http://127.0.0.1:{port}/v1/chat/completions", data=json.dumps(body).encode(),
                             headers={"Content-Type": "application/json"})
out = json.load(urllib.request.urlopen(req, timeout=600))
out["wall_s"] = round(time.time() - t0, 3)
json.dump(out, open(run + "/greedy.json", "w"), indent=1, ensure_ascii=False)
print("greedy:", repr((out["choices"][0]["message"].get("content") or "").strip()[:80]), f"{out['wall_s']:.2f}s")
PY

kill -INT $SRV 2>/dev/null || true
for i in $(seq 1 120); do kill -0 $SRV 2>/dev/null || break; sleep 1; done
kill -0 $SRV 2>/dev/null && kill -TERM $SRV 2>/dev/null || true
wait $SRV 2>/dev/null || true
sleep 2
{
  echo "stopped=$(date -Is)"
  echo "gpu_after:"; nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits
  echo "leftovers:"; pgrep -af 'strata-split-2|serve/server.py' || true
} >> "$DIR/commands.txt"
echo "I068-r01 S0 done $(date -Is)"

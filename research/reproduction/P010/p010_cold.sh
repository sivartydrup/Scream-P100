#!/bin/bash
# P010 cache probe: one fresh load, drop the PLE shard from page cache, then two identical 38,862-token reads.
set -euo pipefail
A=/home/trav/p100-research/artifacts/P010
BASE=/home/trav/p100-research/b001-control
SHARED=/home/trav/inference/scream-flash-next
STRATA=$SHARED/strata-v0.2.9
RUN=$A/cache-probe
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
p["env"]["FNX_PROF"] = "1"
if "FNX_EXPERT_PROFILE" in p["env"]:
    p["env"]["FNX_EXPERT_PROFILE"] = base + "/engine/data/expert-routes.bin"
json.dump(p, open(out, "w"), indent=1)
PY
cd "$BASE"
T0=$(date +%s)
bash run.sh "$RUN" --port "$PORT" --config "$RUN/profile.json" --strata "$STRATA" > "$RUN/server.log" 2>&1 &
SRV=$!
echo "server_pid=$SRV" > "$RUN/commands.txt"
trap 'kill -TERM $SRV 2>/dev/null || true' EXIT
deadline=$(( $(date +%s) + 1800 ))
until curl -sf "http://127.0.0.1:$PORT/health" | grep -q '"loaded": *true'; do
  kill -0 $SRV 2>/dev/null || { echo "server died"; tail -30 "$RUN/server.log"; exit 1; }
  [ $(date +%s) -lt $deadline ] || { echo "load timeout"; exit 1; }
  sleep 5
done
echo "load_s=$(( $(date +%s) - T0 ))" >> "$RUN/commands.txt"

grep -E "^Cached:|^MemAvailable:" /proc/meminfo > "$RUN/meminfo-before.txt"
python3 - "/home/trav/inference/models/scream-flash-next-iq3_s/Qwen3.8-Flash-Next-GSQ-RCO-IQ3_S-00002-of-00002.gguf" <<'PY'
import os, sys
p = sys.argv[1]
fd = os.open(p, os.O_RDONLY)
os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
os.close(fd)
print("fadvise DONTNEED done")
PY
sleep 2
grep -E "^Cached:|^MemAvailable:" /proc/meminfo > "$RUN/meminfo-after.txt"

python3 - "$PORT" "$BASE" "$STRATA" "$RUN" <<'PY'
import json, sys
port, base, strata, run = sys.argv[1:5]
sys.path.insert(0, base + "/bench")
import bench
b = bench.Bench(f"http://127.0.0.1:{port}", "strata", strata, 3600)
b.wait_loaded(30)
res = {}
for tag in ("cold", "warm"):
    r = b.long()
    res[tag] = r
    print(tag, r, flush=True)
json.dump(res, open(run + "/cache-probe.json", "w"), indent=1)
PY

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

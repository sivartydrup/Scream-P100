#!/bin/bash
# I067-r01: S1 on the matched 2,000 MiB and the 5,000 MiB agent arm (I040 stack, agent toggles),
# 3 fresh loads each, interleaved; then the I066 5,000 MiB switch cell is cited (profile diff
# identical modulo the diagnostic dump). usage: bash run_s1.sh ARTIFACT_ROOT
set -euo pipefail
ROOT=${1:?usage: run_s1.sh ARTIFACT_ROOT}
HERE=$(cd "$(dirname "$0")" && pwd)
WT=/home/trav/p100-research/b002
EXE=$WT/build/split/strata-split-2
STRATA=/home/trav/inference/scream-flash-next/strata-v0.2.9
SHARED=/home/trav/inference/scream-flash-next/profile.json
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin
TRANSCRIPT=/home/trav/p100-research/artifacts/I043/r01/record/transcript.json
EXPECT_SHA=ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f
EXPECT_TRANSCRIPT=2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b

[ -x "$EXE" ] || { echo "missing $EXE" >&2; exit 1; }
[ "$(sha256sum "$EXE" | cut -d' ' -f1)" = "$EXPECT_SHA" ] || { echo "binary sha mismatch" >&2; exit 1; }
[ -f "$TRANSCRIPT" ] || { echo "missing transcript; stop" >&2; exit 1; }
[ "$(sha256sum "$TRANSCRIPT" | cut -d' ' -f1)" = "$EXPECT_TRANSCRIPT" ] || { echo "transcript sha mismatch" >&2; exit 1; }
case "$(git -C "$WT" rev-parse HEAD)" in 06845f0b*) ;; *) echo "worktree head is not 06845f0b" >&2; exit 1 ;; esac

check_idle() {
  local b l
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy: $b" >&2; exit 1; }
  l=$( { pgrep -ax strata-split-2 || true; pgrep -af '[s]erve/server.py' || true; } )
  [ -z "$l" ] || { echo "engine already running: $l" >&2; exit 1; }
}

mkdir -p "$ROOT/s1"
{
  echo "# I067-r01 preflight $(date -Is)"
  echo "host=$(hostname)"
  echo "worktree=$WT head=$(git -C "$WT" rev-parse HEAD)"
  echo "exe=$EXE sha256=$(sha256sum "$EXE" | cut -d' ' -f1)"
  echo "transcript=$TRANSCRIPT sha256=$(sha256sum "$TRANSCRIPT" | cut -d' ' -f1)"
  echo "strata=$STRATA sha=$(git -C "$STRATA" rev-parse HEAD)"
  echo "shared_profile=$(sha256sum "$SHARED" | cut -d' ' -f1)"
  echo "placement=$(sha256sum "$PLC" | cut -d' ' -f1)"
  echo "meminfo:"; grep -E "MemTotal|MemAvailable|Cached|SwapTotal" /proc/meminfo
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used,utilization.gpu --format=csv
  echo "engines:"; pgrep -ax strata-split-2 || echo none
} > "$ROOT/preflight.txt" 2>&1

# The two profiles must differ only in --conversation-cache-mib (and paths/log/port).
python3 - "$SHARED" "$ROOT" <<'PY' | tee -a "$ROOT/preflight.txt"
import json, sys
shared, root = sys.argv[1], sys.argv[2]
out = []
for cache in ("2000", "5000"):
    p = json.load(open(shared))
    p["exe"] = "/home/trav/p100-research/b002/build/split/strata-split-2"
    p["cwd"] = "/home/trav/p100-research/b002/engine"
    p["log"] = f"{root}/s1/cache-{cache}/repeat-01/engine.log"
    p["port"] = 0
    p["api_key"] = "none"
    p["args"][p["args"].index("--conversation-cache-mib") + 1] = cache
    p["env"]["FNX_PROF"] = "0"
    p["env"]["FNX_EXPERT_PROFILE"] = "/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin"
    p["env"]["FNX_EXPERT_DYN_GIB"] = "15"
    p["env"]["FNX_CKPT_ALIGN"] = "1"
    p["env"]["FNX_RESUME_ALIGN"] = "1"
    p["env"]["FNX_CKPT_ALIGN_OLD"] = "0"
    out.append(p)
def norm(p):
    p = json.loads(json.dumps(p))
    for k in ("exe", "cwd", "log", "port"):
        p.pop(k, None)
    i = p["args"].index("--conversation-cache-mib") + 1
    p["args"][i] = "CACHE"
    return p
print("profiles_diff_only_cache:", norm(out[0]) == norm(out[1]))
print("switch_profile_note: I066-r01's 5,000 MiB switch profile matches the I067 switch config except FNX_DUMP_FIRST_LOGITS (the switch parity diagnostic); cite its 3 clean reps.")
PY
grep -q "profiles_diff_only_cache: True" "$ROOT/preflight.txt" || { echo "profile diff is not only the cache; stop" >&2; exit 1; }

PORT=20200
run_one() {  # cache rep
  local cache=$1 rep=$2
  local dir=$ROOT/s1/cache-$cache/repeat-$(printf '%02d' "$rep")
  if [ -f "$dir/done" ] && [ -f "$dir/bench.json" ]; then echo "$dir done; skip"; PORT=$((PORT + 1)); return 0; fi
  check_idle
  ! ss -ltn 2>/dev/null | grep -q ":$PORT " || { echo "port $PORT busy" >&2; exit 1; }
  echo "=== cache $cache rep $rep port $PORT $(date -Is)"
  rm -rf "$dir"; mkdir -p "$dir"
  bash "$HERE/i067_s1_arm.sh" "$dir" "$PORT" "$cache" > "$dir/driver.log" 2>&1
  python3 - "$dir/bench.json" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
missing = [k for k in ("fresh", "edit", "long", "medium") if k not in b]
if missing:
    raise SystemExit(f"bench.json missing {missing}")
print("bench keys:", sorted(b))
PY
  [ -z "$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')" ] || { echo "cards busy after $cache/$rep" >&2; exit 1; }
  touch "$dir/done"
  PORT=$((PORT + 1))
  sleep 3
}

for rep in 1 2 3; do
  if [ $((rep % 2)) -eq 1 ]; then run_one 2000 "$rep"; run_one 5000 "$rep"
  else run_one 5000 "$rep"; run_one 2000 "$rep"; fi
done
python3 "$HERE/analyze_i067.py" --root "$ROOT" 2>&1 | tee "$ROOT/analyze.log"
echo "I067-r01 done $(date -Is)"

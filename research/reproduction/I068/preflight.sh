#!/bin/bash
# I068-r01 preflight: host exclusivity/idleness, RAM, both binary shas, worktrees, shared inputs,
# profile normalized diffs, specs sha. usage: bash preflight.sh SPECS_SHA
set -euo pipefail
SPECS=${1:-unknown}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=/home/trav/p100-research/artifacts/I068/r01
CTRL_WT=/home/trav/p100-research/b002
B_WT=/home/trav/p100-research/i068-b
CTRL_EXE=$CTRL_WT/build/split/strata-split-2
B_EXE=$B_WT/build/split/strata-split-2
CTRL_SHA=ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f
B_SHA=${I068_B_SHA:-90bda05fe9d47c6c9d127e60a9b42cf01865bd18635d67c03b8272535bce6140}  # rebuilt from 85ac16c
TRANSCRIPT=/home/trav/p100-research/artifacts/I043/r01/record/transcript.json
SHARED=/home/trav/inference/scream-flash-next/profile.json
STRATA=/home/trav/inference/scream-flash-next/strata-v0.2.9
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin
OUT=$ROOT/preflight
mkdir -p "$OUT"

{
  echo "# I068-r01 preflight $(date -Is)"
  echo "specs_sha=$SPECS"
  echo "host=$(hostname) kernel=$(uname -r)"
  echo "worktrees:"
  echo "  control=$CTRL_WT head=$(git -C "$CTRL_WT" rev-parse HEAD) dirty=$(git -C "$CTRL_WT" status --porcelain | wc -l)"
  echo "  B=$B_WT head=$(git -C "$B_WT" rev-parse HEAD) dirty=$(git -C "$B_WT" status --porcelain | wc -l)"
  echo "binaries:"
  echo "  control=$CTRL_EXE size=$(stat -c%s "$CTRL_EXE") sha256=$(sha256sum "$CTRL_EXE" | cut -d' ' -f1) expected=$CTRL_SHA"
  echo "  B=$B_EXE size=$(stat -c%s "$B_EXE" 2>/dev/null || echo missing) sha256=$(sha256sum "$B_EXE" 2>/dev/null | cut -d' ' -f1) expected=$B_SHA"
  echo "shared inputs:"
  echo "  transcript=$TRANSCRIPT sha256=$(sha256sum "$TRANSCRIPT" | cut -d' ' -f1)"
  echo "  shared_profile=$SHARED sha256=$(sha256sum "$SHARED" | cut -d' ' -f1)"
  echo "  strata=$STRATA sha=$(git -C "$STRATA" rev-parse HEAD)"
  echo "  placement=$PLC sha256=$(sha256sum "$PLC" | cut -d' ' -f1)"
  echo "  bench_py control=$(sha256sum "$CTRL_WT/bench/bench.py" | cut -d' ' -f1) B=$(sha256sum "$B_WT/bench/bench.py" | cut -d' ' -f1)"
  echo "toolchain:"
  echo "  nvcc=$(/usr/local/cuda-12.8/bin/nvcc --version | tail -1)"
  echo "  g++13=$(/usr/bin/g++-13 --version | head -1) cmake=$(cmake --version | head -1)"
  echo "idleness:"
  echo "  engines=$(pgrep -ax strata-split-2 | wc -l) servers=$(pgrep -af '[s]erve/server.py' | wc -l)"
  echo "  listeners=$(ss -ltn | awk 'NR>1 && $4 ~ /:20[4-9][0-9][0-9]$/ {print $4}' | paste -sd, -)"
  echo "  gpu:"; nvidia-smi --query-gpu=index,name,memory.used,utilization.gpu,temperature.gpu,power.draw --format=csv
  echo "  load=$(uptime)"
  echo "  who:"; who
  echo "meminfo:"; grep -E "MemTotal|MemFree|MemAvailable|Cached|SwapTotal|SwapFree" /proc/meminfo
  echo "storage:"; df -h /home | tail -1
} > "$OUT/preflight.txt" 2>&1

python3 "$HERE/make_profile.py" > "$OUT/profile-create.log" 2>&1
# arm profiles: the shared profile with the declared diffs only
python3 - "$SHARED" "$OUT" <<'PY' >> "$OUT/profile-create.log" 2>&1
import json, sys, hashlib
shared, out = sys.argv[1], sys.argv[2]
PLC = "/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin"
def build(exe, cwd, tag, extra):
    p = json.load(open(shared))
    p["exe"] = exe; p["cwd"] = cwd + "/engine"; p["log"] = f"{out}/{tag}.log"; p["port"] = 0; p["api_key"] = "none"
    p["args"][p["args"].index("--conversation-cache-mib") + 1] = "5000"
    p["env"]["FNX_PROF"] = "0"; p["env"]["FNX_EXPERT_PROFILE"] = PLC; p["env"]["FNX_EXPERT_DYN_GIB"] = "15"
    p["env"]["FNX_CKPT_ALIGN"] = "1"; p["env"]["FNX_RESUME_ALIGN"] = "1"; p["env"]["FNX_CKPT_ALIGN_OLD"] = "0"
    p["env"].update(extra)
    return p
ctrl = build("/home/trav/p100-research/b002/build/split/strata-split-2", "/home/trav/p100-research/b002", "ctrl", {})
b = build("/home/trav/p100-research/i068-b/build/split/strata-split-2", "/home/trav/p100-research/i068-b", "b", {"FNX_CKPT_TURN": "1"})
print("declared arm profiles generated in memory; normalized diff control vs B:")
def norm(p):
    p = json.loads(json.dumps(p))
    for k in ("exe", "cwd", "log", "port"): p.pop(k, None)
    return p
a, c = norm(ctrl), norm(b)
print("  equal_except_env_FNX_CKPT_TURN=", {**a, "env": {**a["env"], "FNX_CKPT_TURN": "1"}} == c)
print("  control_env_has_FNX_CKPT_TURN=", "FNX_CKPT_TURN" in a["env"])
PY

grep -q "sha256=" "$OUT/profile-diff.txt" || { echo "profile diff missing" >&2; exit 1; }
echo "preflight written to $OUT"
cat "$OUT/preflight.txt"
cat "$OUT/profile-diff.txt"

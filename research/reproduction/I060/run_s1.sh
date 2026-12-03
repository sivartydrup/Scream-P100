#!/bin/bash
# I060-r01 S1: three fresh loads of the I058 engine 06845f0b rebuilt as ebb8ad20 (B002's S4
# binary) on the I040 stack profile (learned placement expert-routes-e010.bin, DYN 15) and S1
# in its default order. The only intentional difference from B002-r01's S1 arm is the binary:
# B002 ran S1 on the I034 binary c0edbf9b because I058's unconditional Session::bytes_held()
# dedup changes the conversation-cache eviction path.
# usage: bash run_s1.sh ARTIFACT_ROOT [PORT_BASE]
# The arm step reuses research/reproduction/B002/b002_s1_arm.sh verbatim (same harness and
# profile derivation); copy it beside this script or pass ARM=<path>.
set -euo pipefail
ROOT=${1:?usage: run_s1.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-19840}
REPEATS=${REPEATS:-3}
HERE=$(cd "$(dirname "$0")" && pwd)
ARM=${ARM:-$HERE/b002_s1_arm.sh}
WT=${WT:-/home/trav/p100-research/b002}
EXE=${EXE:-$WT/build/split/strata-split-2}
EXPECT_SHA=${EXPECT_SHA:-ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f}
EXPECT_HEAD=${EXPECT_HEAD:-06845f0ba2c533d4cb149e192d2241cc67692f0a}
EXPECT_BENCH_SHA=${EXPECT_BENCH_SHA:-88b6156f782e5f82f1660406465ed8fabb5a580012657771eecd684c86ad5e05}
SHARED=${SHARED:-/home/trav/inference/scream-flash-next}
B002_PROFILE=${B002_PROFILE:-/home/trav/p100-research/artifacts/B002/s1/repeat-01/profile.json}

[ -x "$EXE" ] || { echo "missing candidate binary $EXE" >&2; exit 1; }
got=$(sha256sum "$EXE" | cut -d' ' -f1)
[ "$got" = "$EXPECT_SHA" ] || { echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1; }
head=$(git -C "$WT" rev-parse HEAD)
[ "$head" = "$EXPECT_HEAD" ] || { echo "worktree head $head is not $EXPECT_HEAD" >&2; exit 1; }
bench=$(sha256sum "$WT/bench/bench.py" | cut -d' ' -f1)
[ "$bench" = "$EXPECT_BENCH_SHA" ] || { echo "bench/bench.py sha256 $bench != $EXPECT_BENCH_SHA" >&2; exit 1; }
[ -f "$ARM" ] || { echo "missing arm script $ARM (copy research/reproduction/B002/b002_s1_arm.sh)" >&2; exit 1; }
[ -x /usr/local/cuda-12.8/bin/nvcc ] || { echo "missing pinned nvcc" >&2; exit 1; }
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
left=$( { pgrep -ax strata-split-2 || true; pgrep -af '[s]erve/server.py' || true; } )
[ -z "$left" ] || { echo "engine processes already running:"$'\n'"$left" >&2; exit 1; }

mkdir -p "$ROOT/s1"
# The effective profile must be the I040 stack: compare the arm's derivation with B002's S1
# profile, modulo the per-arm exe/cwd/log/port fields.
python3 - "$SHARED/profile.json" "$ROOT/profile-check.json" "$EXE" "$WT" "$ROOT" "$PORT_BASE" "$B002_PROFILE" <<'PY' | tee "$ROOT/s1/profile-check.txt"
import json, sys
src, out, exe, cwd, root, port, b002 = sys.argv[1:8]
p = json.load(open(src))
p["exe"] = exe
p["cwd"] = cwd + "/engine"
p["log"] = root + "/profile-check.log"
p["port"] = int(port)
p["api_key"] = "none"
p["env"]["FNX_PROF"] = "0"
p["env"]["FNX_EXPERT_PROFILE"] = "/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin"
p["env"]["FNX_EXPERT_DYN_GIB"] = "15"
json.dump(p, open(out, "w"), indent=1)
b = json.load(open(b002))
def norm(x):
    x = json.loads(json.dumps(x))
    for k in ("exe", "cwd", "log", "port"):
        x.pop(k, None)
    return x
print("i060_profile_normalized_equals_b002_s1:", norm(p) == norm(b))
for k in sorted(set(p.get("env", {})) | set(b.get("env", {}))):
    if p["env"].get(k) != b["env"].get(k):
        print("env diff", k, p["env"].get(k), b["env"].get(k))
if p["args"] != b["args"]:
    print("args diff", p["args"], b["args"])
PY
grep -q "i060_profile_normalized_equals_b002_s1: True" "$ROOT/s1/profile-check.txt" || {
  echo "profile differs from B002's S1 (I040) profile; stop" >&2; exit 1; }

{
  echo "# I060-r01 S1 preflight $(date -Is)"
  echo "engine_worktree=$WT head=$head"
  echo "exe=$EXE sha256=$got (expect $EXPECT_SHA)"
  echo "b002_s4_provenance: /home/trav/p100-research/artifacts/B002/s4/branch26k/branch_trunc/32k/control/commands.txt"
  echo "  records exe=$EXE sha256=$got on worktree $WT"
  echo "repeats=$REPEATS port_base=$PORT_BASE"
  echo "strata=$SHARED/strata-v0.2.9 sha=$(git -C "$SHARED/strata-v0.2.9" rev-parse HEAD)"
  echo "placement=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin sha256=$(sha256sum /home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin | cut -d' ' -f1)"
  echo "shared_profile=$SHARED/profile.json sha256=$(sha256sum "$SHARED/profile.json" | cut -d' ' -f1)"
  echo "harness=$WT/bench/bench.py sha256=$bench (expect $EXPECT_BENCH_SHA)"
  echo "arm_script=$ARM sha256=$(sha256sum "$ARM" | cut -d' ' -f1)"
  echo "toolchain: $(/usr/local/cuda-12.8/bin/nvcc --version | tail -1); $(g++-13 --version | head -1); $(cmake --version | head -1)"
  echo "peer_symbols:"; nm -D --undefined-only "$EXE" | grep -i peer || echo "  none"
  echo "missing_libs:"; ldd "$EXE" | grep "not found" || echo "  none"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used,utilization.gpu --format=csv
} > "$ROOT/s1/preflight.txt" 2>&1

check_idle() {
  local b
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy before arm: $b" >&2; exit 1; }
}
port_free() {
  ! ss -ltn 2>/dev/null | grep -q ":$1 "
}

i=0
for n in $(seq 1 "$REPEATS"); do
  run=$(printf '%s/s1/repeat-%02d' "$ROOT" "$n")
  if [ -f "$run/done" ] && [ -f "$run/bench.json" ]; then
    echo "=== $run already done; skip"
    i=$((i + 1))
    continue
  fi
  check_idle
  port=$((PORT_BASE + i))
  port_free "$port" || { echo "port $port is busy" >&2; exit 1; }
  rm -rf "$run"
  mkdir -p "$run"
  echo "=== repeat $n port $port $(date -Is)"
  if ! bash "$ARM" "$run" "$port" learned "$EXE" "$WT" > "$run/driver.log" 2>&1; then
    echo "repeat $n failed; see $run/driver.log" >&2
    tail -40 "$run/driver.log" >&2
    exit 1
  fi
  python3 - "$run/bench.json" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
missing = [k for k in ("fresh", "edit", "long", "medium") if k not in b]
if missing:
    raise SystemExit(f"bench.json missing {missing}")
print("bench keys:", sorted(b))
PY
  busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$busy" ] || { echo "cards busy after repeat $n: $busy" >&2; exit 1; }
  port_free "$port" || { echo "port $port still busy after repeat $n" >&2; exit 1; }
  touch "$run/done"
  i=$((i + 1))
done
echo "I060-r01 S1 done $(date -Is)"

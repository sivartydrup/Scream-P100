#!/bin/bash
# B002 S1: five fresh loads of the I034 binary c0edbf9b on the I040 stack profile
# (learned placement expert-routes-e010.bin, FNX_EXPERT_DYN_GIB=15), S1 in default order.
# Preflight runs S1 on c0edbf9b: 06845f0b's I058 accounting fix changes the S1
# conversation-cache eviction path, so the S1 throughput control stays on the I040 binary.
# usage: bash run_s1.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail
ROOT=${1:?usage: run_s1.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-19810}
REPEATS=${REPEATS:-5}
HERE=$(cd "$(dirname "$0")" && pwd)
WT=${WT:-/home/trav/p100-research/i034}
EXE=${EXE:-$WT/build/split/strata-split-2}
EXPECT_SHA=${EXPECT_SHA:-c0edbf9b8f6d8ea7bfc2b180d731795757385678a4cb2ea4e34663290c611d32}
EXPECT_HEAD=${EXPECT_HEAD:-380f77a}

[ -x "$EXE" ] || { echo "missing I034 binary $EXE" >&2; exit 1; }
got=$(sha256sum "$EXE" | cut -d' ' -f1)
[ "$got" = "$EXPECT_SHA" ] || { echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1; }
head=$(git -C "$WT" rev-parse HEAD)
case "$head" in "$EXPECT_HEAD"*) ;; *) echo "worktree head $head is not $EXPECT_HEAD" >&2; exit 1 ;; esac
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }

mkdir -p "$ROOT/s1"
{
  echo "# B002 S1 preflight $(date -Is)"
  echo "engine_worktree=$WT head=$head"
  echo "exe=$EXE sha256=$got"
  echo "repeats=$REPEATS port_base=$PORT_BASE"
  echo "strata=/home/trav/inference/scream-flash-next/strata-v0.2.9 sha=$(git -C /home/trav/inference/scream-flash-next/strata-v0.2.9 rev-parse HEAD)"
  echo "placement=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin sha256=$(sha256sum /home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin | cut -d' ' -f1)"
  echo "harness=$WT/bench/bench.py sha256=$(sha256sum "$WT/bench/bench.py" | cut -d' ' -f1)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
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
  if ! bash "$HERE/b002_s1_arm.sh" "$run" "$port" learned "$EXE" "$WT" > "$run/driver.log" 2>&1; then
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
echo "B002 S1 done $(date -Is)"

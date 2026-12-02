#!/bin/bash
# E030-r04 engine arm: five alternating S1 pairs, control B002 (I034 c0edbf9b) vs the
# hand-scheduled engine (e030-r04 build-sched, FNX_ROWS_SCHED=1), on the I040 profile.
# usage: bash run_engine.sh ARTIFACT_ROOT [PORT_BASE]
set -euo pipefail
ROOT=${1:?usage: run_engine.sh ARTIFACT_ROOT [PORT_BASE]}
PORT_BASE=${2:-19900}
NPAIRS=${NPAIRS:-5}
HERE=$(cd "$(dirname "$0")" && pwd)
ARM=${ARM:-/home/trav/p100-research/artifacts/B002/scripts/b002_s1_arm.sh}
CTRL_WT=${CTRL_WT:-/home/trav/p100-research/i034}
CTRL_EXE=${CTRL_EXE:-$CTRL_WT/build/split/strata-split-2}
CAND_WT=${CAND_WT:-/home/trav/p100-research/e030-r04}
CAND_EXE=${CAND_EXE:-$CAND_WT/build-sched/split/strata-split-2}
mkdir -p "$ROOT"
[ -x "$CTRL_EXE" ] || { echo "missing control $CTRL_EXE" >&2; exit 1; }
[ -x "$CAND_EXE" ] || { echo "missing candidate $CAND_EXE" >&2; exit 1; }
{
  echo "# E030-r04 engine preflight $(date -Is)"
  echo "control=$CTRL_WT head=$(git -C "$CTRL_WT" rev-parse HEAD) exe=$CTRL_EXE sha256=$(sha256sum "$CTRL_EXE" | cut -d' ' -f1)"
  echo "candidate=$CAND_WT head=$(git -C "$CAND_WT" rev-parse HEAD) exe=$CAND_EXE sha256=$(sha256sum "$CAND_EXE" | cut -d' ' -f1)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
} > "$ROOT/preflight.txt" 2>&1

texts_equal() {
  python3 - "$1" "$2" <<'PY'
import json, sys
a, b = sys.argv[1], sys.argv[2]
def text(base, f):
    x = json.load(open(base + "/" + f))
    if f == "stream.json":
        return x.get("text")
    return (x["choices"][0]["message"].get("content") or "")
for f in ("parity.json", "greedy.json", "stream.json"):
    if text(a, f) != text(b, f):
        print("PARITY MISMATCH", f, a, b); sys.exit(1)
print("parity ok")
PY
}

check_idle() {
  local b
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy: $b" >&2; exit 1; }
}

port=$PORT_BASE
arm() {
  local run=$1 exe=$2 wt=$3
  if [ -f "$run/done" ]; then echo "skip $run"; port=$((port+1)); return 0; fi
  check_idle
  rm -rf "$run"; mkdir -p "$run"
  echo "=== $run $(date -Is)"
  bash "$ARM" "$run" "$port" learned "$exe" "$wt" > "$run/driver.log" 2>&1
  local rc=$?
  echo "rc=$rc" >> "$run/driver.log"
  [ "$rc" -eq 0 ] || { echo "arm failed rc=$rc"; tail -30 "$run/driver.log"; return "$rc"; }
  check_idle
  touch "$run/done"
  port=$((port+1))
}

for i in $(seq 1 "$NPAIRS"); do
  d="$ROOT/pair-$(printf '%02d' "$i")"
  if [ $((i % 2)) -eq 1 ]; then order="control candidate"; else order="candidate control"; fi
  for a in $order; do
    if [ "$a" = control ]; then arm "$d/control" "$CTRL_EXE" "$CTRL_WT" || exit 1
    else arm "$d/candidate" "$CAND_EXE" "$CAND_WT" || exit 1; fi
  done
  texts_equal "$d/control" "$d/candidate" || exit 1
done
python3 "$HERE/summarize_engine.py" "$ROOT" | tee "$ROOT/summary.md"
echo "E030-r04 engine done $(date -Is)" > "$ROOT/DONE"

#!/bin/bash
# I043-r01 orchestration: record the session once, then replay cells on fresh loads.
# usage: bash run_i043.sh ARTIFACT_ROOT [--matrix]
set -euo pipefail
ROOT=${1:?usage: run_i043.sh ARTIFACT_ROOT [--matrix]}
MATRIX=${2:-}
HERE=$(cd "$(dirname "$0")" && pwd)
WT=/home/trav/p100-research/b002
EXE=$WT/build/split/strata-split-2
STRATA=/home/trav/inference/scream-flash-next/strata-v0.2.9
SHARED=/home/trav/inference/scream-flash-next/profile.json
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin
EXPECT_SHA=ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f
EXPECT_HEAD=06845f0b
TRANSCRIPT=$ROOT/record/transcript.json

[ -x "$EXE" ] || { echo "missing $EXE" >&2; exit 1; }
got=$(sha256sum "$EXE" | cut -d' ' -f1)
[ "$got" = "$EXPECT_SHA" ] || { echo "binary sha256 $got != $EXPECT_SHA" >&2; exit 1; }
case "$(git -C "$WT" rev-parse HEAD)" in "$EXPECT_HEAD"*) ;; *) echo "worktree head is not $EXPECT_HEAD" >&2; exit 1 ;; esac
grep -q FNX_CKPT_ALIGN "$WT/engine/src/session.cpp" || { echo "FNX_CKPT_ALIGN missing" >&2; exit 1; }
grep -q FNX_RESUME_ALIGN "$WT/engine/src/session.cpp" || { echo "FNX_RESUME_ALIGN missing" >&2; exit 1; }
grep -q FNX_CKPT_ALIGN_OLD "$WT/engine/src/session.cpp" || { echo "FNX_CKPT_ALIGN_OLD missing" >&2; exit 1; }

check_idle() {
  local b l
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy: $b" >&2; exit 1; }
  l=$( { pgrep -ax strata-split-2 || true; pgrep -af '[s]erve/server.py' || true; } )
  [ -z "$l" ] || { echo "engine already running: $l" >&2; exit 1; }
}

mkdir -p "$ROOT"
{
  echo "# I043-r01 preflight $(date -Is)"
  echo "host=$(hostname)"
  echo "worktree=$WT head=$(git -C "$WT" rev-parse HEAD)"
  echo "exe=$EXE sha256=$got"
  echo "strata=$STRATA sha=$(git -C "$STRATA" rev-parse HEAD)"
  echo "shared_profile=$(sha256sum "$SHARED" | cut -d' ' -f1)"
  echo "placement=$(sha256sum "$PLC" | cut -d' ' -f1)"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used,utilization.gpu --format=csv
  echo "engines:"; pgrep -ax strata-split-2 || echo none
  echo "peer_symbols:"; nm -D --undefined-only "$EXE" | grep -i peer || echo " none"
  echo "missing_libs:"; ldd "$EXE" | grep "not found" || echo " none"
  echo "toggles: FNX_CKPT_ALIGN/FNX_RESUME_ALIGN/FNX_CKPT_ALIGN_OLD present"
} > "$ROOT/preflight.txt" 2>&1

PORT=19920
run_one() {  # cell arm rep
  local cell=$1 arm=$2 rep=$3
  local dir=$ROOT/$cell/$arm/rep-$(printf '%02d' "$rep")
  if [ -f "$dir/result.json" ]; then echo "$dir done; skip"; PORT=$((PORT + 1)); return 0; fi
  check_idle
  ! ss -ltn 2>/dev/null | grep -q ":$PORT " || { echo "port $PORT busy" >&2; exit 1; }
  echo "=== $cell $arm rep $rep port $PORT $(date -Is)"
  mkdir -p "$dir"
  python3 "$HERE/i043_session.py" --worktree "$WT" --out-root "$ROOT" --strata-dir "$STRATA" \
    --shared-profile "$SHARED" --placement "$PLC" --cell "$cell" --arm "$arm" --rep "$rep" --port "$PORT" \
    --transcript "$TRANSCRIPT" 2>&1 | tee "$dir/driver.log"
  PORT=$((PORT + 1))
  sleep 3
}

if [ ! -f "$TRANSCRIPT" ]; then
  run_one record full 0
else
  echo "transcript exists: $TRANSCRIPT"
fi

if [ "$MATRIX" != "--matrix" ]; then
  echo "record/transcript only; pass --matrix to run cells"
  exit 0
fi

for rep in 1 2 3; do
  if [ $((rep % 2)) -eq 1 ]; then run_one growing full "$rep"; run_one growing park "$rep"
  else run_one growing park "$rep"; run_one growing full "$rep"; fi
done
run_one rollback full 1
run_one rollback park 1
run_one switch full 1
run_one switch park 1
python3 "$HERE/analyze_i043.py" --root "$ROOT" 2>&1 | tee "$ROOT/analyze.log"
echo "I043-r01 done $(date -Is)"

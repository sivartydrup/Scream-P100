#!/bin/bash
# I064-r01: two-conversation 32K switch cell at 2,000/3,200/3,500 MiB, 3 reps each.
# usage: bash run_i064.sh ARTIFACT_ROOT
set -euo pipefail
ROOT=${1:?usage: run_i064.sh ARTIFACT_ROOT}
HERE=$(cd "$(dirname "$0")" && pwd)
I043=/home/trav/p100-research/artifacts/I043/r01
WT=/home/trav/p100-research/b002
EXE=$WT/build/split/strata-split-2
STRATA=/home/trav/inference/scream-flash-next/strata-v0.2.9
SHARED=/home/trav/inference/scream-flash-next/profile.json
PLC=/home/trav/p100-research/artifacts/E010/placement/expert-routes-e010.bin
TRANSCRIPT=$I043/record/transcript.json
EXPECT_SHA=ebb8ad201c33ced7c32d9b2d3f120646bb5c721bc3ba754211ed4736cddb0e6f
EXPECT_TRANSCRIPT=2f434f4f5f110d28d8792722ebe14ed390e4f6a901159ba97e5186dd0294d96b

[ -x "$EXE" ] || { echo "missing $EXE" >&2; exit 1; }
[ "$(sha256sum "$EXE" | cut -d' ' -f1)" = "$EXPECT_SHA" ] || { echo "binary sha mismatch" >&2; exit 1; }
[ -f "$TRANSCRIPT" ] || { echo "missing I043 transcript $TRANSCRIPT; stop" >&2; exit 1; }
[ "$(sha256sum "$TRANSCRIPT" | cut -d' ' -f1)" = "$EXPECT_TRANSCRIPT" ] || { echo "transcript sha mismatch" >&2; exit 1; }
case "$(git -C "$WT" rev-parse HEAD)" in 06845f0b*) ;; *) echo "worktree head is not 06845f0b" >&2; exit 1 ;; esac

check_idle() {
  local b l
  b=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
  [ -z "$b" ] || { echo "cards busy: $b" >&2; exit 1; }
  l=$( { pgrep -ax strata-split-2 || true; pgrep -af '[s]erve/server.py' || true; } )
  [ -z "$l" ] || { echo "engine already running: $l" >&2; exit 1; }
}

mkdir -p "$ROOT"
{
  echo "# I064-r01 preflight $(date -Is)"
  echo "host=$(hostname)"
  echo "worktree=$WT head=$(git -C "$WT" rev-parse HEAD)"
  echo "exe=$EXE sha256=$(sha256sum "$EXE" | cut -d' ' -f1)"
  echo "transcript=$TRANSCRIPT sha256=$(sha256sum "$TRANSCRIPT" | cut -d' ' -f1)"
  echo "strata=$STRATA sha=$(git -C "$STRATA" rev-parse HEAD)"
  echo "shared_profile=$(sha256sum "$SHARED" | cut -d' ' -f1)"
  echo "placement=$(sha256sum "$PLC" | cut -d' ' -f1)"
  echo "meminfo:"; grep -E "MemTotal|MemFree|MemAvailable|Cached|SwapTotal" /proc/meminfo
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used,utilization.gpu --format=csv
  echo "engines:"; pgrep -ax strata-split-2 || echo none
  echo "toggles: FNX_CKPT_ALIGN/FNX_RESUME_ALIGN/FNX_CKPT_ALIGN_OLD present"
} > "$ROOT/preflight.txt" 2>&1

PORT=20000
run_one() {  # budget rep
  local budget=$1 rep=$2
  local out=$ROOT/cache-$budget
  local dir=$out/switch/park/rep-$(printf '%02d' "$rep")
  if [ -f "$dir/result.json" ]; then echo "$dir done; skip"; PORT=$((PORT + 1)); return 0; fi
  check_idle
  ! ss -ltn 2>/dev/null | grep -q ":$PORT " || { echo "port $PORT busy" >&2; exit 1; }
  echo "=== cache $budget rep $rep port $PORT $(date -Is)"
  mkdir -p "$dir"
  python3 "$HERE/i043_session.py" --worktree "$WT" --out-root "$out" --strata-dir "$STRATA" \
    --shared-profile "$SHARED" --placement "$PLC" --cell switch --arm park --rep "$rep" --port "$PORT" \
    --cache-mib "$budget" --ckpt-old 0 --transcript "$TRANSCRIPT" --host-ram 2>&1 | tee "$dir/driver.log"
  PORT=$((PORT + 1))
  sleep 3
}

# Interleave the budgets across reps (2000/3200/3500, 3500/3200/2000, 2000/3200/3500).
for rep in 1 2 3; do
  if [ $((rep % 2)) -eq 1 ]; then
    run_one 2000 "$rep"; run_one 3200 "$rep"; run_one 3500 "$rep"
  else
    run_one 3500 "$rep"; run_one 3200 "$rep"; run_one 2000 "$rep"
  fi
done
python3 "$HERE/analyze_i064.py" --root "$ROOT" 2>&1 | tee "$ROOT/analyze.log"
echo "I064-r01 done $(date -Is)"

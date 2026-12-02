#!/bin/bash
# E030-r04 microbench: build the control (FNX_ROWS_SCHED=0) and the hand-scheduled
# (FNX_ROWS_SCHED=1) gate from the candidate branch, screen them twice in ABBA order on
# the real IQ3_S gate|up and IQ4_NL down rows, and compare outputs bitwise.
# usage: bash run_micro.sh ARTIFACT_ROOT [LAYER]
set -euo pipefail
ROOT=${1:?usage: run_micro.sh ARTIFACT_ROOT [LAYER]}
LAYER=${2:-17}
WT=${WT:-/home/trav/p100-research/e030-r04}
GG=${GG:-/home/trav/p100-research/i034/third_party/llama.cpp}
MODEL=${MODEL:-/home/trav/inference/models/scream-flash-next-iq3_s/Qwen3.8-Flash-Next-GSQ-RCO-IQ3_S-00001-of-00002.gguf}
NVCC=${NVCC:-/usr/local/cuda-12.8/bin/nvcc}
BIN=$ROOT/bin
MIC=$ROOT/micro
mkdir -p "$BIN" "$MIC"
busy=$(nvidia-smi --query-gpu=index,memory.used --format=csv,noheader,nounits | awk -F', ' '$2 > 1000 {print $1": "$2" MiB"}')
[ -z "$busy" ] || { echo "cards already in use: $busy" >&2; exit 1; }
{
  echo "# E030-r04 microbench preflight $(date -Is)"
  echo "worktree=$WT head=$(git -C "$WT" rev-parse HEAD)"
  echo "layer=$LAYER model=$MODEL"
  echo "gpu:"; nvidia-smi --query-gpu=index,name,memory.used --format=csv
} > "$ROOT/preflight.txt" 2>&1

build() {
  local s=$1 out=$2
  "$NVCC" -O3 -std=c++17 --use_fast_math --expt-relaxed-constexpr -Wno-deprecated-gpu-targets \
    -arch=sm_60 -DFNX_NCARD=2 -DFNX_ARCH=60 -DFNX_27B=0 -DFNX_HOSTRING=1 -DFNX_ROWS_SCHED=$s \
    -I"$WT/engine/src" -I"$WT/engine/tools" -I"$GG/ggml/src/ggml-cuda" -I"$GG/ggml/src" -I"$GG/ggml/include" \
    "$WT/engine/tools/e030_r04_micro.cu" "$WT/engine/src/gguf.cpp" -o "$out" -lpthread
}
echo "=== build $(date -Is)"
if [ "${SKIP_BUILD:-0}" != "1" ]; then
  build 0 "$BIN/e030_r04_ctl" > "$MIC/build-ctl.log" 2>&1
  build 1 "$BIN/e030_r04_sched" > "$MIC/build-sched.log" 2>&1
fi
sha256sum "$BIN/e030_r04_ctl" "$BIN/e030_r04_sched" | tee "$MIC/bin-sha256.txt"
for b in ctl sched; do
  /usr/local/cuda-12.8/bin/cuobjdump --dump-resource-usage "$BIN/e030_r04_$b" 2>/dev/null \
    | grep -A1 "ILi21ELi4ELi256ELi2ELi0" | grep REG | head -1 | sed "s/^/$b T=4 IQ3_S /" | tee -a "$MIC/resource.txt" || true
  /usr/local/cuda-12.8/bin/cuobjdump --dump-resource-usage "$BIN/e030_r04_$b" 2>/dev/null \
    | grep -A1 "ILi21ELi16ELi256ELi2ELi0" | grep REG | head -1 | sed "s/^/$b T=16 IQ3_S /" | tee -a "$MIC/resource.txt" || true
done

run() {
  local name=$1 bin=$2
  echo "=== micro $name $(date -Is)"
  "$BIN/e030_r04_$bin" "$MODEL" "$LAYER" "$MIC/$name" 2>&1 | tee "$MIC/$name.log"
}
run ctl-run1 ctl
run sched-run1 sched
run sched-run2 sched
run ctl-run2 ctl

for shape in gu down; do
  if cmp -s "$MIC/ctl-run1.$shape.bin" "$MIC/sched-run1.$shape.bin" &&
     cmp -s "$MIC/ctl-run1.$shape.bin" "$MIC/sched-run2.$shape.bin" &&
     cmp -s "$MIC/ctl-run1.$shape.bin" "$MIC/ctl-run2.$shape.bin"; then
    echo "$shape parity: BITWISE" | tee "$MIC/parity.txt"
  else
    echo "$shape parity: DIFFERS" | tee "$MIC/parity.txt"
  fi
done
python3 "$(dirname "$0")/summarize_micro.py" "$MIC" | tee "$MIC/summary.txt"

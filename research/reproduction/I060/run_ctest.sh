#!/bin/bash
# I060-r01 S0/CTest: build the ten registered CPU unit tests for the I058 engine 06845f0b in a
# separate test tree with the same pinned toolchain and configure options as build.sh, then run
# ctest. Does not rebuild or overwrite the measured binary in $WT/build/split.
# usage: bash run_ctest.sh OUT_DIR
set -euo pipefail
OUT=${1:?usage: run_ctest.sh OUT_DIR}
WT=${WT:-/home/trav/p100-research/b002}
B=${B:-$WT/build-tests}
NVCC=/usr/local/cuda-12.8/bin/nvcc
HOSTCXX=/usr/bin/g++-13
GG=${GG:-$WT/third_party/llama.cpp}
TARGETS=(split_batch_plan_test split_pf_ring_plan_test split_card_check_test split_rope_test
         split_sfnx_input_test split_peer_policy_test split_rccl_policy_test split_selftest_policy_test
         split_cpu_experts_test split_cpu_exact_test)

[ -x "$NVCC" ] || { echo "missing $NVCC" >&2; exit 1; }
[ -x "$HOSTCXX" ] || { echo "missing $HOSTCXX" >&2; exit 1; }
[ -f "$GG/ggml/src/ggml-cuda/vecdotq.cuh" ] || { echo "missing pinned llama.cpp checkout $GG" >&2; exit 1; }
mkdir -p "$OUT"

{
  echo "# I060-r01 S0/CTest $(date -Is)"
  echo "worktree=$WT head=$(git -C "$WT" rev-parse HEAD) status=$(git -C "$WT" status --porcelain | wc -l) changed files"
  echo "test_build=$B (separate from $WT/build)"
  echo "nvcc=$NVCC version=$($NVCC --version | tail -1)"
  echo "hostcxx=$HOSTCXX version=$($HOSTCXX --version | head -1)"
  echo "cmake=$(cmake --version | head -1)"
  echo "ggml=$GG sha=$(git -C "$GG" rev-parse HEAD)"
} | tee "$OUT/preflight.txt"

cmake -S "$WT" -B "$B" -DCMAKE_BUILD_TYPE=Release -DSCREAM_ENGINE_DIR="$WT/engine" \
  -DCMAKE_CUDA_COMPILER="$NVCC" -DCMAKE_CUDA_HOST_COMPILER="$HOSTCXX" \
  -DCMAKE_CXX_COMPILER="$HOSTCXX" -DCMAKE_CUDA_ARCHITECTURES=60 -DSTRATA_SPLIT_ARCH=60 \
  -DSTRATA_SPLIT_CARDS=2 -DSTRATA_SPLIT_PF_JOB=96 -DSTRATA_GGML_DIR="$GG" \
  -DSTRATA_BUILD_TESTS=ON 2>&1 | tee "$OUT/configure.log"

set -o pipefail
nice -n 10 cmake --build "$B" --target "${TARGETS[@]}" -j 8 2>&1 | tee "$OUT/build-tests.log"

ctest --test-dir "$B" -N 2>&1 | tee "$OUT/ctest-list.log"
ctest --test-dir "$B" --output-on-failure 2>&1 | tee "$OUT/ctest.log"
echo "I060-r01 CTest done $(date -Is)"

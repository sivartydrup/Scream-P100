#!/bin/bash
# E030-r04 engine build: the committed candidate at e030-r04 with FNX_ROWS_SCHED=1.
set -euo pipefail
WT=${WT:-/home/trav/p100-research/e030-r04}
GG=${GG:-/home/trav/p100-research/i034/third_party/llama.cpp}
ROOT=${1:-/home/trav/p100-research/artifacts/E030/r04}
mkdir -p "$ROOT"
cd "$WT"
git status --short
cmake -S "$WT" -B "$WT/build-sched" -DCMAKE_BUILD_TYPE=Release -DSCREAM_ENGINE_DIR="$WT/engine" \
  -DCMAKE_CUDA_COMPILER=/usr/local/cuda-12.8/bin/nvcc -DCMAKE_CUDA_HOST_COMPILER=g++-13 -DCMAKE_CXX_COMPILER=g++-13 \
  -DCMAKE_CUDA_ARCHITECTURES=60 -DSTRATA_SPLIT_ARCH=60 -DSTRATA_SPLIT_CARDS=2 -DSTRATA_SPLIT_PF_JOB=96 \
  -DSTRATA_GGML_DIR="$GG" -DCUDAToolkit_ROOT=/usr/local/cuda-12.8 \
  -DCMAKE_CUDA_FLAGS=-DFNX_ROWS_SCHED=1 2>&1 | tee "$ROOT/engine-build.log"
cmake --build "$WT/build-sched" --target strata-split-2 -j 8 2>&1 | tee -a "$ROOT/engine-build.log"
sha256sum "$WT/build-sched/split/strata-split-2" | tee "$ROOT/engine-build.sha256"

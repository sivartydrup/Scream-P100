// e030_prompt.cu: E030-r02's prompt-path gate. Runs the prompt expert kernel (gemm4, src/p100_iq_gemm.cuh) on real blk.17
// IQ3_S gate|up rows of one card (K 2560, n_out 640) in the GGUF layout and in the two repacked layouts, at the prompt path's
// shapes (a job of 2 rows, the engine's typical chunk; 48 rows, one 48-token tile; 96 rows, two tiles = PF_JOB). Prints CSV
// and checks the layouts give bitwise-equal outputs.
//
//   bin/e030_prompt MODEL.gguf [layer] [out.csv]
#include "model.hpp"

#include <cuda_fp16.h>
#include <cuda_runtime.h>

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <stdexcept>
#include <string>
#include <vector>

#define GGML_COMMON_DECL_CUDA
#define GGML_COMMON_IMPL_CUDA
#include "ggml-common.h"
#include "p100_iq_gemm.cuh"

namespace strata {
namespace kernels {
namespace p100f {
namespace iqg {
#include "e030_prompt_kernel.inc"
}  // namespace iqg
}  // namespace p100f
}  // namespace kernels
}  // namespace strata

using namespace fnx;
namespace iqg = strata::kernels::p100f::iqg;

namespace e030p {

inline void repack_block(const uint8_t* s, uint8_t* d) {
    std::memset(d, 0, 112);
    std::memcpy(d + 0, s + 2, 64);
    std::memcpy(d + 64, s + 74, 32);
    std::memcpy(d + 96, s + 66, 8);
    std::memcpy(d + 104, s + 106, 4);
    std::memcpy(d + 108, s + 0, 2);
}
inline void repack_block2(const uint8_t* s, uint8_t* d) {
    const uint16_t dh = uint16_t(s[0]) | (uint16_t(s[1]) << 8);
    for (int ib = 0; ib < 8; ++ib) {
        uint8_t* o = d + 16 * ib;
        std::memcpy(o + 0, s + 2 + 8 * ib, 8);
        std::memcpy(o + 8, s + 74 + 4 * ib, 4);
        o[12] = s[66 + ib];
        o[13] = (s[106 + ib / 2] >> (4 * (ib & 1))) & 15;
        o[14] = uint8_t(dh & 255);
        o[15] = uint8_t(dh >> 8);
    }
}

}  // namespace e030p

int main(int argc, char** argv) {
    if (argc < 2) {
        std::fprintf(stderr, "usage: e030_prompt MODEL.gguf [layer] [out.csv]\n");
        return 2;
    }
    const std::string path = argv[1];
    const int layer = argc >= 3 ? std::atoi(argv[2]) : 17;
    const std::string csvp = argc >= 4 ? argv[3] : "";
    try {
        Gguf gg(path);
        const std::string gn = "blk." + std::to_string(layer) + ".ffn_gate_exps.weight";
        const std::string un = "blk." + std::to_string(layer) + ".ffn_up_exps.weight";
        const Tensor* tg = gg.find(gn);
        const Tensor* tu = gg.find(un);
        if (!tg || !tu) throw std::runtime_error("e030_prompt: no " + gn + " / " + un);
        if (tg->type != T_IQ3_S || tu->type != T_IQ3_S) throw std::runtime_error("e030_prompt: the layer is not IQ3_S");
        const int K = int(tg->ne[0]), NR = int(tg->ne[1]), E = int(tg->ne[2]);
        const size_t rb0 = tg->row_bytes();
        if (rb0 % 110) throw std::runtime_error("e030_prompt: row bytes are not IQ3_S blocks");
        const int nb = int(rb0 / 110);
        const int ff0 = ff_lo(NCARD, 0), ff1 = ff_hi(NCARD, 0);
        const int R = ff1 - ff0, N = 2 * R;
        const int NE = 10;   // experts a job set: TOPK
        if (E < NE) throw std::runtime_error("e030_prompt: too few experts");
        const size_t gb[3] = {110, 112, 128};
        const size_t rb[3] = {rb0, size_t(nb) * 112, size_t(nb) * 128};
        std::printf("e030p: model=%s layer=%d K=%d n_out=%d experts=%d shapes=2/48/96 rows\n", path.c_str(), layer, K, N, NE);
        // the card's gate|up rows of NE experts, in the three layouts
        std::vector<std::vector<uint8_t>> host(3);
        for (int l = 0; l < 3; ++l) host[l].assign(size_t(NE) * size_t(N) * rb[l], 0);
        for (int e = 0; e < NE; ++e) {
            for (int r = 0; r < N; ++r) {
                const Tensor& t = r < R ? *tg : *tu;
                const int rr = r < R ? ff0 + r : ff0 + (r - R);
                const uint8_t* src = t.data + (size_t(e) * NR + rr) * rb0;
                std::memcpy(&host[0][size_t(e) * size_t(N) * rb[0] + size_t(r) * rb[0]], src, rb0);
                for (int b = 0; b < nb; ++b) {
                    e030p::repack_block(src + size_t(b) * 110, &host[1][size_t(e) * size_t(N) * rb[1] + size_t(r) * rb[1] + size_t(b) * 112]);
                    e030p::repack_block2(src + size_t(b) * 110, &host[2][size_t(e) * size_t(N) * rb[2] + size_t(r) * rb[2] + size_t(b) * 128]);
                }
            }
        }
        std::vector<char*> d(3, nullptr);
        for (int l = 0; l < 3; ++l) {
            cudaMalloc(&d[l], host[l].size());
            cudaMemcpy(d[l], host[l].data(), host[l].size(), cudaMemcpyHostToDevice);
        }
        // one activation set per shape: rows 0..NE*rs-1, half values with a fixed pattern
        std::vector<__half> xh;
        uint16_t* d_x = nullptr;
        std::vector<float*> d_y(3, nullptr);
        const int shapes[3] = {2, 48, 96};
        const int NBUF = NE * 96;
        xh.resize(size_t(NBUF) * K);
        for (size_t i = 0; i < xh.size(); ++i) xh[i] = __float2half(float(int(i % 17) - 8) / 32.0f);
        cudaMalloc(&d_x, xh.size() * 2);
        cudaMemcpy(d_x, xh.data(), xh.size() * 2, cudaMemcpyHostToDevice);
        for (int l = 0; l < 3; ++l) {
            cudaMalloc(&d_y[l], size_t(NBUF) * size_t(N) * 4);
            cudaMemset(d_y[l], 0, size_t(NBUF) * size_t(N) * 4);
        }
        auto sync = [&]() {
            const cudaError_t e = cudaDeviceSynchronize();
            if (e != cudaSuccess) throw std::runtime_error(std::string("cuda: ") + cudaGetErrorString(e));
        };
        std::vector<int32_t> bounds(NE + 1, 0);
        auto launch = [&](int rp, int rows) {
            for (int e = 0; e <= NE; ++e) bounds[e] = e * rows;
            if (rp == 0)
                iqg::launch4(T_IQ3_S, d[0], size_t(N) * rb[0], rb[0], N, K, d_x, K, bounds.data(), NE, d_y[0], N, nullptr);
            else
                iqg::launch4_rp(rp, d[rp], size_t(N) * rb[rp], rb[rp], N, K, d_x, K, bounds.data(), NE, d_y[rp], N, nullptr);
        };
        // parity: every layout bitwise equal on every shape
        for (int si = 0; si < 3; ++si) {
            const int rows = shapes[si];
            for (int rp = 0; rp < 3; ++rp) launch(rp, rows);
            sync();
            std::vector<std::vector<float>> y(3);
            for (int rp = 0; rp < 3; ++rp) {
                y[rp].resize(size_t(NE) * rows * N);
                cudaMemcpy(y[rp].data(), d_y[rp], y[rp].size() * 4, cudaMemcpyDeviceToHost);
            }
            for (int rp = 1; rp < 3; ++rp) {
                size_t diff = 0;
                for (size_t i = 0; i < y[0].size(); ++i) diff += std::memcmp(&y[0][i], &y[rp][i], 4) != 0;
                std::printf("e030p: parity rows=%d layout %d vs 0: %zu of %zu floats differ\n", rows, rp, diff, y[0].size());
                if (diff) return 1;
            }
        }
        // boost the clock before timing
        {
            for (int i = 0; i < 1500; ++i)
                for (int rp = 0; rp < 3; ++rp) launch(rp, 48);
            sync();
        }
        auto sample_ms = [&](int rp, int rows, int B) {
            cudaEvent_t e0, e1;
            cudaEventCreate(&e0);
            cudaEventCreate(&e1);
            cudaEventRecord(e0);
            for (int i = 0; i < B; ++i) launch(rp, rows);
            cudaEventRecord(e1);
            sync();
            float ms = 0.f;
            cudaEventElapsedTime(&ms, e0, e1);
            cudaEventDestroy(e0);
            cudaEventDestroy(e1);
            return double(ms) / B;
        };
        FILE* csv = csvp.empty() ? nullptr : std::fopen(csvp.c_str(), "w");
        if (csv) std::fprintf(csv, "msg,rp,rows,samples,batch,median_ms,min_ms,max_ms,paired_vs_gguf_pct,paired_lo,paired_hi,bytes,GBps\n");
        const int samples = 11;
        for (int si = 0; si < 3; ++si) {
            const int rows = shapes[si];
            const int B = rows <= 2 ? 300 : rows <= 48 ? 200 : 120;
            for (int i = 0; i < 3; ++i)
                for (int rp = 0; rp < 3; ++rp) launch(rp, rows);
            sync();
            std::vector<std::vector<double>> v(3), r(3);
            for (int s = 0; s < samples; ++s) {
                const bool rev = (s & 1) != 0;
                for (int i = 0; i < 3; ++i) {
                    const int rp = rev ? 2 - i : i;
                    v[rp].push_back(sample_ms(rp, rows, B));
                }
                for (int rp = 0; rp < 3; ++rp) r[rp].push_back(v[rp].back() / v[0].back() - 1.0);
            }
            double med[3], mn[3], mx[3], rm[3], rlo[3], rhi[3];
            for (int rp = 0; rp < 3; ++rp) {
                std::sort(v[rp].begin(), v[rp].end());
                med[rp] = v[rp][v[rp].size() / 2];
                mn[rp] = v[rp].front();
                mx[rp] = v[rp].back();
                std::sort(r[rp].begin(), r[rp].end());
                rm[rp] = r[rp][r[rp].size() / 2];
                rlo[rp] = r[rp].front();
                rhi[rp] = r[rp].back();
                const double bytes = double(NE) * double(N) * double(rb[rp]);
                std::printf("e030p,kernel,%d,%d,%d,%d,%.6f,%.6f,%.6f,%.2f,%.2f,%.2f,%.0f,%.1f\n", rp, rows, samples, B, med[rp], mn[rp], mx[rp],
                            100 * rm[rp], 100 * rlo[rp], 100 * rhi[rp], bytes, bytes / (med[rp] * 1e6));
                if (csv)
                    std::fprintf(csv, "kernel,%d,%d,%d,%d,%.6f,%.6f,%.6f,%.2f,%.2f,%.2f,%.0f,%.1f\n", rp, rows, samples, B, med[rp], mn[rp], mx[rp],
                                 100 * rm[rp], 100 * rlo[rp], 100 * rhi[rp], bytes, bytes / (med[rp] * 1e6));
            }
            std::printf("e030p: rows=%d ms gguf=%.4f 112=%.4f (%+.1f%%) 128=%.4f (%+.1f%%) | GB/s %.1f / %.1f / %.1f\n", rows, med[0], med[1], 100 * rm[1],
                        med[2], 100 * rm[2], double(NE) * N * rb[0] / (med[0] * 1e6), double(NE) * N * rb[1] / (med[1] * 1e6), double(NE) * N * rb[2] / (med[2] * 1e6));
        }
        if (csv) std::fclose(csv);
        for (int l = 0; l < 3; ++l) {
            cudaFree(d[l]);
            cudaFree(d_y[l]);
        }
        cudaFree(d_x);
        return 0;
    } catch (const std::exception& e) {
        std::fprintf(stderr, "e030_prompt: %s\n", e.what());
        return 1;
    }
}

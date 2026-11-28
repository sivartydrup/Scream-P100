// e030_micro.cu: E030's kernel gate for the IQ3_S decode expert rows. Runs the decode row kernel (src/p100_moe_rows.cuh)
// on real IQ3_S expert rows from the model's GGUF, with the per-card geometry of the 2 x P100 split (n_out 640, K 2560) and
// the engine's decode job shape (one job per distinct expert, n = 1: 10 T jobs for a T-row window), in the GGUF layout and
// in the two repacked layouts, each with and without 256 bytes of padding a expert, plus a weight-read-only kernel of the
// same access pattern. Prints CSV lines and checks that the repack is a byte permutation (round trip) and that every arm's
// kernel outputs are bitwise equal, for both the narrow (engine) and a wide 10 x T job shape.
//
//   bin/e030_micro MODEL.gguf [layer] [out.csv]
#include "kernels.hpp"
#include "p100_over.hpp"

#include <cuda_fp16.h>
#include <cuda_runtime.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <stdexcept>
#include <string>
#include <vector>

#define GGML_COMMON_DECL_CUDA
#define GGML_COMMON_IMPL_CUDA
#include "ggml-common.h"
#include "gguf.hpp"

namespace fnx {
// the NOC mode switch is not part of this gate: every window here is phase 0 (p100_moe_rows.cuh's rows_launch reads it for phase 2 only)
const NocMode& noc_mode() {
    static const NocMode m;
    return m;
}
}  // namespace fnx

#include "p100_iq_gemm.cuh"
#include "p100_moe_rows.cuh"

using namespace fnx;

namespace e030 {

// the GGUF IQ3_S block (d, qs[64], qh[8], signs[32], scales[4]) into E030's 112-byte block
// (qs[64], signs[32], qh[8], scales[4], d[2], pad[2])
inline void repack_block(const uint8_t* s, uint8_t* d) {
    std::memset(d, 0, 112);
    std::memcpy(d + 0, s + 2, 64);     // qs
    std::memcpy(d + 64, s + 74, 32);   // signs
    std::memcpy(d + 96, s + 66, 8);    // qh
    std::memcpy(d + 104, s + 106, 4);  // scales
    std::memcpy(d + 108, s + 0, 2);    // d
}
// the inverse, for the round-trip check
inline void unrepack_block(const uint8_t* s, uint8_t* d) {
    std::memset(d, 0, 110);
    std::memcpy(d + 0, s + 108, 2);
    std::memcpy(d + 2, s + 0, 64);
    std::memcpy(d + 66, s + 96, 8);
    std::memcpy(d + 74, s + 64, 32);
    std::memcpy(d + 106, s + 104, 4);
}
// E030's 128-byte layout: a run's 8 qs bytes, 4 sign bytes, then qh | scale << 8 | d << 16 (the three values run_words packs
// into w[5]), 16 bytes a run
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

// one lane a group of a row, the reads of k_moe_rows and nothing else
__global__ void k_floor(const char* __restrict__ wa, size_t sa, size_t row_bytes, int N, int G, int gb, int su, unsigned* __restrict__ sink) {
    __shared__ unsigned sacc[256];
    const int e = int(blockIdx.y), row = int(blockIdx.x) * (blockDim.x / G) + int(threadIdx.x) / G, part = int(threadIdx.x) % G;
    unsigned acc = 0u;
    if (row < N) {
        const char* rowp = wa + size_t(e) * sa + size_t(row) * row_bytes;
        const int ngr = int(row_bytes / size_t(gb));
        const int g0 = part * ngr / G, g1 = (part + 1) * ngr / G;
        for (int g = g0; g < g1; ++g) {
            const uint4* a = reinterpret_cast<const uint4*>((reinterpret_cast<uintptr_t>(rowp + size_t(g) * gb)) & ~uintptr_t(15));
#pragma unroll
            for (int q = 0; q < 8; ++q) {
                if (q >= su) break;
                const uint4 v = __ldg(a + q);
                acc ^= v.x ^ v.y ^ v.z ^ v.w;
            }
        }
    }
    sacc[threadIdx.x] = acc;
    __syncthreads();
    for (int o = blockDim.x / 2; o > 0; o >>= 1) {
        if (int(threadIdx.x) < o) sacc[threadIdx.x] ^= sacc[threadIdx.x + o];
        __syncthreads();
    }
    if (threadIdx.x == 0) atomicXor(sink, sacc[0]);
}

struct MicroArgs {
    std::string gguf;
    int layer = 17;
    std::string csv;
};

}  // namespace e030

int main(int argc, char** argv) {
    e030::MicroArgs args;
    if (argc >= 2) args.gguf = argv[1];
    if (argc >= 3) args.layer = std::atoi(argv[2]);
    if (argc >= 4) args.csv = argv[3];
    if (args.gguf.empty()) {
        std::fprintf(stderr, "usage: e030_micro MODEL.gguf [layer] [out.csv]\n");
        return 2;
    }
    try {
        Gguf gg(args.gguf);
        const std::string gn = "blk." + std::to_string(args.layer) + ".ffn_gate_exps.weight";
        const std::string un = "blk." + std::to_string(args.layer) + ".ffn_up_exps.weight";
        const Tensor* tg = gg.find(gn);
        const Tensor* tu = gg.find(un);
        if (!tg || !tu) throw std::runtime_error("e030_micro: no " + gn + " / " + un);
        if (tg->type != T_IQ3_S || tu->type != T_IQ3_S) throw std::runtime_error("e030_micro: the layer's gate|up experts are not IQ3_S");
        const int K = int(tg->ne[0]), NR = int(tg->ne[1]), E = int(tg->ne[2]);
        const size_t rb0 = tg->row_bytes();   // 10 x 110
        if (rb0 % 110) throw std::runtime_error("e030_micro: row bytes are not IQ3_S blocks");
        const int nb = int(rb0 / 110);
        const int ff0 = ff_lo(NCARD, 0), ff1 = ff_hi(NCARD, 0);   // the card's FF slice in 32-value blocks
        const int R = ff1 - ff0, N = 2 * R;                       // gate rows then up rows, one card
        const int NE = MAXT * TOPK;                               // one expert a job: a 16-row window's 160
        if (E < NE) throw std::runtime_error("e030_micro: too few experts");

        struct Arm {
            int lay;
            int gb;
            int su;
            size_t rb, pad, stride;
            const char* name;
        };
        std::vector<Arm> arm = {
            {0, 110, 8, size_t(nb) * 110, 0, 0, "gguf"},
            {0, 110, 8, size_t(nb) * 110, 256, 0, "gguf-pad256"},
            {1, 112, 7, size_t(nb) * 112, 0, 0, "repack112"},
            {1, 112, 7, size_t(nb) * 112, 256, 0, "repack112-pad256"},
            {2, 128, 8, size_t(nb) * 128, 0, 0, "full128"},
            {2, 128, 8, size_t(nb) * 128, 256, 0, "full128-pad256"},
        };
        for (Arm& a : arm) a.stride = size_t(N) * a.rb + a.pad;
        const int na = int(arm.size());
        std::printf("e030: model=%s layer=%d K=%d rows_a_card=%d experts=%d blocks_a_row=%d\n", args.gguf.c_str(), args.layer, K, N, NE, nb);
        for (int a = 0; a < na; ++a)
            std::printf("e030: arm %d %s layout=%d row_bytes=%zu stride=%zu mod4096=%zu\n", a, arm[a].name, arm[a].lay, arm[a].rb, arm[a].stride,
                        arm[a].stride % 4096);

        std::vector<std::vector<uint8_t>> host(na);
        for (int a = 0; a < na; ++a) host[a].assign(size_t(NE) * arm[a].stride, 0);
        for (int e = 0; e < NE; ++e) {
            for (int r = 0; r < N; ++r) {
                const Tensor& t = r < R ? *tg : *tu;
                const int rr = r < R ? ff0 + r : ff0 + (r - R);
                const uint8_t* src = t.data + (size_t(e) * NR + rr) * rb0;
                for (int a = 0; a < na; ++a) {
                    uint8_t* dst = &host[a][size_t(e) * arm[a].stride + size_t(r) * arm[a].rb];
                    if (arm[a].lay == 0) {
                        std::memcpy(dst, src, rb0);
                    } else {
                        for (int b = 0; b < nb; ++b) {
                            if (arm[a].lay == 1) e030::repack_block(src + size_t(b) * 110, dst + size_t(b) * 112);
                            else e030::repack_block2(src + size_t(b) * 110, dst + size_t(b) * 128);
                        }
                    }
                }
            }
        }
        // the 112-byte layout is a permutation: every block round-trips to the GGUF's bytes
        size_t bad = 0, blocks = 0;
        for (int e = 0; e < NE; ++e)
            for (int r = 0; r < N; ++r)
                for (int b = 0; b < nb; ++b) {
                    uint8_t back[110];
                    e030::unrepack_block(&host[2][size_t(e) * arm[2].stride + size_t(r) * arm[2].rb + size_t(b) * 112], back);
                    bad += std::memcmp(back, &host[0][size_t(e) * arm[0].stride + size_t(r) * arm[0].rb + size_t(b) * 110], 110) != 0;
                    ++blocks;
                }
        std::printf("e030: repack round trip: %zu of %zu blocks differ from the GGUF bytes\n", bad, blocks);
        if (bad) return 1;

        std::vector<char*> d(na, nullptr);
        for (int a = 0; a < na; ++a) {
            cudaMalloc(&d[a], host[a].size());
            cudaMemcpy(d[a], host[a].data(), host[a].size(), cudaMemcpyHostToDevice);
        }
        const int TMAX = MAXT;
        std::vector<__half> xh((size_t)TMAX * K);
        for (size_t i = 0; i < xh.size(); ++i) xh[i] = __float2half(float(int(i % 17) - 8) / 32.0f);
        uint16_t* d_x = nullptr;
        cudaMalloc(&d_x, xh.size() * 2);
        cudaMemcpy(d_x, xh.data(), xh.size() * 2, cudaMemcpyHostToDevice);
        std::vector<float*> d_y(na, nullptr);
        for (int a = 0; a < na; ++a) {
            cudaMalloc(&d_y[a], size_t(NE) * uint64_t(TMAX) * N * 4);
            cudaMemset(d_y[a], 0, size_t(NE) * uint64_t(TMAX) * N * 4);
        }
        unsigned* d_sink = nullptr;
        cudaMalloc(&d_sink, 4);
        cudaMemset(d_sink, 0, 4);
        Job* d_jobs = nullptr;
        cudaMalloc(&d_jobs, sizeof(Job) * NE);
        int* d_njobs = nullptr;
        cudaMalloc(&d_njobs, 4);
        std::vector<Job> hj(NE);
        DW A{};
        A.type = T_IQ3_S;
        A.n_in = K;
        A.n_out = N;
        // the engine's shape: one job a distinct expert, n rows a job (10 T picks, mostly distinct, so n = 1 for each)
        auto upload_narrow = [&](int T) {
            for (int j = 0; j < NE; ++j) {
                hj[j].w = j;   // an expert of its own (the buffer has NE)
                hj[j].n = j < T * TOPK ? 1 : 0;
                hj[j].y[0] = j / TOPK;               // the pick's token
                hj[j].out[0] = j;                    // a Y row of its own
            }
            cudaMemcpy(d_jobs, hj.data(), sizeof(Job) * NE, cudaMemcpyHostToDevice);
            const int nj = T * TOPK;
            cudaMemcpy(d_njobs, &nj, 4, cudaMemcpyHostToDevice);
            return nj;
        };
        // a wide shape (10 jobs of T rows): the multi-token path of the same kernel, for the parity check and the record
        auto upload_wide = [&](int T) {
            for (int e = 0; e < NE; ++e) hj[e].w = e, hj[e].n = e < 10 ? T : 0;
            for (int e = 0; e < 10; ++e)
                for (int k = 0; k < T; ++k) hj[e].y[k] = k, hj[e].out[k] = e * TMAX + k;
            cudaMemcpy(d_jobs, hj.data(), sizeof(Job) * NE, cudaMemcpyHostToDevice);
            const int nj = 10;
            cudaMemcpy(d_njobs, &nj, 4, cudaMemcpyHostToDevice);
            return nj;
        };
        auto launch = [&](int a, int T) {
            A.p = (void*)d[a];
            A.row_bytes = arm[a].rb;
            p100_moe_rows_phase_l(A, arm[a].stride, d_jobs, d_njobs, NE, T, d_x, d_y[a], 0, arm[a].lay, nullptr);
        };
        auto floor = [&](int a) {
            const int G = 2, BT = 256;
            const dim3 grid((N + BT / G - 1) / (BT / G), NE);
            e030::k_floor<<<grid, BT>>>(d[a], arm[a].stride, arm[a].rb, N, G, arm[a].gb, arm[a].su, d_sink);
        };
        auto sync = [&]() {
            const cudaError_t e = cudaDeviceSynchronize();
            if (e != cudaSuccess) throw std::runtime_error(std::string("cuda: ") + cudaGetErrorString(e));
        };

        // parity: every arm on the same weights, activations and jobs must give bitwise-equal outputs, for both shapes
        for (int shape = 0; shape < 2; ++shape) {
            if (shape) upload_wide(TMAX);
            else upload_narrow(TMAX);
            for (int a = 0; a < na; ++a) launch(a, TMAX);
            sync();
            std::vector<std::vector<float>> y(na);
            for (int a = 0; a < na; ++a) {
                y[a].resize(size_t(NE) * uint64_t(TMAX) * N);
                cudaMemcpy(y[a].data(), d_y[a], y[a].size() * 4, cudaMemcpyDeviceToHost);
            }
            for (int a = 1; a < na; ++a) {
                size_t diff = 0;
                for (size_t i = 0; i < y[0].size(); ++i) diff += std::memcmp(&y[0][i], &y[a][i], 4) != 0;
                std::printf("e030: parity %s arm %d (%s) vs 0: %zu of %zu floats differ\n", shape ? "wide" : "narrow", a, arm[a].name, diff, y[0].size());
                if (diff) return 1;
            }
        }

        // the card idles at 405 MHz and boosts to 1328: put it there before any timing (the measured windows are 0.05-1 ms)
        {
            upload_narrow(TMAX);
            for (int i = 0; i < 2000; ++i)
                for (int a = 0; a < na; ++a) launch(a, TMAX);
            sync();
        }

        // timing: within a sample every arm runs once, in forward or reverse order; a sample is B launches of one window.
        // A paired ratio is this sample's arm vs the GGUF arm (0).
        auto sample_ms = [&](int a, int T, int B, bool fl) {
            cudaEvent_t e0, e1;
            cudaEventCreate(&e0);
            cudaEventCreate(&e1);
            cudaEventRecord(e0);
            for (int i = 0; i < B; ++i) (fl ? floor(a) : launch(a, T));
            cudaEventRecord(e1);
            sync();
            float ms = 0.f;
            cudaEventElapsedTime(&ms, e0, e1);
            cudaEventDestroy(e0);
            cudaEventDestroy(e1);
            return double(ms) / B;
        };
        const int base = 0;
        auto bench = [&](int T, int nj, int samples, int B, int Bf, std::vector<double>& med, std::vector<double>& mn, std::vector<double>& mx,
                         std::vector<double>& rmed, std::vector<double>& rlo, std::vector<double>& rhi, bool fl) {
            (void)nj;
            for (int i = 0; i < 3; ++i)
                for (int a = 0; a < na; ++a) (fl ? floor(a) : launch(a, T));
            sync();
            std::vector<std::vector<double>> v(na), r(na);
            for (int s = 0; s < samples; ++s) {
                const bool rev = (s & 1) != 0;
                for (int i = 0; i < na; ++i) {
                    const int a = rev ? na - 1 - i : i;
                    v[a].push_back(sample_ms(a, T, fl ? Bf : B, fl));
                }
                for (int a = 0; a < na; ++a) r[a].push_back(v[a].back() / v[base].back() - 1.0);
            }
            med.resize(na);
            mn.resize(na);
            mx.resize(na);
            rmed.resize(na);
            rlo.resize(na);
            rhi.resize(na);
            for (int a = 0; a < na; ++a) {
                std::sort(v[a].begin(), v[a].end());
                med[a] = v[a][v[a].size() / 2];
                mn[a] = v[a].front();
                mx[a] = v[a].back();
                std::sort(r[a].begin(), r[a].end());
                rmed[a] = r[a][r[a].size() / 2];
                rlo[a] = r[a].front();
                rhi[a] = r[a].back();
            }
        };

        FILE* csv = args.csv.empty() ? nullptr : std::fopen(args.csv.c_str(), "w");
        if (csv) std::fprintf(csv, "msg,arm,layout,row_bytes,stride,T,njobs,samples,batch,median_ms,min_ms,max_ms,paired_vs_gguf_pct,paired_lo,paired_hi,bytes\n");
        const int samples = 11;
        for (int T : {2, 4, 5, 8, 16}) {
            const int nj = upload_narrow(T);   // the shape the timed loop must run
            const int B = T <= 2 ? 600 : T <= 5 ? 250 : T <= 8 ? 160 : 80;   // a kernel sample ~0.2 s at the steady-state clock
            std::vector<double> m, mn, mx, rm, rlo, rhi, fm, fmn, fmx, fr, frlo, frhi;
            bench(T, nj, samples, B, 100, m, mn, mx, rm, rlo, rhi, false);
            bench(T, nj, samples, B, 100, fm, fmn, fmx, fr, frlo, frhi, true);
            for (int a = 0; a < na; ++a) {
                const double bytes = double(nj) * double(N) * double(arm[a].rb);
                std::printf("e030,kernel,%s,%d,%zu,%zu,%d,%d,%d,%d,%.6f,%.6f,%.6f,%.2f,%.2f,%.2f,%.0f\n", arm[a].name, arm[a].lay, arm[a].rb, arm[a].stride, T, nj,
                            samples, B, m[a], mn[a], mx[a], 100 * rm[a], 100 * rlo[a], 100 * rhi[a], bytes);
                if (csv)
                    std::fprintf(csv, "kernel,%s,%d,%zu,%zu,%d,%d,%d,%d,%.6f,%.6f,%.6f,%.2f,%.2f,%.2f,%.0f\n", arm[a].name, arm[a].lay, arm[a].rb, arm[a].stride,
                                 T, nj, samples, B, m[a], mn[a], mx[a], 100 * rm[a], 100 * rlo[a], 100 * rhi[a], bytes);
            }
            for (int a = 0; a < na; ++a) {
                const double bytes = double(nj) * double(N) * double(arm[a].rb);
                std::printf("e030,floor,%s,%d,%zu,%zu,%d,%d,%d,%d,%.6f,%.6f,%.6f,%.2f,%.2f,%.2f,%.0f\n", arm[a].name, arm[a].lay, arm[a].rb, arm[a].stride, T, nj,
                            samples, 100, fm[a], fmn[a], fmx[a], 100 * fr[a], 100 * frlo[a], 100 * frhi[a], bytes);
                if (csv)
                    std::fprintf(csv, "floor,%s,%d,%zu,%zu,%d,%d,%d,%d,%.6f,%.6f,%.6f,%.2f,%.2f,%.2f,%.0f\n", arm[a].name, arm[a].lay, arm[a].rb, arm[a].stride, T,
                                 nj, samples, 100, fm[a], fmn[a], fmx[a], 100 * fr[a], 100 * frlo[a], 100 * frhi[a], bytes);
            }
            std::printf("e030: T=%d jobs=%d ms", T, nj);
            for (int a = 0; a < na; ++a) std::printf(" %s=%.4f(%+.1f%%)", arm[a].name, m[a], 100 * rm[a]);
            std::printf("\n");
        }
        if (csv) std::fclose(csv);
        for (int a = 0; a < na; ++a) {
            cudaFree(d[a]);
            cudaFree(d_y[a]);
        }
        cudaFree(d_x);
        cudaFree(d_sink);
        cudaFree(d_jobs);
        cudaFree(d_njobs);
        return 0;
    } catch (const std::exception& e) {
        std::fprintf(stderr, "e030_micro: %s\n", e.what());
        return 1;
    }
}

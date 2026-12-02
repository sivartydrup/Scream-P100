// e030_r04_micro.cu: E030-r04 kernel gate. Times the same real IQ3_S gate|up and IQ4_NL
// down expert rows with the stock row schedule (FNX_ROWS_SCHED=0) and the hand-scheduled
// IQ3_S path (FNX_ROWS_SCHED=1). Both builds share this source; outputs are dumped so the
// two binaries can be compared bitwise.
//
//   e030_r04_micro MODEL.gguf [layer] OUT_PREFIX
//
// Writes OUT_PREFIX.csv and OUT_PREFIX.gu.bin / OUT_PREFIX.down.bin (T=16 outputs, all
// 160 sampled experts). The engine's narrow decode shape: one job a distinct expert, n=1,
// jobs = 10 T. Gate|up: per-card N=640, K=2560. Down: per-card N=2560, K=320.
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
const NocMode& noc_mode() {
    static const NocMode m;
    return m;
}
}  // namespace fnx

#include "p100_iq_gemm.cuh"
#include "p100_moe_rows.cuh"

using namespace fnx;

namespace e030r04 {

struct Shape {
    std::string name;
    const Tensor* t0;   // gate for gu; down for down
    const Tensor* t1;   // up for gu; null for down
    uint32_t type;
    int K, N, E, R;     // K per-card columns, N rows, experts, gate rows a card (gu)
    int ff0;            // down: the card's first 32-value block
    size_t rb;          // per-card row bytes
};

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

int nb(int v) { return v / 32; }

std::vector<uint8_t> pack(const Gguf& gg, const Shape& s, int E) {
    const size_t rb0 = s.t0->row_bytes();
    std::vector<uint8_t> h((size_t)E * s.N * s.rb, 0);
    for (int e = 0; e < E; ++e) {
        for (int r = 0; r < s.N; ++r) {
            const Tensor& t = (s.t1 && r >= s.R) ? *s.t1 : *s.t0;
            const int rr = s.t1 ? (r >= s.R ? s.ff0 + (r - s.R) : s.ff0 + r) : r;
            const size_t off = (size_t)e * t.ne[1] + rr;   // experts are the outer dimension in the GGUF
            const uint8_t* src = t.data + off * rb0 + (s.ff0 ? size_t(s.ff0 / 32) * (rb0 / nb((int)t.ne[0])) : 0);
            std::memcpy(&h[((size_t)e * s.N + r) * s.rb], src, s.rb);
        }
    }
    return h;
}

struct Obs {
    std::string shape;
    int T;
    double ms;
    double floor_ms;
    double bytes;
};

}  // namespace e030r04

int main(int argc, char** argv) {
    if (argc < 4) {
        std::fprintf(stderr, "usage: e030_r04_micro MODEL.gguf [layer] OUT_PREFIX\n");
        return 2;
    }
    const std::string model = argv[1];
    const int layer = std::atoi(argv[2]);
    const std::string prefix = argv[3];
    try {
        Gguf gg(model);
        const std::string g = "blk." + std::to_string(layer) + ".ffn_gate_exps.weight";
        const std::string u = "blk." + std::to_string(layer) + ".ffn_up_exps.weight";
        const std::string d = "blk." + std::to_string(layer) + ".ffn_down_exps.weight";
        const Tensor* tg = gg.find(g);
        const Tensor* tu = gg.find(u);
        const Tensor* td = gg.find(d);
        if (!tg || !tu || !td) throw std::runtime_error("missing layer tensors");
        const int K = int(tg->ne[0]), NR = int(tg->ne[1]), E = int(tg->ne[2]);
        if (tg->type != T_IQ3_S || tu->type != T_IQ3_S) throw std::runtime_error("gate/up not IQ3_S");
        const int ff0 = ff_lo(NCARD, 0), ff1 = ff_hi(NCARD, 0);
        const int R = ff1 - ff0;
        const size_t rb_gu = tg->row_bytes();
        const size_t rb_dn = size_t(ff1 - ff0) / 32 * (td->row_bytes() / (size_t(td->ne[0]) / 32));

        e030r04::Shape gu{"gu", tg, tu, T_IQ3_S, K, 2 * R, E, R, 0, rb_gu};
        e030r04::Shape dn{"down", td, nullptr, td->type, ff1 - ff0, int(td->ne[1]), E, 0, ff0, rb_dn};
        std::printf("e030r04: gu type=%u K=%d N=%d E=%d rb=%zu; down type=%u K=%d N=%d rb=%zu\n",
                    gu.type, gu.K, gu.N, E, gu.rb, dn.type, dn.K, dn.N, dn.rb);

        FILE* csv = std::fopen((prefix + ".csv").c_str(), "w");
        if (!csv) throw std::runtime_error("cannot open csv");
        std::fprintf(csv, "shape,type,T,jobs,median_ms,min_ms,max_ms,floor_ms,bytes\n");
        const int samples = 11;
        for (const e030r04::Shape* s : {&gu, &dn}) {
            const int NE = MAXT * TOPK;
            if (E < NE) throw std::runtime_error("too few experts");
            auto host = e030r04::pack(gg, *s, NE);
            char* dw = nullptr;
            cudaMalloc(&dw, host.size() + 4096);
            cudaMemcpy(dw, host.data(), host.size(), cudaMemcpyHostToDevice);
            const size_t sa = (size_t)s->N * s->rb;
            std::vector<__half> xh((size_t)MAXT * s->K);
            for (size_t i = 0; i < xh.size(); ++i) xh[i] = __float2half(float(int(i % 17) - 8) / 32.0f);
            uint16_t* dx = nullptr;
            cudaMalloc(&dx, xh.size() * 2);
            cudaMemcpy(dx, xh.data(), xh.size() * 2, cudaMemcpyHostToDevice);
            float* dy = nullptr;
            cudaMalloc(&dy, (size_t)NE * MAXT * s->N * 4);
            cudaMemset(dy, 0, (size_t)NE * MAXT * s->N * 4);
            Job* djobs = nullptr;
            cudaMalloc(&djobs, sizeof(Job) * NE);
            int* dnj = nullptr;
            cudaMalloc(&dnj, 4);
            std::vector<Job> hj(NE);
            DW A{};
            A.type = s->type;
            A.n_in = s->K;
            A.n_out = s->N;
            A.p = dw;
            A.row_bytes = s->rb;
            auto upload = [&](int T) {
                for (int j = 0; j < NE; ++j) {
                    hj[j].w = j;
                    hj[j].n = j < T * TOPK ? 1 : 0;
                    hj[j].y[0] = j / TOPK;
                    hj[j].out[0] = j;
                }
                cudaMemcpy(djobs, hj.data(), sizeof(Job) * NE, cudaMemcpyHostToDevice);
                const int nj = T * TOPK;
                cudaMemcpy(dnj, &nj, 4, cudaMemcpyHostToDevice);
                return nj;
            };
            auto launch = [&](int T) { p100_moe_rows_phase(A, sa, djobs, dnj, NE, T, dx, dy, 0, nullptr); };
            unsigned* dsink = nullptr;
            cudaMalloc(&dsink, 4);
            cudaMemset(dsink, 0, 4);
            auto floor = [&]() {
                const int G = s->type == T_IQ3_S ? 2 : 1, BT = 256;
                const dim3 grid((s->N + BT / G - 1) / (BT / G), NE);
                e030r04::k_floor<<<grid, BT>>>(dw, sa, s->rb, s->N, G, s->type == T_IQ3_S ? 110 : 18,
                                              s->type == T_IQ3_S ? 8 : 6, dsink);
            };
            auto sync = [&]() {
                const cudaError_t e = cudaDeviceSynchronize();
                if (e != cudaSuccess) throw std::runtime_error(std::string("cuda: ") + cudaGetErrorString(e));
            };
            for (int i = 0; i < 2000; ++i) launch(MAXT);
            sync();
            for (int T : {2, 4, 8, 16}) {
                const int nj = upload(T);
                const int B = T <= 2 ? 600 : T <= 4 ? 250 : T <= 8 ? 160 : 80;
                std::vector<double> v, fv;
                for (int pass = 0; pass < 2; ++pass) {
                    for (int i = 0; i < 3; ++i) launch(T);
                    sync();
                    auto sample = [&](bool fl) {
                        cudaEvent_t e0, e1;
                        cudaEventCreate(&e0);
                        cudaEventCreate(&e1);
                        cudaEventRecord(e0);
                        for (int i = 0; i < B; ++i) fl ? floor() : launch(T);
                        cudaEventRecord(e1);
                        sync();
                        float ms = 0.f;
                        cudaEventElapsedTime(&ms, e0, e1);
                        cudaEventDestroy(e0);
                        cudaEventDestroy(e1);
                        return double(ms) / B;
                    };
                    for (int i = 0; i < samples; ++i) {
                        if (pass == 0) v.push_back(sample(false));
                        else fv.push_back(sample(true));
                    }
                }
                std::sort(v.begin(), v.end());
                std::sort(fv.begin(), fv.end());
                const double med = v[v.size() / 2], flo = fv[fv.size() / 2];
                const double bytes = double(nj) * double(s->N) * double(s->rb);
                std::printf("e030r04: %s type=%u T=%d jobs=%d median=%.6f ms floor=%.6f ms bytes=%.0f\n",
                            s->name.c_str(), s->type, T, nj, med, flo, bytes);
                std::fprintf(csv, "%s,%u,%d,%d,%.6f,%.6f,%.6f,%.6f,%.0f\n", s->name.c_str(), s->type, T, nj,
                             med, v.front(), v.back(), flo, bytes);
                if (T == 16) {
                    const size_t n = (size_t)nj * MAXT * s->N;
                    std::vector<float> y(n);
                    cudaMemcpy(y.data(), dy, n * 4, cudaMemcpyDeviceToHost);
                    std::FILE* f = std::fopen((prefix + "." + s->name + ".bin").c_str(), "wb");
                    if (!f || std::fwrite(y.data(), 4, n, f) != n) throw std::runtime_error("dump failed");
                    std::fclose(f);
                    unsigned long long h = 1469598103934665603ull;
                    for (float x : y) {
                        unsigned u;
                        std::memcpy(&u, &x, 4);
                        h = (h ^ u) * 1099511628211ull;
                    }
                    std::printf("e030r04: %s T=16 dump %zu floats fnv=%016llx\n", s->name.c_str(), n, h);
                }
            }
            cudaFree(dw);
            cudaFree(dx);
            cudaFree(dy);
            cudaFree(djobs);
            cudaFree(dnj);
            cudaFree(dsink);
        }
        std::fclose(csv);
        return 0;
    } catch (const std::exception& e) {
        std::fprintf(stderr, "e030_r04_micro: %s\n", e.what());
        return 1;
    }
}

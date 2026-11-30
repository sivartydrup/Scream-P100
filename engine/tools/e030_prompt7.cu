// e030_prompt7.cu: E030-r03's prompt-path gate. Runs the production prompt expert kernel (FNX_PF_JOBV=7,
// p100_moe_mode / k_job_v7) on one layer's real routing jobs captured with FNX_PF_JOBDUMP, in the GGUF IQ3_S
// layout and in E030's 112-byte and 128-byte repacked layouts. Prints CSV, checks bitwise-equal outputs, times
// paired interleaved samples.
//
//   bin/e030_prompt7 MODEL.gguf LAYER JOBFILE [out.csv]
#include "kernels.hpp"
#include "model.hpp"
#include "p100_over.hpp"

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
#include "gguf.hpp"
#include "card_split.hpp"

using namespace fnx;

namespace e030r03 {

inline void repack_block(const uint8_t* s, uint8_t* d) {
    std::memset(d, 0, 112);
    std::memcpy(d + 0, s + 2, 64);     // qs
    std::memcpy(d + 64, s + 74, 32);   // signs
    std::memcpy(d + 96, s + 66, 8);    // qh
    std::memcpy(d + 104, s + 106, 4);  // scales
    std::memcpy(d + 108, s + 0, 2);    // d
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

struct Dump {
    int layer = 0, rows = 0, nj = 0;
    std::vector<BigJob> jobs;
};

Dump load_dump(const std::string& path) {
    FILE* f = std::fopen(path.c_str(), "rb");
    if (!f) throw std::runtime_error("e030_prompt7: cannot open " + path);
    char magic[8] = {};
    int hdr[3] = {};
    if (std::fread(magic, 1, sizeof(magic), f) != sizeof(magic) || std::memcmp(magic, "E030JOB1", 8) != 0 ||
        std::fread(hdr, sizeof(int), 3, f) != 3)
        throw std::runtime_error("e030_prompt7: bad job dump header");
    Dump d;
    d.layer = hdr[0];
    d.rows = hdr[1];
    d.nj = hdr[2];
    if (d.nj <= 0 || d.nj > 100000) throw std::runtime_error("e030_prompt7: bad job count");
    d.jobs.resize((size_t) d.nj);
    if (std::fread(d.jobs.data(), sizeof(BigJob), (size_t) d.nj, f) != (size_t) d.nj)
        throw std::runtime_error("e030_prompt7: short job dump");
    std::fclose(f);
    return d;
}

}  // namespace e030r03

int main(int argc, char** argv) {
    if (argc < 4) {
        std::fprintf(stderr, "usage: e030_prompt7 MODEL.gguf LAYER JOBFILE [out.csv]\n");
        return 2;
    }
    const std::string model = argv[1];
    const int layer = std::atoi(argv[2]);
    const std::string dump_path = argv[3];
    const std::string csv_path = argc >= 5 ? argv[4] : "";
    try {
        cudaSetDevice(0);
        const e030r03::Dump dump = e030r03::load_dump(dump_path);
        int picks = 0, max_out = -1, max_y = -1;
        for (const BigJob& j : dump.jobs) {
            picks += j.n;
            for (int k = 0; k < j.n; ++k) {
                max_out = std::max(max_out, j.out[k]);
                max_y = std::max(max_y, j.y[k]);
            }
        }
        std::printf("e030p7: dump layer=%d rows=%d jobs=%d picks=%d max_out=%d max_y=%d\n", dump.layer, dump.rows, dump.nj, picks, max_out,
                    max_y);
        if (dump.layer != layer) throw std::runtime_error("e030_prompt7: dump layer does not match the argument");

        Gguf gg(model);
        const std::string gn = "blk." + std::to_string(layer) + ".ffn_gate_exps.weight";
        const std::string un = "blk." + std::to_string(layer) + ".ffn_up_exps.weight";
        const Tensor* tg = gg.find(gn);
        const Tensor* tu = gg.find(un);
        if (!tg || !tu) throw std::runtime_error("e030_prompt7: no " + gn + " / " + un);
        if (tg->type != T_IQ3_S || tu->type != T_IQ3_S) throw std::runtime_error("e030_prompt7: the layer is not IQ3_S");
        const int K = int(tg->ne[0]), NR = int(tg->ne[1]), E = int(tg->ne[2]);
        const size_t rb0 = tg->row_bytes();
        if (rb0 % 110) throw std::runtime_error("e030_prompt7: row bytes are not IQ3_S blocks");
        const int nb = int(rb0 / 110);
        const int ff0 = ff_lo(NCARD, 0), ff1 = ff_hi(NCARD, 0);
        const int R = ff1 - ff0, N = 2 * R;
        if (E <= 0 || NR < ff1) throw std::runtime_error("e030_prompt7: bad tensor shape");
        const size_t rb[3] = {rb0, size_t(nb) * 112, size_t(nb) * 128};
        const size_t eb[3] = {(size_t) E * (size_t) N * rb[0], (size_t) E * (size_t) N * rb[1], (size_t) E * (size_t) N * rb[2]};

        // host copies: [expert][gate rows then up rows][K] in each layout
        std::vector<std::vector<uint8_t>> host(3);
        for (int l = 0; l < 3; ++l) host[l].assign(eb[l], 0);
        for (int e = 0; e < E; ++e) {
            for (int r = 0; r < N; ++r) {
                const Tensor& t = r < R ? *tg : *tu;
                const int rr = r < R ? ff0 + r : ff0 + (r - R);
                const uint8_t* src = t.data + (size_t(e) * NR + rr) * rb0;
                std::memcpy(&host[0][(size_t) e * N * rb[0] + (size_t) r * rb[0]], src, rb0);
                for (int b = 0; b < nb; ++b) {
                    e030r03::repack_block(src + (size_t) b * 110,
                                          &host[1][(size_t) e * N * rb[1] + (size_t) r * rb[1] + (size_t) b * 112]);
                    e030r03::repack_block2(src + (size_t) b * 110,
                                           &host[2][(size_t) e * N * rb[2] + (size_t) r * rb[2] + (size_t) b * 128]);
                }
            }
        }
        std::vector<void*> d_w(3, nullptr);
        for (int l = 0; l < 3; ++l) {
            if (cudaMalloc(&d_w[l], host[l].size()) != cudaSuccess) throw std::runtime_error("e030_prompt7: cudaMalloc W");
            if (cudaMemcpy(d_w[l], host[l].data(), host[l].size(), cudaMemcpyHostToDevice) != cudaSuccess)
                throw std::runtime_error("e030_prompt7: W copy");
            host[l].clear();
            host[l].shrink_to_fit();
        }

        const int P = dump.rows * TOPK;
        if (max_out >= P || max_y < 0) throw std::runtime_error("e030_prompt7: job indices out of range");
        const int XR = max_y + 1;
        std::vector<__half> xh((size_t) XR * K);
        for (size_t i = 0; i < xh.size(); ++i) xh[i] = __float2half(float(int(i % 17) - 8) / 32.0f);
        __half* d_x = nullptr;
        if (cudaMalloc(&d_x, xh.size() * sizeof(__half)) != cudaSuccess) throw std::runtime_error("e030_prompt7: cudaMalloc X");
        if (cudaMemcpy(d_x, xh.data(), xh.size() * sizeof(__half), cudaMemcpyHostToDevice) != cudaSuccess)
            throw std::runtime_error("e030_prompt7: X copy");
        std::vector<float*> d_y(3, nullptr);
        for (int l = 0; l < 3; ++l) {
            if (cudaMalloc(&d_y[l], (size_t) P * N * sizeof(float)) != cudaSuccess) throw std::runtime_error("e030_prompt7: cudaMalloc Y");
            cudaMemset(d_y[l], 0, (size_t) P * N * sizeof(float));
        }
        BigJob* d_jobs = nullptr;
        int* d_nj = nullptr;
        if (cudaMalloc(&d_jobs, (size_t) dump.nj * sizeof(BigJob)) != cudaSuccess) throw std::runtime_error("e030_prompt7: cudaMalloc jobs");
        if (cudaMalloc(&d_nj, sizeof(int)) != cudaSuccess) throw std::runtime_error("e030_prompt7: cudaMalloc njobs");
        if (cudaMemcpy(d_jobs, dump.jobs.data(), (size_t) dump.nj * sizeof(BigJob), cudaMemcpyHostToDevice) != cudaSuccess)
            throw std::runtime_error("e030_prompt7: jobs copy");
        if (cudaMemcpy(d_nj, &dump.nj, sizeof(int), cudaMemcpyHostToDevice) != cudaSuccess) throw std::runtime_error("e030_prompt7: njobs copy");

        std::vector<DW> w(3);
        std::vector<size_t> sa(3);
        for (int l = 0; l < 3; ++l) {
            w[l].p = d_w[l];
            w[l].type = T_IQ3_S;
            w[l].n_in = K;
            w[l].n_out = N;
            w[l].row_bytes = rb[l];
            sa[l] = (size_t) N * rb[l];
        }
        const int modes[3] = {7, 8, 9};   // GGUF, 112-byte, 128-byte
        const char* names[3] = {"gguf", "112", "128"};
        auto launch = [&](int l) {
            p100_moe_mode(w[l], sa[l], d_jobs, d_nj, dump.nj, reinterpret_cast<const uint16_t*>(d_x), d_y[l], modes[l], nullptr);
            const cudaError_t e = cudaGetLastError();
            if (e != cudaSuccess) throw std::runtime_error(std::string("e030_prompt7: ") + names[l] + ": " + cudaGetErrorString(e));
        };
        auto sync = [&]() {
            const cudaError_t e = cudaDeviceSynchronize();
            if (e != cudaSuccess) throw std::runtime_error(std::string("e030_prompt7: sync: ") + cudaGetErrorString(e));
        };

        // parity: every layout bitwise equal to the GGUF arm
        for (int l = 1; l < 3; ++l) {
            launch(0);
            launch(l);
            sync();
            std::vector<float> y0((size_t) P * N), yl((size_t) P * N);
            if (cudaMemcpy(y0.data(), d_y[0], y0.size() * sizeof(float), cudaMemcpyDeviceToHost) != cudaSuccess ||
                cudaMemcpy(yl.data(), d_y[l], yl.size() * sizeof(float), cudaMemcpyDeviceToHost) != cudaSuccess)
                throw std::runtime_error("e030_prompt7: parity copy");
            size_t diff = 0;
            for (size_t i = 0; i < y0.size(); ++i) diff += std::memcmp(&y0[i], &yl[i], sizeof(float)) != 0;
            std::printf("e030p7: parity %s vs gguf: %zu of %zu floats differ\n", names[l], diff, y0.size());
            if (diff) return 1;
        }

        // boost the clock before timing
        for (int i = 0; i < 120; ++i)
            for (int l = 0; l < 3; ++l) launch(l);
        sync();
        auto sample_ms = [&](int l, int B) {
            cudaEvent_t e0, e1;
            cudaEventCreate(&e0);
            cudaEventCreate(&e1);
            cudaEventRecord(e0);
            for (int i = 0; i < B; ++i) launch(l);
            cudaEventRecord(e1);
            sync();
            float ms = 0.f;
            cudaEventElapsedTime(&ms, e0, e1);
            cudaEventDestroy(e0);
            cudaEventDestroy(e1);
            return double(ms) / B;
        };
        FILE* csv = csv_path.empty() ? nullptr : std::fopen(csv_path.c_str(), "w");
        if (csv) std::fprintf(csv, "arm,arm_name,samples,batch,median_ms,min_ms,max_ms,paired_vs_gguf_pct,paired_lo,paired_hi,expert_bytes,gbps\n");
        const int samples = 11, B = 4;
        for (int i = 0; i < 3; ++i)
            for (int l = 0; l < 3; ++l) launch(l);
        sync();
        std::vector<std::vector<double>> v(3), r(3);
        for (int s = 0; s < samples; ++s) {
            const bool rev = (s & 1) != 0;
            for (int i = 0; i < 3; ++i) {
                const int l = rev ? 2 - i : i;
                v[l].push_back(sample_ms(l, B));
            }
            for (int l = 0; l < 3; ++l) r[l].push_back(v[l].back() / v[0].back() - 1.0);
        }
        for (int l = 0; l < 3; ++l) {
            std::sort(v[l].begin(), v[l].end());
            std::sort(r[l].begin(), r[l].end());
            const double med = v[l][v[l].size() / 2], mn = v[l].front(), mx = v[l].back(), rm = r[l][r[l].size() / 2];
            const double bytes = (double) dump.nj * (double) N * (double) rb[l];
            std::printf("e030p7,kernel,%d,%s,%d,%d,%.6f,%.6f,%.6f,%.2f,%.2f,%.2f,%.0f,%.1f\n", l, names[l], samples, B, med, mn, mx,
                        100 * rm, 100 * r[l].front(), 100 * r[l].back(), bytes, bytes / (med * 1e6));
            if (csv)
                std::fprintf(csv, "%d,%s,%d,%d,%.6f,%.6f,%.6f,%.2f,%.2f,%.2f,%.0f,%.1f\n", l, names[l], samples, B, med, mn, mx,
                             100 * rm, 100 * r[l].front(), 100 * r[l].back(), bytes, bytes / (med * 1e6));
        }
        if (csv) std::fclose(csv);
        for (int l = 0; l < 3; ++l) {
            cudaFree(d_w[l]);
            cudaFree(d_y[l]);
        }
        cudaFree(d_x);
        cudaFree(d_jobs);
        cudaFree(d_nj);
        return 0;
    } catch (const std::exception& e) {
        std::fprintf(stderr, "e030_prompt7: %s\n", e.what());
        return 1;
    }
}

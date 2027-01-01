// mb_qhead.cu (1 Jan 2027): the two-round output head (src/m5n_head.cuh) against the engine's Q8_0 head on one P100.
// The output matrix is VH rows of Q8_0 (the card's half of the vocabulary, or fewer with the ROWS argument); x is a
// synthetic hidden state aligned with one row so that the top logit sits about ZPEAK standard deviations above the
// bulk (M5N's real logits: median zmax 11.0 over 152 positions of the c_code prompt). The bench checks:
//   - the bound: |c - stock logit| <= E for every row (prints the largest ratio and violations);
//   - the result: the winner and its logit are the stock's bits (greedy head, T = 1..4);
//   - the rows left over (survivors) and the times of stock vs fast pass, lower bound, survivor pass.
// Run: CUDA_VISIBLE_DEVICES=2 ./mb_qhead [T list "1,2,3,4"] [ZPEAK 10] [SEEDS 2] [ROWS VH]
//      MB_QH_GRID / MB_QH_BLOCK / MB_QH_STREAM override the fast-pass launch and P-load hint (__ldcs).
// Measured 1 Jan 2027, P100 (idle GPU 2 of p100-inference-server, 200 W cap, short bursts), M = VH:
//   zmax 11.0 (M5N's median over real logits): T1 749 -> ~417 us (1.80x), T4 960 -> ~506 us (1.86x), 12-15 rows left over;
//   zmax  9.0 with row scale (earlier): ~444 / ~510 us, 48-53 rows; zmax 6.97: ~604 / ~688 us (1.24x / 1.42x), 11k-14k rows;
//   zmax 4.9 : 1762 / 3277 us (slower than stock: 98k-206k rows) -> the engine falls back to the stock head above SURV_MAX.
// Per-96-column f16 scales cut the real-weight residual norm (offline, 8192 rows): median 6.13 -> 5.53 sigma, 95th 10.13 -> 8.08
// (row scale: med 6.15, p95 10.13; SCS=32: med 4.81, p95 6.25 but 3x the scale bytes). Pack: 66 ms, 428 MB read + 210 MB written.
// k_fast launch sweep (3 interleaved runs, medians): T1 56x448 389.9 us -> 112/168x448 381.4/380.6 us (-2.3%);
// T4 56x448 467.5 us, 112x448 470.9, 168x448 467.7; block 224 slower (486.7); __ldcs and __ldcg no gain.
// Chosen: T1 grid 168 block 448 minb=1 (64 regs); T2..T4 grid 112 block 448 minb=2 (72 regs, 2 blocks/SM):
// T2 403.7 -> 395.5 us (-2.0%), T3 430.8 -> 429.2, T4 467.5 -> 460.3 us (-1.5%); minb=3 (48 regs) spills and is slower.
// Engine trial 4 (2 x P100, staged production patches, P2P exchange, single 128 B memset, T1 grid 168):
// greedy/sampled replies identical; survivors mean 645/head, 3/1018 card heads abort (0.29%).
// M5N_QHEAD_TIME=1 event profile steady state (ms/head): reset 0.008, fast 0.39 (80%), cand 0.011, xchg 0.015 (P2P),
// fused 0.035, am 0.011, total ~0.47-0.50. Decode strip qhead vs stock: rep160 +2.3-2.5%, math +/-3%, code ~0; 202 MiB copy
// still costs -126 slots/card (7550 vs 7676). Engine trial 5: M5N_VRAM_FREE=512 (deployed env, default 900, min 200) gives
// 7793 slots/card (+117 vs stock, +243 vs qhead default), all replies identical; greedy decode +1.8-4.2% vs stock
// (rep160 +3.8-4.2%, code +2.3-3.3%), sampled +0.9% within noise. Qhead + M5N_VRAM_FREE=512 is net slot-positive.
#include "../src/m5n_wr4.cuh"
#include "../src/m5n_head.cuh"
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <unistd.h>
#include <vector>
using namespace m5n;
using namespace m5n::qh;
#define CK(x) do { cudaError_t e_ = (x); if (e_ != cudaSuccess) { fprintf(stderr, "%s:%d %s\n", __FILE__, __LINE__, cudaGetErrorString(e_)); exit(1); } } while (0)

// ---------------------------------------------------------------- deterministic synthetic data on the card
__device__ __forceinline__ uint64_t mix64(uint64_t z) {
    z += 0x9E3779B97F4A7C15ull;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
    return z ^ (z >> 31);
}
__device__ __forceinline__ float urand(uint64_t& h) {
    h = mix64(h);
    return (float) ((h >> 40) & 0xffffffu) * (1.f / 16777216.f);
}
__device__ __forceinline__ float nrand(uint64_t& h) {   // 4 uniforms: mean 0, variance 1, tails to +-3.46
    const float u = urand(h) + urand(h) + urand(h) + urand(h);
    return (u - 2.f) * 1.7320508f;
}
// Q: [M][N] int8, S: [M][N/32] f16 bits: Gaussian weights (sigma 1) quantized to Q8_0 as llama.cpp does
__global__ void __launch_bounds__(256) k_fill_q8(int8_t* __restrict__ Q, uint16_t* __restrict__ S, int M, uint64_t seed) {
    const int nb = N / 32;
    const size_t idx = (size_t) blockIdx.x * blockDim.x + threadIdx.x;
    if (idx >= (size_t) M * nb) return;
    uint64_t h = mix64(idx ^ seed);
    float w[32], amax = 0.f;
#pragma unroll
    for (int i = 0; i < 32; ++i) {
        w[i] = nrand(h);
        amax = fmaxf(amax, fabsf(w[i]));
    }
    const float d = amax > 0.f ? amax / 127.f : 1.f;
    S[idx] = __half_as_ushort(__float2half_rn(d));
    int8_t* const q = Q + (size_t) (idx / nb) * N + (size_t) (idx % nb) * 32;
#pragma unroll
    for (int i = 0; i < 32; ++i) {
        int v = __float2int_rn(w[i] / d);
        v = v < -127 ? -127 : v > 127 ? 127 : v;
        q[i] = (int8_t) v;
    }
}
// x[t] = alpha * row(winner_t) + z, z Gaussian; alpha = zpeak / sqrt(N - zpeak^2) makes the winner's logit about zpeak
// standard deviations above the other rows' (alpha = 0: a random direction)
__global__ void k_fill_x(const int8_t* __restrict__ Q, const uint16_t* __restrict__ S, float* __restrict__ X, int ldx,
                         float alpha, int M, int wbase, uint64_t seed) {
    const int t = blockIdx.x;
    const int r = (int) (((long long) wbase + (long long) t * 7919) % M);
    for (int i = threadIdx.x; i < N; i += blockDim.x) {
        uint64_t h = mix64((((uint64_t) t * N + (uint64_t) i) ^ seed));
        const float z = nrand(h);
        const float w = __half2float(__ushort_as_half(S[(size_t) r * (N / 32) + (i >> 5)])) * (float) Q[(size_t) r * N + i];
        X[(size_t) t * ldx + i] = alpha * w + z;
    }
}

// ---------------------------------------------------------------- timing: short bursts with rests (the clock stays up, like mb_mv5.cu)
template <class F> static double med_us(F f, int reps = 12, int trials = 7) {
    cudaEvent_t a, b;
    CK(cudaEventCreate(&a)); CK(cudaEventCreate(&b));
    f(); CK(cudaDeviceSynchronize());
    std::vector<double> v;
    for (int k = 0; k < trials; ++k) {
        usleep(3000);
        CK(cudaEventRecord(a, 0));
        for (int i = 0; i < reps; ++i) f();
        CK(cudaEventRecord(b, 0));
        CK(cudaEventSynchronize(b));
        float ms;
        CK(cudaEventElapsedTime(&ms, a, b));
        v.push_back(1000.0 * ms / reps);
    }
    CK(cudaEventDestroy(a)); CK(cudaEventDestroy(b));
    std::sort(v.begin(), v.end());
    return v[v.size() / 2];
}
static double key_val(unsigned long long k) { return qh::key_float((unsigned) (k >> 32)); }
static int key_row(unsigned long long k) { return (int) (0xffffffffu - (unsigned) k); }

struct Buf {
    const int8_t* Q; const uint16_t* S; uint4* P; float* err; uint16_t* sc; int M;
    float* X; float* Y; float* ub; float* dbg_c; float* dbg_e; float* L; int* Lrow; float* am;
    unsigned long long* bestC; unsigned long long* best; unsigned* ntot; int* abort; int* counter;
    int grid, block, stream, minb;   // MB_QH_GRID / MB_QH_BLOCK / MB_QH_STREAM / MB_QH_MINB (fast pass sweep)
};

template <int T>
static void run_case(Buf& b, int si) {
    const int M = b.M;
    // ---- stock reference: the engine's head for the token path (T = 1: k_mvTp<1,2,N> at 56 x 448) and windows (T = 2..4: k_mvTp<T,1,N> at 56 x 640)
    auto stock = [&] {
        if constexpr (T == 1) k_mvTp<1, 2, N><<<56, 448>>>(b.Q, b.S, M, b.X, N, b.Y, M, 0, 0);
        else k_mvTp<T, 1, N><<<56, 640>>>(b.Q, b.S, M, b.X, N, b.Y, M, 0, 0);
    };
    // ---- qhead: reset, round 1, lower bound, survivors (exact scoring)
    auto qreset = [&] {
        CK(cudaMemsetAsync(b.bestC, 0, (size_t) T * 8));
        CK(cudaMemsetAsync(b.best, 0, (size_t) T * 8));
        CK(cudaMemsetAsync(b.ntot, 0, 4));
        CK(cudaMemsetAsync(b.abort, 0, 4));
        CK(cudaMemsetAsync(b.counter, 0, 4));
    };
    auto qfast = [&] {
        if (b.minb == 3) k_fast<T, 3, false><<<b.grid, b.block>>>(b.P, b.sc, b.err, M, b.X, N, b.ub, nullptr, nullptr, b.bestC, b.counter);
        else if (b.minb == 2) {
            if (b.stream) k_fast<T, 2, true><<<b.grid, b.block>>>(b.P, b.sc, b.err, M, b.X, N, b.ub, nullptr, nullptr, b.bestC, b.counter);
            else k_fast<T, 2, false><<<b.grid, b.block>>>(b.P, b.sc, b.err, M, b.X, N, b.ub, nullptr, nullptr, b.bestC, b.counter);
        } else {
            if (b.stream) k_fast<T, 1, true><<<b.grid, b.block>>>(b.P, b.sc, b.err, M, b.X, N, b.ub, nullptr, nullptr, b.bestC, b.counter);
            else k_fast<T, 1, false><<<b.grid, b.block>>>(b.P, b.sc, b.err, M, b.X, N, b.ub, nullptr, nullptr, b.bestC, b.counter);
        }
    };
    auto qcand = [&] { k_cand<T><<<T, 32>>>(b.bestC, b.Q, b.S, b.X, N, M, b.L, b.Lrow); };
    auto qfused = [&] { k_score_fused<T><<<112, 256>>>(b.ub, b.L, b.L, b.Q, b.S, b.X, N, M, b.best, b.ntot, b.abort, ~0u); };
    auto qam = [&] { k_am<T><<<1, 32>>>(b.best, b.am, 0); };
    // ---- audit run (writes dbg arrays)
    stock(); CK(cudaDeviceSynchronize());
    {
        CK(cudaMemsetAsync(b.bestC, 0, (size_t) T * 8));
        CK(cudaMemsetAsync(b.counter, 0, 4));
        if (b.minb == 3) k_fast<T, 3, false><<<b.grid, b.block>>>(b.P, b.sc, b.err, M, b.X, N, b.ub, b.dbg_c, b.dbg_e, b.bestC, b.counter);
        else if (b.minb == 2) {
            if (b.stream) k_fast<T, 2, true><<<b.grid, b.block>>>(b.P, b.sc, b.err, M, b.X, N, b.ub, b.dbg_c, b.dbg_e, b.bestC, b.counter);
            else k_fast<T, 2, false><<<b.grid, b.block>>>(b.P, b.sc, b.err, M, b.X, N, b.ub, b.dbg_c, b.dbg_e, b.bestC, b.counter);
        } else {
            if (b.stream) k_fast<T, 1, true><<<b.grid, b.block>>>(b.P, b.sc, b.err, M, b.X, N, b.ub, b.dbg_c, b.dbg_e, b.bestC, b.counter);
            else k_fast<T, 1, false><<<b.grid, b.block>>>(b.P, b.sc, b.err, M, b.X, N, b.ub, b.dbg_c, b.dbg_e, b.bestC, b.counter);
        }
        k_cand<T><<<T, 32>>>(b.bestC, b.Q, b.S, b.X, N, M, b.L, b.Lrow);
        CK(cudaMemsetAsync(b.best, 0, (size_t) T * 8));
        CK(cudaMemsetAsync(b.ntot, 0, 4));
        CK(cudaMemsetAsync(b.abort, 0, 4));
        qfused();
        qam();
        CK(cudaDeviceSynchronize());
    }
    std::vector<float> ys((size_t) T * M), dc((size_t) T * M), de((size_t) T * M), L(T);
    std::vector<unsigned long long> bo(T);
    unsigned surv_tot = 0;
    std::vector<int> lr(T);
    CK(cudaMemcpy(ys.data(), b.Y, ys.size() * 4, cudaMemcpyDeviceToHost));
    CK(cudaMemcpy(dc.data(), b.dbg_c, dc.size() * 4, cudaMemcpyDeviceToHost));
    CK(cudaMemcpy(de.data(), b.dbg_e, de.size() * 4, cudaMemcpyDeviceToHost));
    CK(cudaMemcpy(bo.data(), b.best, bo.size() * 8, cudaMemcpyDeviceToHost));
    CK(cudaMemcpy(&surv_tot, b.ntot, 4, cudaMemcpyDeviceToHost));
    CK(cudaMemcpy(L.data(), b.L, L.size() * 4, cudaMemcpyDeviceToHost));
    CK(cudaMemcpy(lr.data(), b.Lrow, lr.size() * 4, cudaMemcpyDeviceToHost));
    int bad = 0, viol = 0, infrows = 0;
    double maxratio = 0.0, top = 0.0;
    for (int t = 0; t < T; ++t) {
        const float* const y = ys.data() + (size_t) t * M;
        float mx = -INFINITY;
        int mi = 0;
        double sum = 0.0, sum2 = 0.0;
        for (int r = 0; r < M; ++r) {
            const float v = y[r];
            sum += v, sum2 += (double) v * v;
            if (v > mx) mx = v, mi = r;
        }
        const double mean = sum / M, sd = sqrt(std::max(1e-20, sum2 / M - mean * mean));
        const double z = (mx - mean) / sd;
        const unsigned long long k = bo[(size_t) t];
        const int qi = k ? key_row(k) : lr[(size_t) t];
        const float qv = k ? (float) key_val(k) : L[(size_t) t] + 0.01f;
        const bool sameid = qi == mi;
        const bool samebits = !std::memcmp(&qv, &mx, 4);
        bad += !(sameid && samebits);
        if (t == 0) top = z;
        for (int r = 0; r < M; ++r) {
            const float E = de[(size_t) t * M + r];
            const float e = fabsf(dc[(size_t) t * M + r] - y[r]);
            if (!isfinite(E)) { ++infrows; continue; }
            const double ratio = (double) e / ((double) E + 1e-30);
            if (ratio > maxratio) maxratio = ratio;
            if (e > E) ++viol;
        }
        if (t == 0)
            printf("  T%d zmax %.2f (stock max %.2f, mean %.2f, sd %.2f) | qhead top %.2f row %d%s%s", T, z, mx, mean, sd, qv, qi,
                   sameid ? "" : " ID-DIFFER", samebits ? "" : " BITS-DIFFER");
        else
            printf(" T%d zmax %.2f%s%s", T, z, sameid ? "" : " ID-DIFFER", samebits ? "" : " BITS-DIFFER");
    }
    printf("\n  rows left: %u | audit: max |c-logit|/E %.3f, violations %d, E=inf rows %d, L0 %.2f, cand row %d\n",
           surv_tot, maxratio, viol, infrows, L[0], lr[0]);

    // ---- timings
    const double tstock = med_us(stock);
    auto fast_only = [&] { qreset(); qfast(); };
    const double tfast = med_us(fast_only);
    const double tcand = med_us(qcand);
    qcand(); CK(cudaDeviceSynchronize());
    auto fused_only = [&] {
        CK(cudaMemsetAsync(b.best, 0, (size_t) T * 8));
        CK(cudaMemsetAsync(b.ntot, 0, 4));
        CK(cudaMemsetAsync(b.abort, 0, 4));
        qfused();
    };
    const double tfused = med_us(fused_only);
    const double tam = med_us(qam);
    auto qall = [&] { qreset(); qfast(); qcand(); qfused(); qam(); };
    const double tall = med_us(qall);
    printf("  times us: stock %.1f | qhead fast %.1f + cand %.1f + fused %.1f + am %.1f (sum %.1f) | total %.1f = %.2fx | rows left %u, zmax %.2f, bad %d (seed %d)\n",
           tstock, tfast, tcand, tfused, tam, tfast + tcand + tfused + tam, tall, tstock / tall, surv_tot, top, bad, si);
    fflush(stdout);
}

template <int T> static void dispatch_t(Buf& b, int si) { run_case<T>(b, si); }

int main(int argc, char** argv) {
    const char* ts = argc > 1 ? argv[1] : "1,2,3,4";
    const float zpeak = argc > 2 ? (float) atof(argv[2]) : 10.f;
    const int seeds = argc > 3 ? atoi(argv[3]) : 2;
    const int M = argc > 4 ? atoi(argv[4]) : VH;
    const int Tmax = 4;
    int dev = 0;
    CK(cudaGetDevice(&dev));
    cudaDeviceProp prop;
    CK(cudaGetDeviceProperties(&prop, dev));
    printf("mb_qhead: device %d %s (%d SMs), M=%d N=%d, zpeak=%.1f, seeds=%d\n", dev, prop.name, prop.multiProcessorCount, M, N, zpeak, seeds);
    // ---- matrix and its 4-bit copy
    int8_t* Q; uint16_t* S; uint4* P; float* err; uint16_t* sc;
    CK(cudaMalloc(&Q, (size_t) M * N));
    CK(cudaMalloc(&S, (size_t) M * (N / 32) * 2));
    const int grp = (M + G - 1) / G;
    CK(cudaMalloc(&P, (size_t) grp * CH * G * sizeof(uint4)));
    CK(cudaMemset(P, 0, (size_t) grp * CH * G * sizeof(uint4)));
    CK(cudaMalloc(&err, (size_t) M * sizeof(float)));
    CK(cudaMalloc(&sc, (size_t) NGS * M * sizeof(uint16_t)));
    {
        const size_t nb = (size_t) M * (N / 32);
        k_fill_q8<<<(unsigned) ((nb + 255) / 256), 256>>>(Q, S, M, 0x1234567ull);
        CK(cudaDeviceSynchronize());
    }
    // pack (one-time at load)
    {
        cudaEvent_t a, b;
        CK(cudaEventCreate(&a)); CK(cudaEventCreate(&b));
        k_pack<<<M, CH>>>(Q, S, P, err, sc, M);   // warm
        CK(cudaDeviceSynchronize());
        const int reps = 3;
        CK(cudaEventRecord(a, 0));
        for (int i = 0; i < reps; ++i) k_pack<<<M, CH>>>(Q, S, P, err, sc, M);
        CK(cudaEventRecord(b, 0));
        CK(cudaEventSynchronize(b));
        float ms;
        CK(cudaEventElapsedTime(&ms, a, b));
        printf("pack: %.1f ms (%.0f MB read + %.0f MB written one-time)\n", ms / reps, (double) ((size_t) M * N + (size_t) M * (N / 32) * 2) / 1e6,
               (double) ((size_t) grp * CH * G * sizeof(uint4) + (size_t) M * sizeof(float) + (size_t) NGS * M * sizeof(uint16_t)) / 1e6);
        CK(cudaEventDestroy(a)); CK(cudaEventDestroy(b));
    }
    float e0[2]; uint16_t s0[2];
    CK(cudaMemcpy(e0, err, sizeof(e0), cudaMemcpyDeviceToHost));
    CK(cudaMemcpy(s0, sc, sizeof(s0), cudaMemcpyDeviceToHost));
    const float s00 = __half2float(__ushort_as_half(s0[0])), s10 = __half2float(__ushort_as_half(s0[1]));
    printf("row0 err %.5f | row1 err %.5f | scale g0 row0 %.5f row1 %.5f\n", e0[0], e0[1], s00, s10);
    Buf b{};
    b.Q = Q; b.S = S; b.P = P; b.err = err; b.sc = sc; b.M = M;
    b.grid = getenv("MB_QH_GRID") ? atoi(getenv("MB_QH_GRID")) : 56;
    b.block = getenv("MB_QH_BLOCK") ? atoi(getenv("MB_QH_BLOCK")) : qh::NT;
    b.stream = getenv("MB_QH_STREAM") ? atoi(getenv("MB_QH_STREAM")) : 0;
    b.minb = getenv("MB_QH_MINB") ? atoi(getenv("MB_QH_MINB")) : 1;
    printf("fast config: grid %d block %d stream %d minb %d\n", b.grid, b.block, b.stream, b.minb);
    CK(cudaMalloc(&b.X, (size_t) Tmax * N * 4));
    CK(cudaMalloc(&b.Y, (size_t) Tmax * M * 4));
    CK(cudaMalloc(&b.ub, (size_t) Tmax * M * 4));
    CK(cudaMalloc(&b.dbg_c, (size_t) Tmax * M * 4));
    CK(cudaMalloc(&b.dbg_e, (size_t) Tmax * M * 4));
    CK(cudaMalloc(&b.L, Tmax * 4));
    CK(cudaMalloc(&b.Lrow, Tmax * 4));
    CK(cudaMalloc(&b.bestC, Tmax * 8));
    CK(cudaMalloc(&b.best, Tmax * 8));
    CK(cudaMalloc(&b.ntot, 4));
    CK(cudaMalloc(&b.abort, 4));
    CK(cudaMalloc(&b.counter, 4));
    CK(cudaMalloc(&b.am, Tmax * 2 * 4));
    std::vector<float> xh((size_t) Tmax * N);
    for (int s = 0; s < seeds; ++s) {
        const int wbase = 12345 + s * 1009;
        const float alpha = (zpeak > 0.f && zpeak * zpeak < (float) N) ? zpeak / sqrtf((float) N - zpeak * zpeak) : 0.f;
        k_fill_x<<<Tmax, 256>>>(Q, S, b.X, N, alpha, M, wbase, 0x9e3779b9ull + (uint64_t) s * 1315423911ull);
        CK(cudaDeviceSynchronize());
        CK(cudaMemcpy(xh.data(), b.X, xh.size() * 4, cudaMemcpyDeviceToHost));
        printf("--- seed %d: x rows", s);
        for (int t = 0; t < Tmax; ++t) {
            double n2 = 0, mx = 0;
            for (int i = 0; i < N; ++i) {
                const float v = xh[(size_t) t * N + i];
                n2 += (double) v * v;
                mx = std::max(mx, (double) fabsf(v));
            }
            printf(" t%d |x|=%.1f max=%.1f", t, sqrt(n2), mx);
        }
        printf("\n");
        for (int i = 0; ts[i] && i < 8; ++i) {
            if (ts[i] == ',') continue;
            const int t = ts[i] - '0';
            if (t == 1) dispatch_t<1>(b, s);
            else if (t == 2) dispatch_t<2>(b, s);
            else if (t == 3) dispatch_t<3>(b, s);
            else if (t == 4) dispatch_t<4>(b, s);
        }
    }
    return 0;
}

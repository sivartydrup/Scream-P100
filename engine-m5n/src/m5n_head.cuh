// m5n_head.cuh (prototype, 1 Jan 2027): the output matrix in two rounds for engine-m5n's Q8_0 head,
// after 404 Engine's qhead (MIT; q4e_head.cuh). Every row gets a rough score from a 4-bit copy with a
// scale per SCS=96 columns and a bound on its error; only rows that can still win get the exact Q8_0
// score in the stock kernel's order. One card at a time here: the bench (bench/mb_qhead.cu) tests the
// pieces before any engine change.
#pragma once
#include "m5n_kern.cuh"

namespace m5n {
namespace qh {

constexpr int G = 32;         // rows in a group: a warp's 32 lanes, a lane a row
constexpr int CH = N / 32;    // 32-column chunks in a row (96)
constexpr int SCS = 96;       // columns sharing one 4-bit scale (3 chunks)
constexpr int GCH = SCS / 32; // chunks per scale group (3)
constexpr int NGS = CH / GCH; // scale groups a row (32)
constexpr int NT = 14 * 32;   // threads of the fast pass (448)
constexpr int NW = NT / 32;   // its warps (14)
constexpr int PACK_TRIALS = 24;
constexpr float SLACK = 1.05f;   // margin over ||w - w4|| ||x|| for the half-precision sums (q4e measured <= a quarter of E)
constexpr float FAR = 500.f;     // |x| from which on x * 128 would leave f16's range: every row is left over
constexpr unsigned SURV_MAX = 20480u;   // rows left over on one card above which its fused pass stops and that card runs the stock head

__device__ __forceinline__ uint4 ld_copy(const uint4* p) { return __ldg(p); }
__device__ __forceinline__ uint4 ld_copy_cs(const uint4* p) { return __ldcs(p); }

// f16x2 FMA on raw words (the copy holds the 4-bit levels as f16 subnormal bit patterns, as q4e's q4e_head.cuh does)
__device__ __forceinline__ uint32_t fma2(uint32_t a, uint32_t b, uint32_t c) {
    uint32_t d;
    asm("fma.rn.f16x2 %0, %1, %2, %3;" : "=r"(d) : "r"(a), "r"(b), "r"(c));
    return d;
}
__device__ __forceinline__ float h2sum(uint32_t a) {
    const half2 h = *reinterpret_cast<const half2*>(&a);
    return __low2float(h) + __high2float(h);
}
__device__ __forceinline__ uint32_t pack_h2(float lo, float hi) {
    const half2 h = __floats2half2_rn(lo, hi);
    return *reinterpret_cast<const uint32_t*>(&h);
}

// float <-> monotonically ordered unsigned (ties in rank_key go to the lower row)
__device__ __forceinline__ unsigned float_key(float f) {
    const unsigned b = __float_as_uint(f);
    return (b >> 31) ? ~b : (b | 0x80000000u);
}
__host__ __device__ __forceinline__ float key_float(unsigned k) {
    union { unsigned u; float f; } x;
    x.u = (k >> 31) ? (k & 0x7fffffffu) : ~k;
    return x.f;
}
__device__ __forceinline__ unsigned long long rank_key(float v, int r) {
    return ((unsigned long long) float_key(v) << 32) | (unsigned long long) (0xffffffffu - (unsigned) r);
}

// exact row dot in the stock Q8_0 order (k_mv3q / k_mvTq / k_mvTp: a lane's chunks of 16 columns, c = lane, lane + 32, ..)
__device__ __forceinline__ float q8_row_dot(const int8_t* __restrict__ Q, const uint16_t* __restrict__ S, int r, const float* __restrict__ x) {
    const int lane = threadIdx.x & 31;
    const uint4* const w = reinterpret_cast<const uint4*> (Q + (size_t) r * N);
    const uint16_t* const sc = S + (size_t) r * (N / 32);
    const float4* const x4 = reinterpret_cast<const float4*> (x);
    float s = 0.f;
    for (int c = lane; c < N / 16; c += 32) {
        const uint4 q = __ldg(w + c);
        const float d = h16f(sc + (c >> 1));
        s = q8dot16(q, d, x4 + 4 * c, s);
    }
    return warp_sum(s);
}

// ---------------------------------------------------------------- the 4-bit copy of each row
// P layout: [group][chunk][row in group] x 4 words (16 bytes); a warp reads its 32 rows of one chunk as 512 contiguous bytes.
// Word q of a chunk holds 8 levels, column 8q + j at bits 4j (0..15). Each SCS=96-column group has its own f16 scale
// scale[group][row] (contiguous across rows of a warp); err[row] = ||w - w4|| * 1.00001 over the whole row.
// One block a row, CH threads a row (each thread its 32-column chunk; GCH=3 threads share a scale group).
__global__ void __launch_bounds__(CH) k_pack(const int8_t* __restrict__ Q, const uint16_t* __restrict__ S, uint4* __restrict__ P,
                                             float* __restrict__ err, uint16_t* __restrict__ sc, int M) {
    const int r = blockIdx.x, i = threadIdx.x;
    if (r >= M) return;
    __shared__ float red[CH];
    __shared__ float gerr[NGS];
    const int sg = i / GCH;
    const float d = h16f(S + (size_t) r * (N / 32) + i);
    const int8_t* const qr = Q + (size_t) r * N + 32 * i;
    float v[32];
    float qq = 0.f;
#pragma unroll
    for (int l = 0; l < 32; ++l) {
        v[l] = d * (float) qr[l];
        qq += v[l] * v[l];
    }
    auto group_sum = [&](float x) {
        red[i] = x;
        __syncthreads();
        float s = 0.f;
        for (int n = 0; n < GCH; ++n) s += red[sg * GCH + n];
        __syncthreads();
        return s;
    };
    const float sd0 = sqrtf(group_sum(qq) / (float) SCS);
    const float sd = sd0 > 0.f ? sd0 : 1.f;
    auto level = [](float x, float s) {
        const int l = (int) floorf(x / s) + 8;
        return l < 0 ? 0 : l > 15 ? 15 : l;
    };
    float be = 1e30f, bs = 1.f;
    for (int t = 0; t < PACK_TRIALS; ++t) {
        const float s = sd * 0.25f * (1.f + 0.03f * t);
        float e = 0.f;
#pragma unroll
        for (int l = 0; l < 32; ++l) {
            const float y = v[l] - s * ((float) level(v[l], s) - 7.5f);
            e += y * y;
        }
        const float ge = group_sum(e);
        if (ge < be) be = ge, bs = s;
    }
    bs = __half2float(__float2half_rn(bs));
    if (!(bs > 0.f)) bs = 1.f;
    float e16 = 0.f;
#pragma unroll
    for (int l = 0; l < 32; ++l) {
        const float y = v[l] - bs * ((float) level(v[l], bs) - 7.5f);
        e16 += y * y;
    }
    const float ge16 = group_sum(e16);
    uint32_t w[4] = {0u, 0u, 0u, 0u};
#pragma unroll
    for (int l = 0; l < 32; ++l) w[l >> 3] |= (uint32_t) level(v[l], bs) << (4 * (l & 7));
    const int g = r / G, ri = r % G;
    reinterpret_cast<uint4*> (P)[(size_t) (g * CH + i) * G + ri] = make_uint4(w[0], w[1], w[2], w[3]);
    if (i % GCH == 0) {
        gerr[sg] = ge16;
        sc[(size_t) sg * M + r] = __half_as_ushort(__float2half_rn(bs));
    }
    __syncthreads();
    if (i == 0) {
        float te = 0.f;
        for (int k = 0; k < NGS; ++k) te += gerr[k];
        err[r] = sqrtf(te) * 1.00001f;
    }
}

// ---------------------------------------------------------------- round 1: approximate scores and upper bounds
// ub[t * M + r] = c + E + 1e-3 (stores INFINITY where x is out of f16's range: the row is left over)
// best holds the best approximate (c, row) per token in rank_key form; counter is reset by the caller.
// dbg_c / dbg_e (may be null) receive the raw c and E for the bench's bound audit.
template <int TT, int MINB = 1, bool STREAM = false>
__global__ void __launch_bounds__(NT, MINB) k_fast(const uint4* __restrict__ P, const uint16_t* __restrict__ sc, const float* __restrict__ err, int M,
                                                const float* __restrict__ X, int ldx, float* __restrict__ ub,
                                                float* __restrict__ dbg_c, float* __restrict__ dbg_e,
                                                unsigned long long* __restrict__ best, int* __restrict__ counter) {
    __shared__ uint32_t xsh[(size_t) TT * CH * 16];   // half2 pairs: [t][chunk][word * 4 + pair]
    __shared__ float wred[NW][2 * TT];
    __shared__ float xnorm[TT];
    __shared__ float xsumg[(size_t) TT * NGS];
    const int tid = threadIdx.x, lane = tid & 31, wp = tid >> 5;
    const int nthreads = blockDim.x, nwarps = blockDim.x >> 5;
    const int NG = (M + G - 1) / G;
    float lq[TT], lm[TT];
#pragma unroll
    for (int t = 0; t < TT; ++t) lq[t] = lm[t] = 0.f;
    for (int t = 0; t < TT; ++t) {
        const float* const x = X + (size_t) t * ldx;
        for (int idx = tid; idx < CH * 16; idx += nthreads) {
            const int c = idx >> 4, qp = idx & 15, q = qp >> 2, pr = qp & 3;
            const int ca = c * 32 + 8 * q + pr, cb = ca + 4;
            const float a = x[ca], b = x[cb];
            const float fac = (pr & 1) ? 8.f : 128.f;
            xsh[((size_t) t * CH + c) * 16 + qp] = pack_h2(a * fac, b * fac);
            lq[t] += a * a + b * b;
            lm[t] = fmaxf(lm[t], fmaxf(fabsf(a), fabsf(b)));
        }
    }
#pragma unroll
    for (int t = 0; t < TT; ++t) {
        float q = lq[t], m = lm[t];
        for (int o = 16; o; o >>= 1) {
            q += __shfl_xor_sync(0xffffffffu, q, o);
            m = fmaxf(m, __shfl_xor_sync(0xffffffffu, m, o));
        }
        if (lane == 0) {
            wred[wp][t] = q;
            wred[wp][TT + t] = m;
        }
    }
    __syncthreads();
    if (tid < TT) {
        float q = 0.f, m = 0.f;
        for (int w = 0; w < nwarps; ++w) {
            q += wred[w][tid];
            m = fmaxf(m, wred[w][TT + tid]);
        }
        const float norm = sqrtf(q);
        xnorm[tid] = (m < FAR) ? norm * SLACK : INFINITY;
    }
    for (int idx = tid; idx < TT * NGS; idx += nthreads) {
        const int t = idx / NGS, sg = idx % NGS;
        const float* const x = X + (size_t) t * ldx + (size_t) sg * SCS;
        float s = 0.f;
#pragma unroll 4
        for (int j = 0; j < SCS; ++j) s += x[j];
        xsumg[idx] = 7.5f * s;
    }
    __syncthreads();
    float bl[TT];
    int br[TT];
#pragma unroll
    for (int t = 0; t < TT; ++t) bl[t] = -INFINITY, br[t] = 0x7fffffff;
    for (;;) {
        int g = 0;
        if (lane == 0) g = atomicAdd(counter, 1);
        g = __shfl_sync(0xffffffffu, g, 0);
        if (g >= NG) break;
        const int r = g * G + lane;
        const bool live = r < M;
        const float er = live ? __ldg(err + r) : 0.f;
        const uint4* const pp = P + (size_t) g * CH * G + lane;
        uint4 wc = live ? (STREAM ? ld_copy_cs(pp) : ld_copy(pp)) : make_uint4(0u, 0u, 0u, 0u);
        float total[TT];
#pragma unroll
        for (int t = 0; t < TT; ++t) total[t] = 0.f;
        for (int sg = 0; sg < NGS; ++sg) {
            const float scf = live ? h16f(sc + (size_t) sg * M + r) : 0.f;
            float gacc[TT];
#pragma unroll
            for (int t = 0; t < TT; ++t) gacc[t] = 0.f;
#pragma unroll
            for (int gi = 0; gi < GCH; ++gi) {
                const int c = sg * GCH + gi;
                uint4 wn = make_uint4(0u, 0u, 0u, 0u);
                if (c + 1 < CH && live) wn = STREAM ? ld_copy_cs(pp + (size_t) (c + 1) * G) : ld_copy(pp + (size_t) (c + 1) * G);
                uint32_t a[TT];
#pragma unroll
                for (int t = 0; t < TT; ++t) a[t] = 0u;
#pragma unroll
                for (int q = 0; q < 4; ++q) {
                    const uint32_t w = q == 0 ? wc.x : q == 1 ? wc.y : q == 2 ? wc.z : wc.w;
                    const uint32_t ws = w >> 8;
                    const uint32_t d0 = w & 0x000F000Fu, d1 = w & 0x00F000F0u, d2 = ws & 0x000F000Fu, d3 = ws & 0x00F000F0u;
                    const uint32_t* const xp = &xsh[(size_t) c * 16 + q * 4];
#pragma unroll
                    for (int t = 0; t < TT; ++t) {
                        const uint32_t* const xt = xp + (size_t) t * CH * 16;
                        a[t] = fma2(d0, xt[0], a[t]);
                        a[t] = fma2(d1, xt[1], a[t]);
                        a[t] = fma2(d2, xt[2], a[t]);
                        a[t] = fma2(d3, xt[3], a[t]);
                    }
                }
#pragma unroll
                for (int t = 0; t < TT; ++t) gacc[t] += h2sum(a[t]);
                wc = wn;
            }
            const float sg131 = scf * 131072.f;
#pragma unroll
            for (int t = 0; t < TT; ++t) {
                total[t] = fmaf(gacc[t], sg131, total[t]);
                total[t] = fmaf(-scf, xsumg[(size_t) t * NGS + sg], total[t]);
            }
        }
        if (live) {
#pragma unroll
            for (int t = 0; t < TT; ++t) {
                float c = 0.f, E;
                if (xnorm[t] >= 1e30f) E = INFINITY;
                else {
                    c = total[t];
                    E = er * xnorm[t];
                }
                const float u = (E >= 1e30f) ? INFINITY : c + E + 1e-3f;
                ub[(size_t) t * M + r] = u;
                if (dbg_c) {
                    dbg_c[(size_t) t * M + r] = c;
                    dbg_e[(size_t) t * M + r] = E;
                }
                if (c > bl[t] || (c == bl[t] && r < br[t])) bl[t] = c, br[t] = r;
            }
        }
    }
#pragma unroll
    for (int t = 0; t < TT; ++t) {
        float v = bl[t];
        int r = br[t];
        for (int o = 16; o; o >>= 1) {
            const float v2 = __shfl_xor_sync(0xffffffffu, v, o);
            const int r2 = __shfl_xor_sync(0xffffffffu, r, o);
            if (v2 > v || (v2 == v && r2 < r)) v = v2, r = r2;
        }
        if (lane == 0 && v > -INFINITY) atomicMax(best + t, rank_key(v, r));
    }
}

// ---------------------------------------------------------------- round 2a: exact lower bound from round 1's best row
template <int TT>
__global__ void k_cand(const unsigned long long* __restrict__ best, const int8_t* __restrict__ Q, const uint16_t* __restrict__ S,
                       const float* __restrict__ X, int ldx, int M, float* __restrict__ L, int* __restrict__ Lrow) {
    const int t = blockIdx.x;
    if (t >= TT) return;
    const int lane = threadIdx.x & 31;
    const unsigned long long k = best[t];
    int r = k ? (int) (0xffffffffu - (unsigned) k) : 0;
    if (r >= M) r = 0;
    const float v = q8_row_dot(Q, S, r, X + (size_t) t * ldx);
    if (lane == 0) L[t] = v - 0.01f, Lrow[t] = r;
}

// ---------------------------------------------------------------- round 2b: count and exact-score the rows left over
// A warp takes tiles of 32 rows: a lane a row's upper bound (a coalesced 128-byte load), __ballot_sync finds the rows
// left over. The fused kernel counts them into ntot and, once a card passes limit, raises abort and stops: the host
// then runs that card's stock head (so no host round trip sits between counting and scoring). No abort: every row
// whose bound can beat Lself/Lpeer is exact-scored and the result is the stock head's.
template <int TT>
__global__ void __launch_bounds__(256) k_score_fused(const float* __restrict__ ub, const float* __restrict__ Lself, const float* __restrict__ Lpeer,
                                                     const int8_t* __restrict__ Q, const uint16_t* __restrict__ S,
                                                     const float* __restrict__ X, int ldx, int M, unsigned long long* __restrict__ best,
                                                     unsigned* __restrict__ ntot, int* __restrict__ abort, unsigned limit) {
    float L[TT];
#pragma unroll
    for (int t = 0; t < TT; ++t) L[t] = fmaxf(Lself[t], Lpeer[t]);
    const int lane = threadIdx.x & 31;
    const int gw = blockIdx.x * (blockDim.x >> 5) + (threadIdx.x >> 5);
    const int nw = gridDim.x * (blockDim.x >> 5);
    const int ntile = (M + 31) / 32;
    volatile int* const ab = abort;
#pragma unroll
    for (int t = 0; t < TT; ++t) {
        const float* const ubt = ub + (size_t) t * M;
        const float* const xt = X + (size_t) t * ldx;
        const float Lt = L[t];
        unsigned long long my = 0ull;
        for (int tile = gw; tile < ntile; tile += nw) {
            if (*ab) break;
            const int r = tile * 32 + lane;
            unsigned mask = __ballot_sync(0xffffffffu, r < M && ubt[r] >= Lt);
            if (!mask) continue;
            const unsigned cnt = __popc(mask);
            unsigned before = 0;
            if (lane == 0) before = atomicAdd(ntot, cnt);
            before = __shfl_sync(0xffffffffu, before, 0);
            if (before + cnt > limit) {
                if (lane == 0) atomicExch(abort, 1);
                break;
            }
            while (mask) {
                const int b = __ffs(mask) - 1;
                mask &= mask - 1;
                const float v = q8_row_dot(Q, S, tile * 32 + b, xt);
                const unsigned long long key = rank_key(v, tile * 32 + b);
                if (key > my) my = key;
            }
        }
        if (lane == 0 && my) atomicMax(best + t, my);
    }
}

// ---------------------------------------------------------------- the engine's argmax row from the winner key (value, token id = base + row)
template <int TT>
__global__ void k_am(const unsigned long long* __restrict__ best, float* __restrict__ am, int base) {
    const int t = threadIdx.x;
    if (t >= TT) return;
    const unsigned long long k = best[t];
    if (!k) {
        am[2 * t] = -INFINITY;
        am[2 * t + 1] = __int_as_float(base);
        return;
    }
    am[2 * t] = key_float((unsigned) (k >> 32));
    am[2 * t + 1] = __int_as_float(base + (int) (0xffffffffu - (unsigned) k));
}

}   // namespace qh
}   // namespace m5n

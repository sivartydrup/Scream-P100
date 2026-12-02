// E030-r04: 0 keeps the stock row schedule; 1 builds the hand-scheduled IQ3_S path.
#ifndef FNX_ROWS_SCHED
#define FNX_ROWS_SCHED 0
#endif

#if FNX_ROWS_SCHED
// E030-r04: the IQ3_S run split into its 12 shared-table loads (4 sign words, 8 grid rows)
// and its 32-weight half2 chain. The chain is the same as row_run<21>: h is *not* reset
// between the two halves, so both 16-value halves feed one accumulator. Keeping the loads
// in a separate inlined step lets the next run's loads issue before the current chain.
template <int IB>
__device__ __forceinline__ void iq3s_tables(const uint32_t (&W)[kGrW<21>], const uint4* tab, uint4 (&o)[4], float& d0) {
    uint32_t rw[RunWords<21>::n];
    run_words<21, IB>(W, rw);
    const uint2* grid = reinterpret_cast<const uint2*>(tab);
    const uint4* sign = tab + 256;
    const uint32_t qh = rw[5] & 255, sc = (rw[5] >> 8) & 255;
    d0 = h2f(uint16_t(rw[5] >> 16)) * float(1 + 2 * sc);
#pragma unroll
    for (int j = 0; j < 4; ++j) {
        const uint32_t i1 = (rw[j] & 255) | ((qh << (8 - 2 * j)) & 256), i2 = (rw[j] >> 8) | ((qh << (7 - 2 * j)) & 256);
        const uint4 sg = sign[(rw[4] >> (8 * j)) & 255];
        const uint2 g1 = grid[i1], g2 = grid[i2];
        o[j] = make_uint4(g1.x ^ sg.x, g1.y ^ sg.y, g2.x ^ sg.z, g2.y ^ sg.w);
    }
}

template <int TT>
__device__ __forceinline__ void iq3s_fma(const uint4 (&o)[4], float d0, int run, const uint4* const (&xp)[TT], int n, float (&s)[TT]) {
#pragma unroll
    for (int k = 0; k < TT; ++k) {
        if (k >= n) continue;
        half2 h = as_half2(0u);
#pragma unroll
        for (int q = 0; q < 2; ++q) {
            const uint4 x = __ldg(xp[k] + 4 * run + q);
            h = __hfma2(as_half2(o[q].x), as_half2(x.x), h);
            h = __hfma2(as_half2(o[q].y), as_half2(x.y), h);
            h = __hfma2(as_half2(o[q].z), as_half2(x.z), h);
            h = __hfma2(as_half2(o[q].w), as_half2(x.w), h);
        }
#pragma unroll
        for (int q = 2; q < 4; ++q) {
            const uint4 x = __ldg(xp[k] + 4 * run + q);
            h = __hfma2(as_half2(o[q].x), as_half2(x.x), h);
            h = __hfma2(as_half2(o[q].y), as_half2(x.y), h);
            h = __hfma2(as_half2(o[q].z), as_half2(x.z), h);
            h = __hfma2(as_half2(o[q].w), as_half2(x.w), h);
        }
        float2 f = __half22float2(h);
        s[k] += d0 * (f.x + f.y);
    }
}
#endif

#if FNX_ROWS_SCHED
                if constexpr (TY == 21 && TT <= 8) {
                    uint4 oa[4], ob[4];
                    float da, db;
                    iq3s_tables<0>(W, tab, oa, da);
                    iq3s_tables<1>(W, tab, ob, db);
                    iq3s_fma<TT>(oa, da, r0 + 0, xp, n, s);
                    iq3s_tables<2>(W, tab, oa, da);
                    iq3s_fma<TT>(ob, db, r0 + 1, xp, n, s);
                    iq3s_tables<3>(W, tab, ob, db);
                    iq3s_fma<TT>(oa, da, r0 + 2, xp, n, s);
                    iq3s_tables<4>(W, tab, oa, da);
                    iq3s_fma<TT>(ob, db, r0 + 3, xp, n, s);
                    iq3s_tables<5>(W, tab, ob, db);
                    iq3s_fma<TT>(oa, da, r0 + 4, xp, n, s);
                    iq3s_tables<6>(W, tab, oa, da);
                    iq3s_fma<TT>(ob, db, r0 + 5, xp, n, s);
                    iq3s_tables<7>(W, tab, ob, db);
                    iq3s_fma<TT>(oa, da, r0 + 6, xp, n, s);
                    iq3s_fma<TT>(ob, db, r0 + 7, xp, n, s);
                } else {
#endif
#if FNX_ROWS_SCHED
                }
#endif
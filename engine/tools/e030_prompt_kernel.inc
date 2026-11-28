// E030-r02: gemm4 over the repacked IQ3_S group. RP 1 = the 112-byte block (7 aligned uint4 a group, the run's fields at fixed
// word lanes), RP 2 = the 128-byte materialization (8 uint4, one load a run). Tiles, tables, activation staging, arithmetic and
// order are gemm4_kernel's; only where the group's words come from and how a run's fields are read differ.
template <int RP>
__launch_bounds__(kThreads)
__global__ void gemm4_kernel_rp21(Args a) {
    extern __shared__ uint4 sm[];
    constexpr int TL = kTL, RL = kRL, NT = kThreads, KU = k4KU, TB = k4TB;
    constexpr int SU = RP == 1 ? 7 : 8, GB = RP == 1 ? 112 : 128;
    uint4* const sw = sm;                 // [k4NB rows][KU]
    uint4* const sx = sm + k4NB * KU;     // [TB tokens][KU]
    uint4* const sg = sx + TB * KU;       // [k4NB rows][SU]: a row's repacked block
    uint4* const tab = sg + k4NB * SU;
    const int tid = int(threadIdx.x), b = int(blockIdx.x);
    int e = 0;
    while (e + 1 < a.n && b >= a.first[e + 1]) ++e;
    const int rel = b - a.first[e];
    const int tt = rel % a.tiles[e], rr = rel / a.tiles[e];
    const int n00 = rr * k4NB, t00 = a.r0[e] + tt * TB, tend = a.r0[e] + a.rows[e], N = a.N;
    const int ni = tid & 15, ti = tid >> 4;
    const int n0 = n00 + ni * RL, t0 = t00 + ti * TL;
    const bool act = t0 < tend && n0 < N;
    const int my_row = n00 + tid;
    const uint8_t* const we = a.W + std::size_t(e) * a.expert_bytes;
    const uint4* const X = a.X;
    const int ldx_u = a.ldx_u;
    const std::size_t row_bytes = a.row_bytes;
    const Tabs t = a.t;
    half2 h[TL][RL];
    float s[TL][RL];
#pragma unroll
    for (int i = 0; i < TL; ++i)
#pragma unroll
        for (int r = 0; r < RL; ++r) { h[i][r] = as_half2(0u); s[i][r] = 0.0f; }
    stage_tabs<21>(t, tab, tid, NT);
    __syncthreads();
    const int nu = a.K / 8;
    for (int u0 = 0; u0 < nu; u0 += KU) {
        const int run0 = u0 >> 2;
        if ((run0 & (kRunsGr<21> - 1)) == 0 && my_row < N) {
            const uint4* al = reinterpret_cast<const uint4*>(we + std::size_t(my_row) * row_bytes + std::size_t(run0 / kRunsGr<21>) * GB);
            uint4 v[SU];
#pragma unroll
            for (int q = 0; q < SU; ++q) v[q] = __ldg(al + q);
#pragma unroll
            for (int q = 0; q < SU; ++q) sg[tid * SU + q] = v[q];
        }
        for (int j0 = tid; j0 < TB * KU; j0 += 4 * NT) {
            uint4 v[4];
#pragma unroll
            for (int q = 0; q < 4; ++q) {
                const int i = j0 + q * NT, r = i / KU, c = i % KU;
                if (i < TB * KU && t00 + r < tend) v[q] = __ldg(X + std::size_t(t00 + r) * ldx_u + u0 + c);
            }
#pragma unroll
            for (int q = 0; q < 4; ++q) {
                const int i = j0 + q * NT, r = i / KU;
                if (i < TB * KU && t00 + r < tend) sx[i] = v[q];
            }
        }
        __syncthreads();
        if (my_row < N) {
            const uint32_t* gw = reinterpret_cast<const uint32_t*>(sg + tid * SU);
#pragma unroll
            for (int j = 0; j < 2; ++j) {
                const int ib = (run0 + j) & 7;   // the group is staged once per 8 runs and read across four steps
                uint32_t rw[6];
                if constexpr (RP == 1) {
                    rw[0] = gw[2 * ib] & 0xffffu;
                    rw[1] = gw[2 * ib] >> 16;
                    rw[2] = gw[2 * ib + 1] & 0xffffu;
                    rw[3] = gw[2 * ib + 1] >> 16;
                    rw[4] = gw[16 + ib];
                    rw[5] = ((gw[24 + ib / 4] >> (8 * (ib & 3))) & 255u) | (((gw[26] >> (4 * ib)) & 15u) << 8) | ((gw[27] & 0xffffu) << 16);
                } else {
                    rw[0] = gw[4 * ib] & 0xffffu;
                    rw[1] = gw[4 * ib] >> 16;
                    rw[2] = gw[4 * ib + 1] & 0xffffu;
                    rw[3] = gw[4 * ib + 1] >> 16;
                    rw[4] = gw[4 * ib + 2];
                    rw[5] = gw[4 * ib + 3];
                }
                uint4 o[4];
                finish_s<21>(tab, t, rw, o);
#pragma unroll
                for (int q = 0; q < 4; ++q) sw[tid * KU + 4 * j + q] = o[q];
            }
        }
        __syncthreads();
        if (act) {
            const int wb = ni * RL * KU, xb = ti * TL * KU;
            int cc = tid & (KU - 1);
            for (int c = 0; c < KU; ++c) {
                uint4 wr[RL], xr[TL];
#pragma unroll
                for (int r = 0; r < RL; ++r) wr[r] = sw[wb + r * KU + cc];
#pragma unroll
                for (int i = 0; i < TL; ++i) xr[i] = sx[xb + i * KU + cc];
                cc = (cc + 1) & (KU - 1);
#define P100_MACP(F) \
                _Pragma("unroll") \
                for (int i = 0; i < TL; ++i) \
                    _Pragma("unroll") \
                    for (int r = 0; r < RL; ++r) h[i][r] = __hfma2(as_half2(wr[r].F), as_half2(xr[i].F), h[i][r]);
                P100_MACP(x) P100_MACP(y) P100_MACP(z) P100_MACP(w)
#undef P100_MACP
            }
#pragma unroll
            for (int i = 0; i < TL; ++i)
#pragma unroll
                for (int r = 0; r < RL; ++r) fold_one(h[i][r], s[i][r]);
        }
        __syncthreads();
    }
    if (act) {
#pragma unroll
        for (int i = 0; i < TL; ++i)
            if (t0 + i < tend) {
                float* yr = a.Y + std::size_t(t0 + i) * a.ldy + n0;
#pragma unroll
                for (int r = 0; r < RL; ++r) yr[r] = s[i][r];
            }
    }
}

inline bool launch4_rp(int rp, const void* W, std::size_t expert_bytes, std::size_t row_bytes, int n_out, int K, const void* X, int ldx,
                       const int32_t* bounds, int n_experts, float* Y, int ldy, void* stream) {
    cudaStream_t st = (cudaStream_t) stream;
    Args a{};
    a.t = tabs(st);
    a.W = (const uint8_t*) W;
    a.X = (const uint4*) X;
    a.Y = Y;
    a.expert_bytes = expert_bytes;
    a.row_bytes = row_bytes;
    a.ldx_u = ldx / 8;
    a.ldy = ldy;
    a.N = n_out;
    a.K = K;
    a.n = n_experts;
    int blocks = 0;
    for (int e = 0; e < n_experts; ++e) {
        const int T = bounds[e + 1] - bounds[e];
        a.r0[e] = bounds[e];
        a.rows[e] = T;
        a.first[e] = blocks;
        a.tiles[e] = std::max(1, (T + k4TB - 1) / k4TB);
        if (T > 0) blocks += a.tiles[e] * ((n_out + k4NB - 1) / k4NB);
    }
    a.first[n_experts] = blocks;
    if (blocks == 0) return true;
    constexpr std::size_t base = (std::size_t(k4NB) * k4KU + std::size_t(k4TB) * k4KU) * 16;
    if (rp == 1) gemm4_kernel_rp21<1><<<blocks, kThreads, base + (k4NB * 7 + TabU<21>::n) * 16, st>>>(a);
    else gemm4_kernel_rp21<2><<<blocks, kThreads, base + (k4NB * 8 + TabU<21>::n) * 16, st>>>(a);
    return cudaGetLastError() == cudaSuccess;
}

// I030: profile the prompt-path hc down/up GEMMs: exact shapes, f16 inputs/outputs, CUBLAS_COMPUTE_16F.
// Sweeps cuBLAS algorithms and the current (OP_T) versus a packed (OP_N) A layout. Bitwise parity is against
// the same layout's CUBLAS_GEMM_DEFAULT_TENSOR_OP run.
#include <cublas_v2.h>
#include <cuda_fp16.h>
#include <cuda_runtime.h>

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#define CK(x) do { cublasStatus_t st_ = (x); if (st_ != CUBLAS_STATUS_SUCCESS) { \
    std::fprintf(stderr, "cublas status %d at line %d\n", (int) st_, __LINE__); std::exit(1); } } while (0)
#define CE(x) do { cudaError_t e_ = (x); if (e_ != cudaSuccess) { \
    std::fprintf(stderr, "cuda error %s at line %d\n", cudaGetErrorString(e_), __LINE__); std::exit(1); } } while (0)

constexpr int LR = 320, D = 10240;

static const char* algo_name(int a) {
    static char buf[32];
    switch (a) {
        case CUBLAS_GEMM_DEFAULT: return "default(-1)";
        case CUBLAS_GEMM_DEFAULT_TENSOR_OP: return "default_tensor(99)";
        case CUBLAS_GEMM_ALGO0_TENSOR_OP: return "algo0_tensor(100)";
        case CUBLAS_GEMM_ALGO1_TENSOR_OP: return "algo1_tensor(101)";
        case CUBLAS_GEMM_ALGO2_TENSOR_OP: return "algo2_tensor(102)";
        case CUBLAS_GEMM_ALGO3_TENSOR_OP: return "algo3_tensor(103)";
        case CUBLAS_GEMM_ALGO4_TENSOR_OP: return "algo4_tensor(104)";
        case CUBLAS_GEMM_ALGO5_TENSOR_OP: return "algo5_tensor(105)";
        case CUBLAS_GEMM_ALGO6_TENSOR_OP: return "algo6_tensor(106)";
        case CUBLAS_GEMM_ALGO7_TENSOR_OP: return "algo7_tensor(107)";
        case CUBLAS_GEMM_ALGO8_TENSOR_OP: return "algo8_tensor(108)";
        case CUBLAS_GEMM_ALGO9_TENSOR_OP: return "algo9_tensor(109)";
        case CUBLAS_GEMM_ALGO10_TENSOR_OP: return "algo10_tensor(110)";
        case CUBLAS_GEMM_ALGO11_TENSOR_OP: return "algo11_tensor(111)";
        case CUBLAS_GEMM_ALGO12_TENSOR_OP: return "algo12_tensor(112)";
        case CUBLAS_GEMM_ALGO13_TENSOR_OP: return "algo13_tensor(113)";
        case CUBLAS_GEMM_ALGO14_TENSOR_OP: return "algo14_tensor(114)";
        case CUBLAS_GEMM_ALGO15_TENSOR_OP: return "algo15_tensor(115)";
    }
    std::snprintf(buf, sizeof(buf), "algo%d", a);
    return buf;
}

__global__ void fill_h(__half* p, size_t n, int seed) {
    for (size_t i = blockIdx.x * (size_t) blockDim.x + threadIdx.x; i < n; i += (size_t) gridDim.x * blockDim.x) {
        const float x = sinf((float) ((i + (size_t) seed * 131) % 10007) * 0.0013f) * 0.08f;
        p[i] = __float2half_rn(x);
    }
}

struct Shape {
    const char* name;
    int m, n, k;
    int lda_t, lda_n;
    int ldb, ldc;
    int a_elems, b_elems, c_elems;
};

static int run_one(cublasHandle_t h, const Shape& s, int C, bool op_t, int algo, __half* A, __half* B, __half* Cout,
                   std::vector<__half>& host, bool compare, const std::vector<__half>* base, float* max_diff, int* bits) {
    const __half one = __float2half_rn(1.0f), zero = __float2half_rn(0.0f);
    const cublasOperation_t ta = op_t ? CUBLAS_OP_T : CUBLAS_OP_N;
    const int lda = op_t ? s.lda_t : s.lda_n;
    const cublasStatus_t st = cublasGemmEx(h, ta, CUBLAS_OP_N, s.m, C, s.k, &one, A, CUDA_R_16F, lda, B, CUDA_R_16F,
                                           s.ldb, &zero, Cout, CUDA_R_16F, s.ldc, CUBLAS_COMPUTE_16F, (cublasGemmAlgo_t) algo);
    if (st != CUBLAS_STATUS_SUCCESS) return (int) st;
    if (compare) {
        CE(cudaMemcpy(host.data(), Cout, (size_t) s.c_elems * sizeof(__half), cudaMemcpyDeviceToHost));
        *bits = std::memcmp(host.data(), base->data(), (size_t) s.c_elems * sizeof(__half)) == 0;
        float md = 0.f;
        for (int i = 0; i < s.c_elems; ++i) {
            const float d = std::fabs(__half2float(host[(size_t) i]) - __half2float((*base)[(size_t) i]));
            if (d > md) md = d;
        }
        *max_diff = md;
    }
    return 0;
}

static void bench(cublasHandle_t h, const Shape& s, int C, bool op_t, __half* A, __half* B, __half* Cout,
                  const std::vector<int>& algos, std::vector<__half>& base, int seeds) {
    const int lda = op_t ? s.lda_t : s.lda_n;
    const int a_elems = s.a_elems;
    const int b_elems = s.b_elems;
    const int c_elems = s.c_elems;
    fill_h<<<256, 256>>>(A, (size_t) a_elems, seeds);
    fill_h<<<256, 256>>>(B, (size_t) b_elems, seeds + 1000);
    CE(cudaDeviceSynchronize());
    std::vector<__half> host((size_t) c_elems);
    base.resize((size_t) c_elems);
    // baseline: default tensor op
    int rc = run_one(h, s, C, op_t, CUBLAS_GEMM_DEFAULT_TENSOR_OP, A, B, Cout, host, false, nullptr, nullptr, nullptr);
    if (rc) { std::fprintf(stderr, "baseline failed %d\n", rc); std::exit(1); }
    CE(cudaMemcpy(base.data(), Cout, (size_t) c_elems * sizeof(__half), cudaMemcpyDeviceToHost));
    const double flops = 2.0 * s.m * (double) C * s.k;
    for (int algo : algos) {
        // warm-up
        rc = run_one(h, s, C, op_t, algo, A, B, Cout, host, false, nullptr, nullptr, nullptr);
        if (rc) { std::printf("%s,%s,%d,%d,%s,%d,nan,nan,0,nan\n", s.name, op_t ? "opT" : "opN", C, algo, algo_name(algo), rc); continue; }
        CE(cudaDeviceSynchronize());
        cudaEvent_t e0, e1;
        CE(cudaEventCreate(&e0)); CE(cudaEventCreate(&e1));
        CE(cudaEventRecord(e0));
        const int iters = 20;
        for (int i = 0; i < iters; ++i) {
            rc = run_one(h, s, C, op_t, algo, A, B, Cout, host, false, nullptr, nullptr, nullptr);
            if (rc) break;
        }
        CE(cudaEventRecord(e1));
        CE(cudaEventSynchronize(e1));
        float ms = 0.f;
        CE(cudaEventElapsedTime(&ms, e0, e1));
        ms /= iters;
        CE(cudaEventDestroy(e0)); CE(cudaEventDestroy(e1));
        if (rc) { std::printf("%s,%s,%d,%d,%s,%d,nan,nan,0,nan\n", s.name, op_t ? "opT" : "opN", C, algo, algo_name(algo), rc); continue; }
        float max_diff = 0.f;
        int bits = 0;
        run_one(h, s, C, op_t, algo, A, B, Cout, host, true, &base, &max_diff, &bits);
        std::printf("%s,%s,%d,%d,%s,0,%.4f,%.2f,%d,%.6g\n", s.name, op_t ? "opT" : "opN", C, algo, algo_name(algo), ms,
                    flops / (ms * 1e9), bits, max_diff);
        std::fflush(stdout);
    }
}

int main(int argc, char** argv) {
    std::printf("shape,layout,C,algo,algo_name,status,ms,tflops,bitwise,max_abs\n");
    const int Cs[2] = {2048, 4096};
    std::vector<int> algos;
    algos.push_back(CUBLAS_GEMM_DEFAULT);
    for (int a = 0; a <= 23; ++a) algos.push_back(a);
    algos.push_back(CUBLAS_GEMM_DEFAULT_TENSOR_OP);
    for (int a = 100; a <= 115; ++a) algos.push_back(a);

    cublasHandle_t h;
    CK(cublasCreate(&h));
    CK(cublasSetMathMode(h, CUBLAS_TENSOR_OP_MATH));

    // down: W [LR][D] row-major, X [C][D] row-major, Y [LR][C] row-major
    Shape down{"down", LR, 0, D, D, LR, D, LR, LR * D, 0, 0};
    // up: W [D][LR] row-major, L [C][LR] row-major, Y [D][C] row-major
    Shape up{"up", D, 0, LR, LR, D, LR, D, D * LR, 0, 0};

    for (int C : Cs) {
        for (int which = 0; which < 2; ++which) {
            Shape s = which == 0 ? down : up;
            s.n = C;
            s.b_elems = s.k * C;
            s.c_elems = s.m * C;
            for (int op_t = 0; op_t < 2; ++op_t) {
                __half *A = nullptr, *B = nullptr, *Y = nullptr;
                CE(cudaMalloc((void**) &A, (size_t) s.a_elems * sizeof(__half)));
                CE(cudaMalloc((void**) &B, (size_t) s.b_elems * sizeof(__half)));
                CE(cudaMalloc((void**) &Y, (size_t) s.c_elems * sizeof(__half)));
                std::vector<__half> base;
                bench(h, s, C, op_t != 0, A, B, Y, algos, base, which * 17 + C);
                CE(cudaFree(A)); CE(cudaFree(B)); CE(cudaFree(Y));
            }
        }
    }
    CK(cublasDestroy(h));
    return 0;
}

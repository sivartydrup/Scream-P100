// I030 cross-C parity: the engine's split hc read computes half a chunk (C=2048) and must match the whole
// chunk (C=4096) bitwise. This compares every down/up algorithm's two half outputs against the whole chunk's
// CUBLAS_GEMM_DEFAULT_TENSOR_OP output, at the exact engine shapes.
#include <cublas_v2.h>
#include <cuda_fp16.h>
#include <cuda_runtime.h>

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#define CK(x) do { cublasStatus_t st_ = (x); if (st_ != CUBLAS_STATUS_SUCCESS) { \
    std::fprintf(stderr, "cublas status %d at line %d\n", (int) st_, __LINE__); std::exit(1); } } while (0)
#define CE(x) do { cudaError_t e_ = (x); if (e_ != cudaSuccess) { \
    std::fprintf(stderr, "cuda error %s at line %d\n", cudaGetErrorString(e_), __LINE__); std::exit(1); } } while (0)

constexpr int LR = 320, D = 10240, WHOLE = 4096, HALF = 2048;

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
    for (size_t i = blockIdx.x * (size_t) blockDim.x + threadIdx.x; i < n; i += (size_t) gridDim.x * blockDim.x)
        p[i] = __float2half_rn(sinf((float) ((i + (size_t) seed * 131) % 10007) * 0.0013f) * 0.08f);
}

struct Shape {
    const char* name;
    int m, k, lda, ldb, ldc;
};

static int gemm(cublasHandle_t h, const Shape& s, int n, int algo, const __half* A, const __half* B, __half* Y) {
    const __half one = __float2half_rn(1.0f), zero = __float2half_rn(0.0f);
    return (int) cublasGemmEx(h, CUBLAS_OP_T, CUBLAS_OP_N, s.m, n, s.k, &one, A, CUDA_R_16F, s.lda, B, CUDA_R_16F, s.ldb,
                              &zero, Y, CUDA_R_16F, s.ldc, CUBLAS_COMPUTE_16F, (cublasGemmAlgo_t) algo);
}

static void run(cublasHandle_t h, const Shape& s, const std::vector<int>& algos) {
    __half *A = nullptr, *B = nullptr, *Yw = nullptr, *Yh = nullptr;
    CE(cudaMalloc((void**) &A, (size_t) s.m * s.k * sizeof(__half)));
    CE(cudaMalloc((void**) &B, (size_t) WHOLE * s.k * sizeof(__half)));
    CE(cudaMalloc((void**) &Yw, (size_t) s.m * WHOLE * sizeof(__half)));
    CE(cudaMalloc((void**) &Yh, (size_t) s.m * HALF * sizeof(__half)));
    fill_h<<<256, 256>>>(A, (size_t) s.m * s.k, 7);
    fill_h<<<256, 256>>>(B, (size_t) WHOLE * s.k, 17);
    CE(cudaDeviceSynchronize());

    int rc = gemm(h, s, WHOLE, CUBLAS_GEMM_DEFAULT_TENSOR_OP, A, B, Yw);
    if (rc) { std::fprintf(stderr, "whole baseline failed %d\n", rc); std::exit(1); }
    std::vector<__half> whole((size_t) s.m * WHOLE), half((size_t) s.m * HALF);
    CE(cudaMemcpy(whole.data(), Yw, whole.size() * sizeof(__half), cudaMemcpyDeviceToHost));

    std::printf("shape,algo,algo_name,status,cross_bitwise,cross_max_abs,ms_half,tflops_half\n");
    const double flops = 2.0 * s.m * HALF * s.k;
    for (int algo : algos) {
        int bits = 1;
        double md = 0.0;
        bool ok = true;
        for (int hh = 0; hh < 2 && ok; ++hh) {
            const __half* Bh = B + (size_t) hh * HALF * s.k;
            rc = gemm(h, s, HALF, algo, A, Bh, Yh);
            if (rc) { ok = false; break; }
            CE(cudaMemcpy(half.data(), Yh, half.size() * sizeof(__half), cudaMemcpyDeviceToHost));
            for (int j = 0; j < HALF; ++j)
                for (int i = 0; i < s.m; ++i) {
                    const __half x = half[(size_t) j * s.ldc + i];
                    const __half y = whole[(size_t) (hh * HALF + j) * s.ldc + i];
                    if (std::memcmp(&x, &y, sizeof(__half)) != 0) bits = 0;
                    const double d = std::fabs((double) __half2float(x) - (double) __half2float(y));
                    if (d > md) md = d;
                }
        }
        if (!ok) { std::printf("%s,%d,%s,%d,0,nan,nan,nan\n", s.name, algo, algo_name(algo), rc); continue; }
        // time the half GEMM (first half)
        cudaEvent_t e0, e1;
        CE(cudaEventCreate(&e0)); CE(cudaEventCreate(&e1));
        CE(cudaEventRecord(e0));
        for (int i = 0; i < 20; ++i) {
            rc = gemm(h, s, HALF, algo, A, B, Yh);
            if (rc) break;
        }
        CE(cudaEventRecord(e1)); CE(cudaEventSynchronize(e1));
        float ms = 0.f;
        CE(cudaEventElapsedTime(&ms, e0, e1));
        ms /= 20.f;
        CE(cudaEventDestroy(e0)); CE(cudaEventDestroy(e1));
        if (rc) { std::printf("%s,%d,%s,%d,0,nan,nan,nan\n", s.name, algo, algo_name(algo), rc); continue; }
        std::printf("%s,%d,%s,0,%d,%.6g,%.4f,%.2f\n", s.name, algo, algo_name(algo), bits, md, ms, flops / (ms * 1e9));
        std::fflush(stdout);
    }
    CE(cudaFree(A)); CE(cudaFree(B)); CE(cudaFree(Yw)); CE(cudaFree(Yh));
}

int main() {
    std::vector<int> algos;
    for (int a = -1; a <= 23; ++a) algos.push_back(a);
    algos.push_back(CUBLAS_GEMM_DEFAULT_TENSOR_OP);
    for (int a = 100; a <= 115; ++a) algos.push_back(a);

    cublasHandle_t h;
    CK(cublasCreate(&h));
    CK(cublasSetMathMode(h, CUBLAS_TENSOR_OP_MATH));

    const Shape down{"down", LR, D, D, D, LR};
    const Shape up{"up", D, LR, LR, LR, D};
    run(h, down, algos);
    run(h, up, algos);
    CK(cublasDestroy(h));
    return 0;
}

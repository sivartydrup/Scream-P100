// I032-r01: profile the dense prompt GEMMs at their exact engine shapes (pf_dense_xh slices: PF_WH = 16 Mi halves of f16,
// slice = PF_WH / cols / 128 * 128 rows; qkvz 8192 rows -> 6528 + 1664, wq 12288 -> 6528 + 5760).
// f16 inputs and output, CUBLAS_COMPUTE_16F as pf_gemm's f16acc path. Sweeps cuBLAS algorithms per shape and C, with a
// same-C bitwise check against CUBLAS_GEMM_DEFAULT_TENSOR_OP (the engine's current algorithm).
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
    const char* tag;
    int m, k;
};

static int run_one(cublasHandle_t h, const Shape& s, int C, int algo, __half* A, __half* B, __half* Cout) {
    const __half one = __float2half_rn(1.0f), zero = __float2half_rn(0.0f);
    return (int) cublasGemmEx(h, CUBLAS_OP_T, CUBLAS_OP_N, s.m, C, s.k, &one, A, CUDA_R_16F, s.k, B, CUDA_R_16F, s.k, &zero, Cout,
                              CUDA_R_16F, s.m, CUBLAS_COMPUTE_16F, (cublasGemmAlgo_t) algo);
}

static void bench(cublasHandle_t h, const Shape& s, int C, const std::vector<int>& algos) {
    __half *A = nullptr, *B = nullptr, *Y = nullptr;
    CE(cudaMalloc((void**) &A, (size_t) s.m * s.k * sizeof(__half)));
    CE(cudaMalloc((void**) &B, (size_t) C * s.k * sizeof(__half)));
    CE(cudaMalloc((void**) &Y, (size_t) s.m * C * sizeof(__half)));
    fill_h<<<256, 256>>>(A, (size_t) s.m * s.k, s.m + C);
    fill_h<<<256, 256>>>(B, (size_t) C * s.k, s.k + C);
    CE(cudaDeviceSynchronize());
    std::vector<__half> host((size_t) s.m * C), base((size_t) s.m * C);
    int rc = run_one(h, s, C, CUBLAS_GEMM_DEFAULT_TENSOR_OP, A, B, Y);
    if (rc) { std::fprintf(stderr, "%s C=%d baseline failed %d\n", s.tag, C, rc); std::exit(1); }
    CE(cudaMemcpy(base.data(), Y, base.size() * sizeof(__half), cudaMemcpyDeviceToHost));
    const double flops = 2.0 * s.m * (double) C * s.k;
    for (int algo : algos) {
        rc = run_one(h, s, C, algo, A, B, Y);   // warm-up, also the parity run
        if (rc) {
            std::printf("%s,%d,%d,%d,%d,%s,%d,nan,nan,0,nan\n", s.tag, s.m, s.k, C, algo, algo_name(algo), rc);
            continue;
        }
        CE(cudaMemcpy(host.data(), Y, host.size() * sizeof(__half), cudaMemcpyDeviceToHost));
        const bool bits = std::memcmp(host.data(), base.data(), host.size() * sizeof(__half)) == 0;
        float md = 0.f;
        for (size_t i = 0; i < host.size(); ++i) {
            const float d = std::fabs(__half2float(host[i]) - __half2float(base[i]));
            if (d > md) md = d;
        }
        CE(cudaDeviceSynchronize());
        cudaEvent_t e0, e1;
        CE(cudaEventCreate(&e0)); CE(cudaEventCreate(&e1));
        CE(cudaEventRecord(e0));
        const int iters = 10;
        for (int i = 0; i < iters; ++i) run_one(h, s, C, algo, A, B, Y);
        CE(cudaEventRecord(e1));
        CE(cudaEventSynchronize(e1));
        float ms = 0.f;
        CE(cudaEventElapsedTime(&ms, e0, e1));
        ms /= iters;
        CE(cudaEventDestroy(e0)); CE(cudaEventDestroy(e1));
        std::printf("%s,%d,%d,%d,%d,%s,0,%.4f,%.2f,%d,%.6g\n", s.tag, s.m, s.k, C, algo, algo_name(algo), ms, flops / (ms * 1e9),
                    bits ? 1 : 0, md);
        std::fflush(stdout);
    }
    CE(cudaFree(A)); CE(cudaFree(B)); CE(cudaFree(Y));
}

int main() {
    std::printf("tag,m,k,C,algo,algo_name,status,ms,tflops,bitwise,max_abs\n");
    const Shape shapes[] = {
        {"qkvz_hi", 6528, 2560},   // qkvz 8192 rows: slice 1 (8192 -> 6528 + 1664)
        {"qkvz_lo", 1664, 2560},   // qkvz slice 2
        {"wq_hi", 6528, 2560},     // wq 12288 rows: slice 1 (12288 -> 6528 + 5760)
        {"wq_lo", 5760, 2560},     // wq slice 2
        {"out", 2560, 3072},       // out / wo_att 2560x3072, one slice
        {"wk", 512, 2560},         // wk, wv
        {"sh_gu", 640, 2560},      // shared expert gate|up
    };
    const int Cs[] = {4096, 2048, 1100};
    std::vector<int> algos;
    algos.push_back(CUBLAS_GEMM_DEFAULT);
    for (int a = 0; a <= 23; ++a) algos.push_back(a);
    algos.push_back(CUBLAS_GEMM_DEFAULT_TENSOR_OP);
    for (int a = 100; a <= 115; ++a) algos.push_back(a);

    cublasHandle_t h;
    CK(cublasCreate(&h));
    CK(cublasSetMathMode(h, CUBLAS_TENSOR_OP_MATH));
    for (int C : Cs)
        for (const Shape& s : shapes) bench(h, s, C, algos);
    CK(cublasDestroy(h));
    return 0;
}

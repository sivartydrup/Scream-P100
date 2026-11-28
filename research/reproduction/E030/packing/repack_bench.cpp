// E030: the host cost of the IQ3_S 112-byte repack: the same permutation the loader would do, over 160 experts (1.02M blocks)
#include <chrono>
#include <cstdio>
#include <cstring>
#include <vector>
#include <cstdint>
static inline void repack(const uint8_t* s, uint8_t* d) {
    std::memset(d, 0, 112);
    std::memcpy(d + 0, s + 2, 64);
    std::memcpy(d + 64, s + 74, 32);
    std::memcpy(d + 96, s + 66, 8);
    std::memcpy(d + 104, s + 106, 4);
    std::memcpy(d + 108, s + 0, 2);
}
int main() {
    const size_t blocks = 1024000;   // 160 experts x 640 rows x 10 blocks (the microbench buffer)
    std::vector<uint8_t> src(blocks * 110), dst(blocks * 112);
    for (size_t i = 0; i < src.size(); ++i) src[i] = uint8_t(i * 31 + 7);
    for (int rep = 0; rep < 3; ++rep) {
        auto t0 = std::chrono::steady_clock::now();
        for (size_t b = 0; b < blocks; ++b) repack(&src[b * 110], &dst[b * 112]);
        auto t1 = std::chrono::steady_clock::now();
        double s = std::chrono::duration<double>(t1 - t0).count();
        std::printf("repack %zu blocks: %.3f s, %.2f GB/s read, %.2f GB/s written\n", blocks, s, blocks * 110 / s / 1e9, blocks * 112 / s / 1e9);
    }
    return 0;
}

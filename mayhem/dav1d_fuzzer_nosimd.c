// The upstream decode harness (tests/libfuzzer/dav1d_fuzzer.c, IVF input) with the CPU feature mask set to 0,
// so the portable C DSP code runs instead of the hand-written assembly (the OSS-Fuzz "nosimd" variant).
// Upstream's own LLVMFuzzerInitialize only parses a --cpumask argument; we rename it and install the mask.
#define LLVMFuzzerInitialize dav1d_upstream_fuzzer_init
#include "../tests/libfuzzer/dav1d_fuzzer.c"
#undef LLVMFuzzerInitialize

int LLVMFuzzerInitialize(int *argc, char ***argv) {
    (void) argc; (void) argv;
    dav1d_set_cpu_flags_mask(0); // set once at start-up, never changed by an input
    return 0;
}

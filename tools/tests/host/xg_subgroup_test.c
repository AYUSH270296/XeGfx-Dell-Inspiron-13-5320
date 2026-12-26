// plugin/xg_subgroup.h. With file names: says for each .spv whether it needs a SIMD width.
#include "xg_subgroup.h"
#include <stdio.h>
#include <stdlib.h>
static int bad, ran; static uint32_t m[256]; static size_t n;
#define CHECK(c, what) do { ran++; if (!(c)) { bad++; printf("FAIL %s\n", what); } } while (0)
static void I(uint32_t op, size_t k, const uint32_t *a) { m[n++] = (uint32_t)(k + 1) << 16 | op; for (size_t i = 0; i < k; i++) m[n++] = a[i]; }
#define OP(op, ...) I(op, sizeof((uint32_t[]){__VA_ARGS__}) / 4, (uint32_t[]){__VA_ARGS__})
static void start(void) { n = 0; m[n++] = 0x07230203; m[n++] = 0x10600; m[n++] = 0; m[n++] = 90; m[n++] = 0; OP(17, 1); OP(17, 61); }
static int need(void) { return xg_spirv_needs_width(m, n * 4); }
int main(int c, char **v)
{
    for (int i = 1; i < c; i++) {
        FILE *f = fopen(v[i], "rb"); if (!f) { perror(v[i]); return 2; }
        static uint32_t b[1 << 20]; size_t k = fread(b, 1, sizeof b, f); fclose(f);
        if (k > 16 && b[k / 4 - 4] == 0x31464356u) k -= 16;   // the footer of a cache entry (nvmtl_cache_file.h)
        printf("%s: needs a width %d, cooperative matrix %d\n", v[i], xg_spirv_needs_width(b, k), xg_spirv_declares(b, k, 6022));
    }
    start(); OP(14, 0, 1); OP(128, 1, 2, 3, 3); CHECK(!need(), "the capability alone changes nothing");
    start(); OP(14, 0, 1); OP(71, 9, 11, 28); CHECK(!need(), "GlobalInvocationId is not of the SIMD group");
    start(); OP(14, 0, 1); OP(71, 9, 33, 36); CHECK(!need(), "binding 36 is not builtin 36");
    for (uint32_t b = 36; b <= 41; b++) { start(); OP(14, 0, 1); OP(71, 9, 11, b); CHECK(need(), "a builtin of the SIMD group"); }
    start(); OP(14, 0, 1); OP(71, 9, 11, 4416); CHECK(need(), "a mask of the SIMD group");
    start(); OP(14, 0, 1); OP(72, 9, 0, 11, 41); CHECK(need(), "the builtin as a struct member");
    const uint32_t ops[] = { 333, 334, 337, 342, 345, 349, 350, 364, 4421, 4432 };
    for (size_t i = 0; i < sizeof ops / 4; i++) { start(); OP(14, 0, 1); OP(ops[i], 1, 2, 3, 0, 4); CHECK(need(), "an operation over the SIMD group"); }
    start(); OP(14, 0, 1); OP(365, 1, 2, 3, 4, 5); OP(366, 1, 2, 3, 4, 5); CHECK(!need(), "quads are 4 threads at any width");
    start(); OP(14, 0, 1); OP(349, 1, 2, 3, 0, 4); const size_t whole = n;
    for (size_t k = 0; k < whole; k++) CHECK(!xg_spirv_needs_width(m, k * 4) || k == whole, "cut short");
    for (size_t k = 5; k < whole; k++) { const uint32_t keep = m[k]; m[k] = 0xffffffffu; (void)need(); m[k] = 0; (void)need(); m[k] = keep; }   // no read past the end
    CHECK(!xg_spirv_needs_width(NULL, 64) && !xg_spirv_needs_width(m, whole * 4 - 1), "no module, or not whole words");
    // the capability of the cooperative matrices, and where it is looked for
    start(); OP(17, 6022); OP(14, 0, 1); CHECK(xg_spirv_declares(m, n * 4, 6022) && !xg_spirv_declares(m, n * 4, 6021), "a declared capability");
    start(); OP(14, 0, 1); OP(17, 6022); CHECK(!xg_spirv_declares(m, n * 4, 6022), "after the capabilities end nothing is one");
    start(); OP(17, 6022); OP(14, 0, 1);
    // a cache entry of a half 8x8 product, read with the switch the other way
    CHECK(xg_spirv_other_width(m, n * 4, 1) && !xg_spirv_other_width(m, n * 4, 0), "cooperative matrices: only without groups of 32");
    start(); OP(17, 9); OP(17, 65); OP(14, 0, 1); CHECK(!xg_spirv_other_width(m, n * 4, 1) && xg_spirv_other_width(m, n * 4, 0), "half and shuffles: only with groups of 32");
    start(); OP(17, 65); OP(14, 0, 1); CHECK(!xg_spirv_other_width(m, n * 4, 1) && !xg_spirv_other_width(m, n * 4, 0), "shuffles of floats serve both");
    start(); OP(17, 9); OP(14, 0, 1); CHECK(!xg_spirv_other_width(m, n * 4, 1) && !xg_spirv_other_width(m, n * 4, 0), "half alone serves both");
    start(); OP(17, 6022); OP(14, 0, 1);
    { static uint32_t e[300]; e[0] = 0x31435053u; e[1] = 40; memcpy(e + 12, m, n * 4); CHECK(xg_spirv_declares(e, 48 + n * 4, 6022), "inside a SPC1 entry");
      e[1] = 0xfffffff0u; CHECK(!xg_spirv_declares(e, 48 + n * 4, 6022), "a SPC1 table longer than the entry");
      uint32_t j[2] = { 0x7b7b7b7b, 1 }; CHECK(!xg_spirv_declares(j, 8, 6022), "a reflection record"); }
    printf("xg_subgroup: %d checks, %d failed\n", ran, bad); return bad != 0;
}

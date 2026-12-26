// <wtl> SIMD groups of 32 on Intel (issue 19). Host-independent: tools/tests/test_xg_subgroup.sh.
//
// Metal code is told a SIMD group has 32 threads and the translator's lowering of simdgroup_float8x8 counts on it, but Mesa
// picks 8, 16 or 32 for a compute shader by itself and prefers 16 on Gfx12. simd_sum(1) answered 16 and a product of two
// 8x8 matrices was wrong in every element. A kernel whose result can depend on the width asks for 32; the others keep
// Mesa's choice, so they cost what they did.
#ifndef XG_SUBGROUP_H
#define XG_SUBGROUP_H
#include <stddef.h>
#include <stdint.h>
#include <string.h>

// The module inside a cache entry: at the start, or after the table of a 'SPC1' entry (nvmtl_fc_spec_module). NULL: not one.
static inline const uint32_t *xg_spirv_words(const void *p, size_t n, size_t *words)
{
    const uint8_t *b = (const uint8_t *)p; uint32_t head[2];
    if (!b || n < 20) return NULL;
    memcpy(head, b, 8);
    if (head[0] == 0x31435053u) {
        if (head[1] > n - 8 || n - 8 - head[1] < 20) return NULL;
        b += 8 + head[1]; n -= 8 + (size_t)head[1]; memcpy(head, b, 4);
    }
    if (head[0] != 0x07230203u || n % 4 || (uintptr_t)b % 4) return NULL;
    *words = n / 4; return (const uint32_t *)b;
}
// 1 when the module declares capability `cap`. The capabilities come first, so this stops at the first other instruction.
static inline int xg_spirv_declares(const void *p, size_t n, uint32_t cap)
{
    size_t nw = 0; const uint32_t *w = xg_spirv_words(p, n, &nw);
    if (!w) return 0;
    for (size_t i = 5; i < nw; ) {
        const uint32_t count = w[i] >> 16, op = w[i] & 0xffffu;
        if (!count || count > nw - i || op != 17) return 0;
        if (count == 2 && w[i + 1] == cap) return 1;
        i += count;
    }
    return 0;
}
// 1 when a cached module may be the other form of a simdgroup_half8x8 product: with groups of 32 the form with cooperative matrices, which
// Gfx12 refuses; without them the one with shuffles, right for 32 threads only. Both forms share a cache name. The second question also
// says yes to a kernel that uses half and simd_shuffle by itself: it is translated again, with the same result.
static inline int xg_spirv_other_width(const void *p, size_t n, int simd32)
{
    return simd32 ? xg_spirv_declares(p, n, 6022) : xg_spirv_declares(p, n, 65) && xg_spirv_declares(p, n, 9);
}
static inline int xg_builtin_of_subgroup(uint32_t b) { return (b >= 36 && b <= 41) || (b >= 4416 && b <= 4420); }   // size, count, ids, masks
// Operations over the whole group. The quad ones (365, 366) are not here: a quad is 4 threads at any width.
static inline int xg_op_of_subgroup(uint32_t op) { return (op >= 333 && op <= 364) || op == 4421 || op == 4422 || (op >= 4428 && op <= 4432); }
// 1 when what the module computes can depend on how many threads a SIMD group has. A module cut short answers 0: it is refused elsewhere.
static inline int xg_spirv_needs_width(const void *p, size_t n)
{
    size_t nw = 0; const uint32_t *w = xg_spirv_words(p, n, &nw); int hit = 0;
    if (!w) return 0;
    for (size_t i = 5; i < nw; ) {
        const uint32_t count = w[i] >> 16, op = w[i] & 0xffffu;
        if (!count || count > nw - i) return 0;
        if (xg_op_of_subgroup(op) || (op == 71 && count >= 4 && w[i + 2] == 11 && xg_builtin_of_subgroup(w[i + 3])) ||
            (op == 72 && count >= 5 && w[i + 3] == 11 && xg_builtin_of_subgroup(w[i + 4]))) hit = 1;
        i += count;
    }
    return hit;
}
#endif

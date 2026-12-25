// The panel's lowest usable brightness from the firmware's video BIOS table, 0-255, or -1 when the table does not say.
// Plain C on a copied buffer, so it also builds and runs on the host. Layout and rules as i915's intel_bios.c
// (block 40 names the panel, block 43 describes its backlight; the minimum moved to 16 bit fields in version 234).
#pragma once
#include <stdint.h>
#include <stddef.h>
static inline uint32_t xifbLe(const uint8_t *p, int n) { uint32_t v = 0; while (n--) v = v << 8 | p[n]; return v; }
// the table's version, 0 without one; its blocks 40 and 43 with their sizes, 0 for one that is missing
static inline uint32_t xifbVbtFind(const uint8_t *v, size_t n, const uint8_t *&b40, size_t &n40, const uint8_t *&b43, size_t &n43)
{
    b40 = b43 = nullptr; n40 = n43 = 0;
    if (n < 0x30 || v[0] != '$' || v[1] != 'V' || v[2] != 'B' || v[3] != 'T') return 0;
    const size_t bdb = xifbLe(v + 0x1c, 4);
    if (bdb > n || n - bdb < 22) return 0;
    size_t end = bdb + xifbLe(v + bdb + 20, 2); if (end > n) end = n;
    for (size_t o = bdb + xifbLe(v + bdb + 18, 2); o + 3 <= end;) {
        const size_t sz = xifbLe(v + o + 1, 2);
        if (!v[o] || o + 3 + sz > end) break;
        if (v[o] == 40 && !b40) { b40 = v + o + 3; n40 = sz; }
        if (v[o] == 43 && !b43) { b43 = v + o + 3; n43 = sz; }
        o += 3 + sz;
    }
    return xifbLe(v + bdb + 16, 2);
}
// how long, in ms, a panel dimmed over AUX needs from being told who drives it to its registers being good: block 43, in units
// of 10 us from version 239 on, 30 ms before that or without a table (i915's hdr_dpcd_refresh_timeout)
static inline uint32_t xifbVbtAuxWait(const uint8_t *v, size_t n)
{
    const uint8_t *b40, *b43; size_t n40, n43; const uint32_t ver = xifbVbtFind(v, n, b40, n40, b43, n43);
    const size_t at = 1 + 16 * 6 + 16 + 16 + 16 * 4 + 16 * 4 + 16;
    if (ver < 239 || !n40 || b40[0] > 15 || n43 < at + (b40[0] + 1u) * 2) return 30;
    return (xifbLe(b43 + at + b40[0] * 2u, 2) + 99) / 100;
}
static inline int xifbVbtMinBrightness(const uint8_t *v, size_t n)
{
    const uint8_t *b40, *b43; size_t n40, n43; const uint32_t ver = xifbVbtFind(v, n, b40, n40, b43, n43);
    if (!n40 || !n43 || b40[0] > 15 || b43[0] != 6 || n43 < 1 + 16 * 6) return -1;
    const size_t p = b40[0];
    const uint8_t *e = b43 + 1 + p * 6;
    if ((e[0] & 3) != 2) return -1;                              // not a PWM backlight
    if (ver < 234) return e[3];
    const size_t lv = 1 + 16 * 6 + 16 + 16, mn = lv + 16 * 4, bits = mn + 16 * 4;
    if (n43 < mn + (p + 1) * 4 || (ver >= 236 && n43 < bits + p + 1)) return -1;
    uint32_t m = xifbLe(b43 + mn + p * 4, 2);
    if (ver >= 236 ? b43[bits + p] == 16 : xifbLe(b43 + lv + p * 4, 2) > 255) m /= 255;
    return m > 255 ? 255 : (int)m;
}

// Backlight of a panel that takes its level over the eDP AUX channel instead of a PWM (most OLED ones). Two ways, as in i915
// (intel_dp_aux_backlight.c, drm_dp_helper.c): Intel's own, in nits (DPCD 0x340), and VESA's (0x701, 0x702, 0x720). Many panels claim
// both and only obey Intel's, so that one goes first. Worked out and first written for XeGfx by @itspavankumar on a Samsung OLED (issue 13).
// No register access of its own: A gives rd(address, byte), wr(address, bytes, count 1-4) and ms(wait), so a test can stand in for the panel.
#ifndef XIFB_AUXBL_H
#define XIFB_AUXBL_H
#include <stdint.h>

// Highest full-screen luminance in the EDID's HDR static metadata (CTA-861: 50 * 2^(code/32) nits), 0 without one. The frame average goes
// before the peak: above it the Samsung panel dims by itself.
static inline uint32_t xifbEdidNits(const uint8_t *e, int len)
{
    static const uint8_t frac[32] = { 0, 1, 2, 3, 5, 6, 7, 8, 9, 11, 12, 13, 15, 16, 18, 19, 21, 22, 24, 25, 27, 29, 31, 32, 34, 36, 38, 40, 42, 44, 46, 48 };
    for (int b = 128; b + 128 <= len; b += 128) {
        const uint8_t *x = e + b; if (x[0] != 2 || x[2] < 4 || x[2] > 127) continue;
        for (int i = 4; i < x[2]; i += 1 + (x[i] & 31)) {
            const int n = x[i] & 31; if (i + 1 + n > x[2]) break;
            if (x[i] >> 5 != 7 || n < 4 || x[i + 1] != 6) continue;
            const uint8_t cv = n >= 5 && x[i + 5] ? x[i + 5] : x[i + 4]; if (!cv) return 0;
            return (50u + frac[cv & 31]) << (cv >> 5);
        }
    }
    return 0;
}

struct XifbAuxBl {
    enum { NONE, NITS, VESA };
    uint8_t kind = NONE, caps[4] = {}, vesa[3] = {};     // caps 0x340-0x343; vesa 0x701, 0x702, 0x724
    bool two = false, gate = false;                      // VESA: two level bytes; the enable bit is the panel's own
    uint32_t max = 0, min = 0, level = 0, edid = 0, sets = 0, errs = 0;
    bool old = false, noSdp = false;                     // turn it on as 0.3.0 did; take SDP_OVERRIDE_AUX (0x344 bit 7) out in any case
    uint32_t wait = 30;                                  // ms from telling the panel who we are to its registers being good (VBT)
    // for debug.xefb_aux_info: times turned on; tries after one the panel did not take; found off by a later level; given up
    uint32_t ons = 0, again = 0, late = 0, lost = 0, asked = 0, got = 0, helloMs = 0; uint8_t was = 0, now = 0, spare = 0;

    template <class A> static bool put(A &a, uint32_t r, uint32_t v) { const uint8_t b = (uint8_t)v; return a.wr(r, &b, 1); }
    // some panels only show 0x340 to a source that says it is Intel, and forget it with their power
    // The registers can show before the panel has finished with them, and what was written until then is gone: i915 gives it the
    // firmware's time (intel_dp_wait_source_oui). always: say it even where 0x340 already shows, as i915 does at every power up.
    template <class A> bool hello(A &a, bool always) {
        static const uint8_t oui[3] = { 0x00, 0xaa, 0x01 }; uint8_t v = 0; bool same = true;
        helloMs = 0;
        if (!always && a.rd(0x340, &v) && v) return true;
        for (int i = 0; i < 3; i++) same &= a.rd(0x300 + i, &v) && v == oui[i];
        if (!same) {
            if (!a.wr(0x300, oui, 3)) for (int i = 0; i < 3; i++) put(a, 0x300 + i, oui[i]);
            if (!old) { a.ms(wait); helloMs = wait; }
        }
        for (int i = 0; i < 20; i++) { if (a.rd(0x340, &v) && v) return true; a.ms(10); helloMs += 10; }
        return false;
    }
    // reads only, but for the hello; true when the panel takes its level this way. The level starts as the panel has it
    template <class A> bool probe(A &a, const uint8_t *e, int elen) {
        kind = NONE; edid = xifbEdidNits(e, elen);
        bool nits = false;
        if (hello(a, false)) {
            for (int i = 0; i < 4; i++) { caps[i] = 0; a.rd(0x340 + i, &caps[i]); }
            nits = caps[0] && (caps[1] & 0x10) && (caps[2] & 0x01);
        }
        for (int i = 0; i < 3; i++) { static const uint16_t r[3] = { 0x701, 0x702, 0x724 }; vesa[i] = 0; if (!a.rd(r[i], &vesa[i])) vesa[i] = 0; }
        uint8_t c = 0, lo = 0, hi = 0;
        // without the EDID's range nits are a guess: only when VESA's way is not there either
        if (nits && (edid || !(vesa[1] & 2))) {
            kind = NITS; max = edid >= 100 && edid <= 2000 ? edid : 400; min = 10; level = max < 250 ? max : 250;
            if (a.rd(0x344, &c) && (c & 0x10) && a.rd(0x354, &lo) && a.rd(0x355, &hi) && (hi << 8 | lo)) level = (uint32_t)(hi << 8 | lo);
        } else if (vesa[1] & 2) {                                      // 0x702 bit 1: level over AUX; bit 2: it has two bytes
            const unsigned bits = vesa[2] & 31; two = vesa[1] & 4; gate = vesa[0] & 4;
            kind = VESA; max = !two ? 255 : bits >= 8 && bits <= 16 ? (1u << bits) - 1 : 65535; min = max * 13 / 255; level = max;
            if (a.rd(0x721, &c) && (c & 3) == 2 && a.rd(0x722, &hi) && (!two || a.rd(0x723, &lo)) && (hi | lo)) level = two ? (uint32_t)(hi << 8 | lo) : hi;
        }
        if (level > max) level = max;
        return kind != NONE;
    }
    // the panel must have power and the channel must be awake for these three
    template <class A> bool set(A &a, uint32_t v) {
        if (v > max) v = max;
        bool ok;
        if (kind == NITS) ok = nits(a, v);
        else if (kind == VESA) {
            const uint8_t b[2] = { (uint8_t)(two ? v >> 8 : v), (uint8_t)v };
            ok = a.wr(0x722, b, two ? 2 : 1) || (two && a.wr(0x722, b, 1) && a.wr(0x723, b + 1, 1));
            if (gate && !v != !level) ok &= lamp(a, v);
        } else return false;
        level = v; sets++; if (!ok) errs++;
        // after a wake macOS sends the level many times: the moment to notice that the panel has gone back to not listening
        uint8_t c = 0;
        if (kind == NITS && !old && v && spare && a.rd(0x344, &c) && !(c & 0x10)) { spare--; late++; ok = light(a, v); }
        return ok;
    }
    template <class A> static bool nits(A &a, uint32_t v) {
        const uint8_t b[4] = { (uint8_t)v, (uint8_t)(v >> 8), 0, 0 };            // then the delay and the steps: at once
        return a.wr(0x354, b, 4) || (a.wr(0x354, b, 1) && a.wr(0x355, b + 1, 1));
    }
    // the level read back; this panel was seen answering one nit less than it was told, so near enough is enough
    template <class A> bool took(A &a, uint32_t v) {
        uint8_t lo = 0, hi = 0; now = 0; got = 0;
        if (!a.rd(0x344, &now) || !a.rd(0x354, &lo) || !a.rd(0x355, &hi)) return false;
        got = (uint32_t)(hi << 8 | lo);
        return (now & 0x10) && (got > v ? got - v : v - got) <= 2 + v / 16;
    }
    // Intel's way, in i915's order (intel_dp_aux_hdr_enable_backlight): the wait, the level, then 0x344. i915 trusts the panel from
    // there; here it is asked, and told again up to three times.
    template <class A> bool light(A &a, uint32_t v) {
        bool ok = false, on = false;
        asked = v;
        for (unsigned t = 0; t < 4 && !on; t++) {
            if (t) { again++; a.ms(10u << t); }
            const bool here = ok = hello(a, true);
            const uint8_t r[4] = { 0, 0, (uint8_t)max, (uint8_t)(max >> 8) }; ok &= a.wr(0x34a, r, 4);  // the range to use
            uint8_t c = 0; const bool had = a.rd(0x344, &c); was = c;
            // a panel that answers nothing at all: every try waits for some thirty timeouts, with the caller's power lock held. A
            // later level tries again as soon as it answers
            if (!here && !had) { level = v; now = 0; got = 0; break; }
            ok &= nits(a, v); level = v; sets++;
            // bit 7 lets the video signal override these registers. i915 leaves it out only on a panel that does not claim to
            // support that (0x341 bit 6), and sets it on one that does; there it stays as the panel has it
            uint8_t n = c | 0x10; if (noSdp || !(caps[1] & 0x40)) n &= 0x7f;
            if (!had || n != c) ok &= put(a, 0x344, n);
            a.ms(5); on = took(a, v);
        }
        if (!on) lost++;
        return ok && on;
    }
    // The panel has its power back and there is no picture for it yet: ours to drive, and dark. One time round and not asked, because
    // on() comes with the picture and does all of it again. Without it the panel would show what is in memory, at the lowest level.
    template <class A> bool shade(A &a) {
        if (kind != NITS || old) return on(a, 0);
        if (!hello(a, true)) return false;
        const uint8_t r[4] = { 0, 0, (uint8_t)max, (uint8_t)(max >> 8) }; bool ok = a.wr(0x34a, r, 4) && nits(a, 0);
        uint8_t c = 0; if (!a.rd(0x344, &c) || !(c & 0x10)) ok &= put(a, 0x344, c | 0x10);
        level = 0; return ok;
    }
    // everything a panel that lost its power has to be told again
    template <class A> bool on(A &a, uint32_t v) {
        bool ok = true;
        ons++; spare = 3;
        if (kind == NITS && !old) {                      // never lit below the lowest level (i915 __intel_backlight_enable)
            ok = light(a, v < min ? min : v > max ? max : v); if (!ok) errs++;
            return ok;
        }
        if (kind == NITS) {
            ok = hello(a, false);
            const uint8_t r[4] = { 0, 0, (uint8_t)max, (uint8_t)(max >> 8) }; ok &= a.wr(0x34a, r, 4);      // the range to use
            uint8_t c = 0; const bool had = a.rd(0x344, &c); if (!had || !(c & 0x10)) ok &= put(a, 0x344, c | 0x10);
        } else if (kind == VESA) ok = put(a, 0x721, 2);
        else return false;
        ok &= set(a, v);
        if (kind == VESA && gate) ok &= lamp(a, v);
        if (!ok) errs++;
        return ok;
    }
    template <class A> static bool lamp(A &a, uint32_t v) { uint8_t c = 0; a.rd(0x720, &c); return put(a, 0x720, v ? c | 1 : c & ~1); }
};
#endif

// xifb_auxbl.h against a panel made of an array: which way it picks, what it writes, and a panel that lost its power.
#include "xifb_auxbl.h"
#include "xifb_vbt.h"
#include <cstdio>
#include <cstring>
struct Sink {
    uint8_t r[0x800] = {}; bool shy = false, split = false, dead = false, lit = true; unsigned writes = 0, dark = 0, waited = 0, asked = 0;
    bool intel() const { return r[0x300] == 0 && r[0x301] == 0xaa && r[0x302] == 1; }
    bool rd(uint32_t a, uint8_t *v) { asked++; if (dead) return false; *v = shy && !intel() && a >= 0x340 && a < 0x35c ? 0 : r[a]; return true; }
    bool wr(uint32_t a, const uint8_t *b, int n) { writes++; if (!lit) dark++; if (dead || (split && n > 1)) return false; memcpy(r + a, b, n); return true; }
    void ms(unsigned n) { waited += n; }
    void off() { memset(r + 0x300, 0, 3); r[0x344] = 0; memset(r + 0x34a, 0, 14); r[0x720] = r[0x721] = r[0x722] = r[0x723] = 0; }
    unsigned nits() const { return r[0x355] << 8 | r[0x354]; }
};
// A panel with a clock, after what issue 13 shows of its Samsung one: with its power it forgets 0x300 and 0x340-0x35b; told who drives
// it, its registers show after `show` ms and are only its own from `done` ms on, when they go back to what it starts with (0x344 = 80).
struct Tcon {
    uint8_t r[0x800] = {}; uint8_t cap1 = 0x57, less = 0; unsigned t = 0, show = 5, done = 5, told = 0, drop = 0, forget = 0; bool up = false, good = false;
    char order[64] = {}; unsigned n = 0, w344 = 0;
    void off() { memset(r + 0x300, 0, 3); memset(r + 0x340, 0, 0x1c); up = good = false; told = 0; }
    void tick() {
        if (told && !up && t >= told + show) { up = true; r[0x340] = 1; r[0x341] = cap1; r[0x342] = 1; r[0x344] = 0x80; }
        if (told && !good && t >= told + done) { good = true; r[0x344] = 0x80; r[0x354] = r[0x355] = 0; }
        if (forget && t >= forget) { forget = 0; r[0x344] = 0x80; }
    }
    bool rd(uint32_t a, uint8_t *v) {
        tick(); *v = r[a];
        if ((a == 0x354 || a == 0x355) && less) { unsigned l = r[0x355] << 8 | r[0x354]; l = l > less ? l - less : 0; *v = (uint8_t)(a == 0x354 ? l : l >> 8); }
        return true;
    }
    bool wr(uint32_t a, const uint8_t *b, int c) {
        tick(); if (n < 60) order[n++] = a == 0x300 ? 'o' : a == 0x34a ? 'r' : a == 0x354 ? 'l' : a == 0x344 ? 'c' : '?';
        if (a >= 0x340 && a < 0x35c && !up) return true;             // it says yes and forgets, as the real one does
        if (a == 0x344) { w344++; if (drop) { drop--; return true; } }
        memcpy(r + a, b, c); if (a == 0x300) told = t ? t : t = 1;
        return true;
    }
    void ms(unsigned m) { while (m--) { t++; tick(); } }
    unsigned nits() const { return r[0x355] << 8 | r[0x354]; }
    bool lit() const { return (r[0x344] & 0x10) && nits(); }
};
static XifbAuxBl ready(Tcon &s, const uint8_t *e) { XifbAuxBl b; b.probe(s, e, 256); b.on(s, 250); s.off(); s.n = 0; memset(s.order, 0, sizeof s.order); s.w344 = 0; b.again = b.late = b.lost = b.ons = 0; return b; }
static int bad; static void ok(bool c, const char *w) { if (!c) { bad++; printf("FAIL: %s\n", w); } }
static void edid(uint8_t *e, int peak, int avg) { memset(e, 0, 256); e[126] = 1; uint8_t *x = e + 128; x[0] = 2; x[1] = 3; x[2] = 4 + 3 + 7; x[4] = 0x22; x[7] = 0xe6; x[8] = 6; x[9] = 5; x[10] = 1; x[11] = peak; x[12] = avg; x[13] = 0; }
int main() {
    uint8_t e[256];
    edid(e, 0x74, 0x60); ok(xifbEdidNits(e, 256) == 400, "SDC4161: 400 nits on a full screen");
    edid(e, 0x74, 0); ok(xifbEdidNits(e, 256) == 616, "no average: the peak");
    edid(e, 0, 0); ok(!xifbEdidNits(e, 256), "no codes"); ok(!xifbEdidNits(e, 128), "no extension");
    { uint8_t z[256]; memset(z, 0xff, 256); z[128] = 2; z[130] = 127; ok(!xifbEdidNits(z, 256), "garbage"); }
    edid(e, 0x74, 0x60);
    for (int split = 0; split < 2; split++) {                    // Intel's way, both claimed, hidden until the hello
        Sink s; s.shy = true; s.split = split; s.r[0x340] = 1; s.r[0x341] = 0x10; s.r[0x342] = 1; s.r[0x702] = 6; s.r[0x724] = 10; XifbAuxBl b;
        ok(b.probe(s, e, 256) && b.kind == XifbAuxBl::NITS && b.max == 400 && b.level == 250, "nits first"); if (split) continue;
        ok(b.on(s, b.level) && (s.r[0x344] & 0x10) && s.nits() == 250 && s.r[0x34c] == 0x90 && s.r[0x34d] == 1, "turned on");
        ok(b.set(s, 1000) && s.nits() == 400 && !s.r[0x356] && !s.r[0x357], "never above the range"); s.off(); s.r[0x344] = 0;
        ok(b.on(s, 123) && s.intel() && (s.r[0x344] & 0x10) && s.nits() == 123, "after the panel lost its power");
        ok(!s.r[0x722] && !s.r[0x720], "VESA's registers left alone");
    }
    { Sink s; s.split = true; s.r[0x340] = 1; s.r[0x341] = 0x10; s.r[0x342] = 1; XifbAuxBl b; b.probe(s, e, 256); ok(b.set(s, 300) && s.nits() == 300, "byte by byte when four are refused"); }
    { Sink s; s.r[0x340] = 1; s.r[0x341] = 0x10; s.r[0x342] = 1; s.r[0x344] = 0x10; s.r[0x354] = 77; XifbAuxBl b; b.probe(s, e, 256); ok(b.level == 77, "the firmware's own level kept"); }
    { Sink s; s.r[0x340] = 1; s.r[0x341] = 0x10; s.r[0x342] = 0; XifbAuxBl b; ok(!b.probe(s, e, 256), "nits only for HDR: not ours"); }
    { Sink s; s.r[0x340] = 1; s.r[0x341] = 0x10; s.r[0x342] = 1; s.r[0x702] = 2; XifbAuxBl b; ok(b.probe(s, e, 128) && b.kind == XifbAuxBl::VESA, "no range in the EDID: VESA before a guess"); s.r[0x702] = 0; ok(b.probe(s, e, 128) && b.kind == XifbAuxBl::NITS && b.max == 400, "or the guess"); }
    { Sink s; s.r[0x701] = 4; s.r[0x702] = 6; s.r[0x724] = 10; XifbAuxBl b; ok(b.probe(s, e, 256) && b.kind == XifbAuxBl::VESA && b.max == 1023 && b.level == 1023, "VESA, 10 bits");
      ok(b.on(s, 700) && s.r[0x721] == 2 && s.r[0x720] == 1 && (s.r[0x722] << 8 | s.r[0x723]) == 700, "VESA on"); ok(b.set(s, 0) && !s.r[0x720], "0 puts it out"); ok(b.set(s, 5) && s.r[0x720] == 1, "and back"); }
    { Sink s; s.r[0x702] = 2; s.r[0x724] = 12; XifbAuxBl b; ok(b.probe(s, e, 256) && b.max == 255, "one level byte"); ok(b.on(s, 200) && s.r[0x722] == 200 && !s.r[0x723] && !s.r[0x720], "no enable bit of its own"); }
    { Sink s; s.r[0x702] = 5; XifbAuxBl b; ok(!b.probe(s, e, 256), "bit 2 alone (two bytes, but no AUX level) is not enough"); }
    { Sink s; s.dead = true; XifbAuxBl b; ok(!b.probe(s, e, 256), "no answer"); ok(!b.set(s, 5) && !b.on(s, 5), "nothing without a way"); ok(s.waited <= 250, "and not for long"); }
    { Sink s; XifbAuxBl b; ok(!b.probe(s, e, 256), "an ordinary panel"); }
    // --- the way back from a sleep ---
    { Tcon s; XifbAuxBl b = ready(s, e); const unsigned t0 = s.t; ok(b.on(s, 200) && s.lit() && s.nits() == 200 && !b.again && !b.lost && b.ons == 1, "wake: lit at the first try");
      ok(!strcmp(s.order, "orlc"), "wake: who we are, the range, the level, then the control"); ok(s.t - t0 <= 40, "and in 40 ms"); s.n = 0; ok(b.on(s, 200) && !strncmp(s.order, "rl", 2) && s.n == 2, "again without a power loss: no hello, the control already right"); }
    { Tcon s; XifbAuxBl b = ready(s, e); s.done = 25; b.old = true; b.on(s, 200); s.ms(100); ok(!s.lit(), "the panel finishes 25 ms after the hello: 0.3.0's way ends dark");
      s.off(); b.old = false; ok(b.on(s, 200) && !b.again, "the new way waits"); s.ms(100); ok(s.lit() && s.nits() == 200, "and it stays lit"); }
    { Tcon s; XifbAuxBl b = ready(s, e); s.done = 33; ok(b.on(s, 200) && b.again == 1 && !b.lost, "it finishes between the writes and the check: told again"); s.ms(100); ok(s.lit(), "lit"); }
    { Tcon s; XifbAuxBl b = ready(s, e); s.done = 80; ok(b.on(s, 200) && !b.again, "it finishes after the check"); s.ms(100); ok(!s.lit(), "dark, nobody noticed yet");
      ok(b.set(s, 210) && b.late == 1 && s.lit() && s.nits() == 210, "the next level notices"); ok(b.set(s, 220) && b.late == 1 && s.nits() == 220, "once"); }
    { Tcon s; XifbAuxBl b = ready(s, e); b.wait = 90; s.done = 80; ok(b.on(s, 200) && !b.again && b.helloMs == 90, "the firmware's own time is used"); s.ms(100); ok(s.lit(), "lit"); }
    { Tcon s; XifbAuxBl b = ready(s, e); s.drop = 2; ok(b.on(s, 200) && b.again == 2 && !b.lost && s.lit(), "two writes said yes to and forgotten"); }
    { Tcon s; XifbAuxBl b = ready(s, e); s.drop = 1000; const unsigned t0 = s.t; ok(!b.on(s, 200) && b.again == 3 && b.lost == 1 && s.w344 == 4 && s.t - t0 < 250, "never takes it: four tries, then given up");
      for (int i = 0; i < 50; i++) b.set(s, 100 + i); ok(b.late == 3 && s.w344 == 16, "and three times more at later levels, not for ever"); s.drop = 0; ok(b.on(s, 90) && s.lit(), "the next wake starts afresh"); }
    { Sink s; s.r[0x340] = 1; s.r[0x341] = 0x10; s.r[0x342] = 1; XifbAuxBl b; b.probe(s, e, 256); s.off(); s.dead = true; s.asked = s.writes = s.waited = 0;
      ok(!b.on(s, 200) && b.lost == 1 && !b.again && b.level == 200, "a mute panel: one try"); ok(s.asked + s.writes <= 30 && s.waited <= 230, "no more than 30 messages and 230 ms of waiting");
      s.dead = false; ok(b.set(s, 210) && b.late == 1 && (s.r[0x344] & 0x10) && s.nits() == 210, "the first level it answers to lights it"); }
    { Tcon s; s.less = 1; XifbAuxBl b = ready(s, e); bool all = true; for (unsigned v = 10; v <= 400; v++) { s.off(); all &= b.on(s, v); } ok(all && !b.again, "it answers one nit less: not taken for a failure"); }
    { Tcon s; XifbAuxBl b = ready(s, e); ok(b.on(s, 0) && s.nits() == b.min && b.min == 10, "turned on at 0: at the lowest level, as i915"); ok(b.set(s, 0) && !s.nits() && !b.late, "0 itself still puts it out"); }
    { Tcon s; XifbAuxBl b = ready(s, e); b.on(s, 200); ok(s.r[0x344] == 0x90, "a panel that claims SDP colorimetry (this one: 57): bit 7 stays as it comes"); s.r[0x344] = 0x10; b.on(s, 200); ok(s.r[0x344] == 0x10, "either way");
      s.off(); b.noSdp = true; b.on(s, 200); ok(s.r[0x344] == 0x10, "with +4: out"); }
    { Tcon s; XifbAuxBl b = ready(s, e); const unsigned t0 = s.t; ok(b.shade(s) && !s.lit() && !s.nits() && (s.r[0x344] & 0x10) && s.t - t0 <= 40, "no picture yet: ours, dark, and quick");
      ok(b.on(s, 200) && s.lit() && s.nits() == 200 && !b.again && !b.lost, "then the picture: lit"); }
    { Tcon s; XifbAuxBl b = ready(s, e); s.done = 80; b.shade(s); s.ms(100); ok(!s.lit(), "dark, and the panel forgot it"); ok(b.on(s, 200) && s.lit(), "the picture lights it all the same"); }
    { Sink s; s.r[0x340] = 1; s.r[0x341] = 0x10; s.r[0x342] = 1; XifbAuxBl b; b.probe(s, e, 256); s.off(); s.dead = true; s.asked = s.waited = 0; ok(!b.shade(s) && s.waited <= 230 && s.asked <= 30, "a mute panel: once"); }
    { Sink s; s.r[0x702] = 2; XifbAuxBl b; b.probe(s, e, 256); ok(b.shade(s) && !s.r[0x722], "VESA: dark too"); }
    { Tcon s; s.cap1 = 0x17; XifbAuxBl b = ready(s, e); b.on(s, 200); ok(s.r[0x344] == 0x10, "one that does not claim it: out, as i915"); }
    { Tcon s; XifbAuxBl b = ready(s, e); b.on(s, 200); s.forget = s.t + 1; s.ms(5); b.old = true; b.set(s, 210); ok(!b.late && !s.lit(), "0.3.0's way does not look"); }
    { uint8_t v[600] = {}; memcpy(v, "$VBT", 4); v[0x1c] = 0x30; uint8_t *d = v + 0x30; d[16] = 250; d[18] = 22; d[20] = 22 + 3 + 2 + 3 + 305 - 256; d[21] = 1;
      uint8_t *k = d + 22; k[0] = 40; k[1] = 2; k[3] = 2; k += 5; k[0] = 43; k[1] = 305 - 256; k[2] = 1; k += 3; k[0] = 6; k[273 + 4] = 0x35; k[273 + 5] = 0x30;
      ok(xifbVbtAuxWait(v, sizeof v) == 124, "the firmware's table: 12341 x 10 us"); d[16] = 238; ok(xifbVbtAuxWait(v, sizeof v) == 30, "an older table: 30 ms"); d[16] = 250;
      bool all = true; for (size_t n = 0; n < 0x30 + 22 + 5 + 3 + 273 + 6; n++) { uint8_t *c = new uint8_t[n]; memcpy(c, v, n); all &= xifbVbtAuxWait(c, n) == 30; delete[] c; } ok(all, "a table cut anywhere: 30 ms, nothing read outside it"); }
    puts(bad ? "xifb_auxbl: FAILED" : "xifb_auxbl: ok"); return bad != 0;
}

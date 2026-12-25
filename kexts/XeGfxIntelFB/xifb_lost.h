// What a system sleep that cuts the power (ACPI S3) takes from the built-in panel's side of the display, besides the pipe:
// the set-up of port A's combo PHY, the panel power sequencer's delays and the period of the backlight's PWM. Seen on a
// display 13 laptop (issue 15): all of them came back zero and the screen stayed dark, with the link trained. Everything here
// is saved on the way down, compared on the way up and written only where it differs. A sleep that keeps the power (S0 idle,
// Deep Idle) must get no write at all: five of them on a Raptor Lake-S kept COMP_INIT, the delays and the period, so only the
// loss of one of these counts as a power cut. Another register that differs without that is left as it is. The values are the ones the firmware left, not i915's own: on a Raptor Lake-S TX_DW8
// differs from what i915 would choose, and works. Registers, fields and order are i915's, named at each step.
// H gives rd(reg) and wr(reg, value), so tools/tests/test_xifb_lost.sh can run this against a model.
#ifndef XIFB_LOST_H
#define XIFB_LOST_H
#include <stdint.h>
#define XIFB_LOST_N(a) (sizeof(a) / sizeof((a)[0]))

// i915 icl_combo_phys_init(), for PHY A. The lane registers are read from lane 0 and written to all lanes at once.
static constexpr struct { uint32_t from, to, mask; } kXifbPhy[] = {
    { 0x064c00, 0x064c00, 1u << 23 },                                // PHY_MISC: compensation powered down
    { 0x1628a0, 0x1626a0, 7u << 29 },                                // TX_DW8: ODCC clock select and divider
    { 0x162804, 0x162604, 3u << 20 },                                // PCS_DW1: DCC mode
    { 0x162104, 0x162104, 0x00ff00ffu },                             // COMP_DW1, 9, 10: process monitor references
    { 0x162124, 0x162124, ~0u }, { 0x162128, 0x162128, ~0u },
    { 0x162120, 0x162120, 1u << 24 },                                // COMP_DW8: IREFGEN, PHY A feeds the others
    { 0x162100, 0x162100, 1u << 31 },                                // COMP_DW0: COMP_INIT, after all of the above
    { 0x162014, 0x162014, 1u << 4 },                                 // CL_DW5: power down enable
};
static constexpr uint32_t kXifbPhyInit = 0x162100, kXifbPhyMisc = 0x64c00;
struct XifbPhy { uint32_t v[XIFB_LOST_N(kXifbPhy)]; bool held; };

template <class H> static void xifbPhySave(H &h, XifbPhy &p) {
    // icl_combo_phy_enabled(); a PHY that is not set up keeps what an earlier sleep saved
    if (!(h.rd(kXifbPhyInit) & (1u << 31)) || (h.rd(kXifbPhyMisc) & (1u << 23))) return;
    for (unsigned i = 0; i < XIFB_LOST_N(kXifbPhy); i++) p.v[i] = h.rd(kXifbPhy[i].from) & kXifbPhy[i].mask;
    p.held = true;
}
// bit i: entry i is not as it was saved
template <class H> static uint32_t xifbPhyLost(H &h, const XifbPhy &p) {
    uint32_t m = 0;
    if (p.held) for (unsigned i = 0; i < XIFB_LOST_N(kXifbPhy); i++) if ((h.rd(kXifbPhy[i].from) & kXifbPhy[i].mask) != p.v[i]) m |= 1u << i;
    return m;
}
// Only where COMP_INIT itself is gone. Before power well 1, as icl_display_core_init() does, or at least before the port's PLL and lanes are used. Gives what was lost.
template <class H> static uint32_t xifbPhyRestore(H &h, const XifbPhy &p) {
    if (!p.held || (h.rd(kXifbPhyInit) & (1u << 31))) return 0;
    const uint32_t lost = xifbPhyLost(h, p);
    for (unsigned i = 0; i < XIFB_LOST_N(kXifbPhy); i++)
        if (lost & (1u << i)) h.wr(kXifbPhy[i].to, (h.rd(kXifbPhy[i].from) & ~kXifbPhy[i].mask) | p.v[i]);
    return lost;
}

// Panel power sequencer 0 (PP_CONTROL 0xc7204, PP_ON_DELAYS 0xc7208, PP_OFF_DELAYS 0xc720c) and the PWM's FREQ, which is its period.
// None of the four is zero on a machine that uses it, so a zero never replaces a value already held.
static constexpr uint32_t kXifbPpCycle = 0x1f0;                      // PP_CONTROL 8:4, the power cycle delay
struct XifbPwrSeq { uint32_t on, off, cycle, period; };
#define XIFB_LOST_PPS 7u                                             // xifbPpsRestore(): 1 on delays, 2 off delays, 4 cycle delay
#define XIFB_LOST_PWM 8u

template <class H> static void xifbSeqSave(H &h, XifbPwrSeq &s, uint32_t pwm) {
    const uint32_t on = h.rd(0xc7208), off = h.rd(0xc720c), cycle = h.rd(0xc7204) & kXifbPpCycle, period = pwm ? h.rd(pwm + 4) : 0;
    if (on) s.on = on;
    if (off) s.off = off;
    if (cycle) s.cycle = cycle;
    if (period) s.period = period;
}
// Reads only: did the power go away? For what a sleep that keeps it may lose as well, and gets back elsewhere (the cursor)
template <class H> static bool xifbPowerCut(H &h, const XifbPhy &p, const XifbPwrSeq &s) {
    return (p.held && !(h.rd(kXifbPhyInit) & (1u << 31))) || (s.on && h.rd(0xc7208) != s.on) || (s.off && h.rd(0xc720c) != s.off) ||
           (s.cycle && (h.rd(0xc7204) & kXifbPpCycle) != s.cycle);
}
// i915 pps_init_registers(), from intel_pps_encoder_reset() on resume: before the panel's power goes on
template <class H> static uint32_t xifbPpsRestore(H &h, const XifbPwrSeq &s) {
    uint32_t lost = 0;
    if (s.on && h.rd(0xc7208) != s.on) { h.wr(0xc7208, s.on); lost |= 1; }
    if (s.off && h.rd(0xc720c) != s.off) { h.wr(0xc720c, s.off); lost |= 2; }
    const uint32_t c = h.rd(0xc7204);
    if (s.cycle && (c & kXifbPpCycle) != s.cycle) { h.wr(0xc7204, (c & ~kXifbPpCycle) | s.cycle); lost |= 4; }
    return lost;
}
// i915 cnp_enable_backlight(): a running PWM is stopped, then the period; the caller goes on with the duty and the enable
template <class H> static uint32_t xifbPwmRestore(H &h, const XifbPwrSeq &s, uint32_t pwm) {
    if (!s.period || h.rd(pwm + 4) == s.period) return 0;
    const uint32_t c = h.rd(pwm);
    if (c & (1u << 31)) h.wr(pwm, c & ~(1u << 31));
    h.wr(pwm + 4, s.period);
    if (c & (1u << 31)) h.wr(pwm, c);
    return XIFB_LOST_PWM;
}
#endif

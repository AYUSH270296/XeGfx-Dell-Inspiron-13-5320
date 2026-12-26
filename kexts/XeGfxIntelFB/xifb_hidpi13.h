// SPDX-License-Identifier: MIT
// Fixed-clock arithmetic for a larger desktop on Display 13. One linear
// 32-bit plane and a 256 px cursor. The caller qualifies the hardware,
// scaler, timing, DDB layout and actual running clock before using a plan.
#pragma once
#include "xifb_cdclk.h"
#include "xifb_wm.h"

namespace XifbHiDPI13 {
struct Panel {
    uint32_t width, height, htotal, pixelKHz, cdclkKHz;
    uint32_t planeBlocks, cursorBlocks;  // disjoint shares, in 512-byte blocks
    uint32_t latencyUs[6], sagvUs;       // normalized, zero ends the list
};

struct Pair { uint32_t plane, cursor; };
struct Plan {
    uint32_t minCdclkKHz, count;
    Pair levels[6], sagv;              // SAGV is separate, never a seventh level
};

static inline bool pair(const Panel &p, uint32_t width, uint32_t rate,
                        uint32_t us, uint32_t maxLines, Pair &out)
{
    const XifbWm plane = xifbWmLevel(width, p.htotal, rate, us, maxLines);
    const XifbWm cursor = xifbWmLevel(256, p.htotal, rate, us, maxLines);
    if (!plane.need || plane.need > p.planeBlocks || !cursor.need || cursor.need > p.cursorBlocks)
        return false;
    out = {xifbWmReg(plane), xifbWmReg(cursor)};
    return true;
}

// Conservative subset of larger modes: exact aspect, at most 2x per
// axis. Bound the inputs before using the shared fixed-point helpers.
static inline bool plan(const Panel &p, uint32_t w, uint32_t h, Plan &out)
{
    out = {};
    if (!p.width || !p.height || w <= p.width || h <= p.height ||
        w > 5120 || h > 4096 || (w & 15) || (h & 1) ||
        w > 2 * p.width || h > 2 * p.height || w * p.height != h * p.width ||
        p.htotal < p.width || p.htotal > 65535 || !p.pixelKHz || p.pixelKHz > 1000000 ||
        !p.cdclkKHz || p.cdclkKHz > 1000000 || !p.planeBlocks || !p.cursorBlocks ||
        p.planeBlocks > 2048 || p.cursorBlocks > 2048 - p.planeBlocks ||
        !p.latencyUs[0] || p.latencyUs[0] > 65535 || !p.sagvUs || p.sagvUs > 65535)
        return false;

    const uint32_t rate = xifbPixelRate(p.pixelKHz, w, h, p.width, p.height);
    const uint32_t need = (rate + 1) / 2;
    if (need > p.cdclkKHz) return false;

    // Keep the larger-desktop path's conservative 31-line limit and
    // latency allowance at WM0. The separate SAGV fields allow 255 lines.
    Plan candidate{};
    candidate.minCdclkKHz = need;
    const uint32_t worst = p.latencyUs[0] + p.sagvUs;
    if (!pair(p, w, rate, worst, 255, candidate.sagv)) return false;
    for (unsigned i = 0; i < 6; ++i) {
        const uint32_t us = i ? p.latencyUs[i] : worst;
        if (!us || us > 65535 || !pair(p, w, rate, us, 31, candidate.levels[i])) break;
        ++candidate.count;
    }
    if (!candidate.count) return false;
    out = candidate;
    return true;
}
}

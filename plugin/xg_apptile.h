/* xg_apptile.h - when an app gains by drawing its window in a tiled image first. Included by nvmtl_vk.c.

   An app's window is an IOSurface, linear memory, and drawing there costs the UHD 4 times a tiled image. A pass that clears the
   window already goes through a stand-in (nvmtl_lsh_*). A pass that draws over what the window held did not: the stand-in has to
   be given the old pixels first and what changed has to be copied back, so it pays only when enough is painted. Rectangles do not
   say how much that is (a window can be painted six times over, or hardly at all), so the GPU is asked: some of the command
   buffers over a window count the pixels their shaders ran for (a pipeline statistics query).

   The rules only, no Vulkan and no clock, so tools/tests/test_xg_apptile.sh runs them on the host. The caller holds a lock. */
#ifndef XG_APPTILE_H
#define XG_APPTILE_H
#include <stdint.h>
#include <string.h>
enum { XG_AT_SIZES = 16, XG_AT_EVERY = 16, XG_AT_MIN = 200000 /* pixels of a window worth following */ };
typedef struct { uint32_t w, h, fmt, cbs, good; int on; uint64_t seen, counted; } xg_at_size;
typedef struct { xg_at_size s[XG_AT_SIZES]; } xg_at;

/* ns gained by the stand-in, by costs measured on the 13450HX's UHD, ns a pixel (g15/medir/janela-app.m): 0.78 painted straight and
   0.20 in tiles; what is copied back 0.30 by the kernel of xg_copy.h or 0.75 by Vulkan's copy; what is copied in 0.28. */
static inline double xg_at_gain(uint64_t painted, uint64_t out, uint64_t in, int kernel)
{ return .58 * (double)painted - (kernel ? .30 : .75) * (double)out - .28 * (double)in; }

static inline xg_at_size *xg_at_find(xg_at *t, uint32_t w, uint32_t h, uint32_t fmt, int make)
{
    xg_at_size *old = &t->s[0];
    for (int i = 0; i < XG_AT_SIZES; i++) {
        xg_at_size *s = &t->s[i];
        if (s->w == w && s->h == h && s->fmt == fmt) return s;
        if (s->seen < old->seen) old = s;
    }
    if (!make) return NULL;
    memset(old, 0, sizeof *old); old->w = w; old->h = h; old->fmt = fmt;
    return old;
}
/* A command buffer starts to draw over a window of this size: 1 = in the stand-in. *count: this one should count its pixels, as the first
   ones do, one in 16 after that (one in 8 while it draws straight), the first after a rest, and all of them once one gained, until it is settled. */
static inline int xg_at_want(xg_at *t, uint32_t w, uint32_t h, uint32_t fmt, uint64_t now, int *count)
{
    xg_at_size *s = xg_at_find(t, w, h, fmt, 1);
    *count = s->cbs < 4 || (!s->on && s->good) || !(s->cbs % (s->on ? XG_AT_EVERY : XG_AT_EVERY / 2)) || now - s->counted > 250000000ull;
    s->cbs++; s->seen = now; if (*count) s->counted = now;
    return s->on;
}
/* What a counted one painted, and what it copied or would have. Two gains in a row turn the stand-in on, one loss turns it off. */
static inline double xg_at_result(xg_at *t, uint32_t w, uint32_t h, uint32_t fmt, uint64_t painted, uint64_t out, uint64_t in, int kernel)
{
    const double g = xg_at_gain(painted, out, in, kernel); xg_at_size *s = xg_at_find(t, w, h, fmt, 0);
    if (!s) return g;   /* its place went to another size */
    if (g > 100000. && g > .15 * .78 * (double)painted) { if (++s->good >= 2) s->on = 1; }
    else { s->good = 0; if (g < 0) s->on = 0; }
    return g;
}
#endif

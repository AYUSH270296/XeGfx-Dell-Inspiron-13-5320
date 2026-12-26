/*
 * Which VT-d remapping unit covers a PCI function, read from the ACPI DMAR table (VT-d specification, chapter 8).
 *
 * macOS having an IOMMU (IOMapper::gSystem) does not mean the iGPU's DMA goes through it. AppleVTD leaves a unit alone when its scope is one
 * endpoint on bus 0 and nothing else (IOPCIFamily 2.9 in 26.7.3, unit_init), and that is how laptops describe the iGPU: a unit of its own, scope
 * 00:02.0 (Dell G15 5530: 0xfed90000). Its bus addresses stay physical, which is all this shim can hand out. Without a unit of its own the iGPU is
 * under the one that includes everything else, and that one does translate. Plain C: also built by tools/tests/test_xg_dmar.sh.
 */
#ifndef _XG_DMAR_H_
#define _XG_DMAR_H_

#define XG_DMAR_NONE	0	/* no table, a broken one, or no unit for the function */
#define XG_DMAR_OWN	1	/* a unit whose scope names the function */
#define XG_DMAR_ALL	2	/* the unit that includes all functions no other unit names */

static inline unsigned long long
xg_dmar_get(const unsigned char *p, int n)
{
	unsigned long long v = 0;

	while (n-- > 0)
		v = v << 8 | p[n];
	return (v);
}

/* the unit's registers go to *base; only a function directly on its bus (a path of one step), PCI segment 0 */
static inline int
xg_dmar_unit(const unsigned char *t, unsigned int len, unsigned int bus, unsigned int slot, unsigned int func, unsigned long long *base)
{
	unsigned long long all = 0;
	unsigned int p = 48, l, q, sl;

	if (t == 0 || len < 48 || t[0] != 'D' || t[1] != 'M' || t[2] != 'A' || t[3] != 'R')
		return (XG_DMAR_NONE);
	if (xg_dmar_get(t + 4, 4) < len)
		len = (unsigned int)xg_dmar_get(t + 4, 4);
	for (; p + 4 <= len; p += l) {
		l = (unsigned int)xg_dmar_get(t + p + 2, 2);
		if (l < 4 || l > len - p)
			break;
		if (xg_dmar_get(t + p, 2) != 0 || l < 16 || xg_dmar_get(t + p + 6, 2) != 0)
			continue;	/* not a remapping unit, or of another segment */
		if (t[p + 4] & 1) {
			all = xg_dmar_get(t + p + 8, 8);
			continue;	/* its scope names I/O APICs and timers, not functions */
		}
		for (q = p + 16; q + 8 <= p + l; q += sl) {
			sl = t[q + 1];
			if (sl < 8)
				break;
			if (t[q] == 1 && sl == 8 && t[q + 5] == bus && t[q + 6] == slot && t[q + 7] == func) {
				*base = xg_dmar_get(t + p + 8, 8);
				return (*base != 0 ? XG_DMAR_OWN : XG_DMAR_NONE);
			}
		}
	}
	*base = all;
	return (all != 0 ? XG_DMAR_ALL : XG_DMAR_NONE);
}

/* the unit's global status register (offset 1Ch): bit 31 = translation is on. All ones: nothing answers there. */
#define XG_DMAR_GSTS	0x1c
static inline int
xg_dmar_translating(unsigned int gsts)
{
	return (gsts != 0xffffffffu && (gsts & 0x80000000u) != 0);
}
#endif

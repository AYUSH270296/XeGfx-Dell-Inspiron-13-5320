/* shim/include/xg_dmar.h with tables made here: the ones laptops and desktops have, and broken ones. ASan stops a read past the table. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "xg_dmar.h"
static unsigned char t[4096]; static unsigned n; static int bad, checks;
static void put(unsigned long long v, int k) { while (k--) { t[n++] = (unsigned char)v; v >>= 8; } }
static void start(void) { memset(t, 0, sizeof t); n = 0; put(0x52414d44, 4); n = 48; t[36] = 38; }
static unsigned at; static void unit(int type, int flags, int seg, unsigned long long base) { at = n; put(type, 2); put(0, 2); put(flags, 1); put(0, 1); put(seg, 2); put(base, 8); if (type == 1) put(base + 0xfff, 8); }
static void scope(int type, int bus, int steps, int s, int f) { put(type, 1); put(6 + 2 * steps, 1); put(0, 2); put(0, 1); put(bus, 1); while (steps--) { put(s, 1); put(f, 1); s = f = 0; } }
static void end(void) { unsigned l = n - at; t[at + 2] = l & 255; t[at + 3] = l >> 8; t[4] = n & 255; t[5] = n >> 8; }
static void is(const char *w, unsigned len, int want, unsigned long long wbase) {	/* on the heap, exactly as long as said */
	unsigned char *h = malloc(len ? len : 1); memcpy(h, t, len); unsigned long long b = 0; int r = xg_dmar_unit(h, len, 0, 2, 0, &b); free(h); checks++;
	if (r != want || (want && b != wbase)) { bad++; printf("WRONG %s: %d 0x%llx, expected %d 0x%llx\n", w, r, b, want, wbase); } }
int main(void) {
	start(); unit(0, 0, 0, 0xfed90000); scope(1, 0, 1, 2, 0); end(); unit(0, 1, 0, 0xfed91000); scope(3, 0, 1, 30, 7); scope(4, 0, 1, 30, 6); end(); unit(1, 0, 0, 0x6c000000); scope(1, 0, 1, 2, 0); end();
	is("a laptop: a unit of its own", n, XG_DMAR_OWN, 0xfed90000);
	for (unsigned k = 0; k < n; k++) is("the same, cut short", k, k >= 72 ? XG_DMAR_OWN : XG_DMAR_NONE, 0xfed90000);
	unsigned full = n; t[4] = 72; is("the table says it ends after the first unit", full, XG_DMAR_OWN, 0xfed90000);
	start(); unit(0, 1, 0, 0xfed91000); scope(3, 0, 1, 30, 7); end(); is("only the unit for all", n, XG_DMAR_ALL, 0xfed91000);
	start(); unit(0, 0, 0, 0xfed90000); scope(1, 0, 1, 31, 3); end(); unit(0, 1, 0, 0xfed91000); end(); is("the other unit is the audio's", n, XG_DMAR_ALL, 0xfed91000);
	start(); unit(0, 1, 0, 0xfed91000); end(); unit(0, 0, 0, 0xfed90000); scope(1, 0, 1, 2, 0); end(); is("the unit for all comes first", n, XG_DMAR_OWN, 0xfed90000);
	start(); unit(0, 0, 0, 0xfed90000); scope(1, 0, 1, 31, 3); scope(1, 0, 1, 2, 0); end(); is("second in the scope", n, XG_DMAR_OWN, 0xfed90000);
	start(); unit(0, 0, 0, 0xfed90000); scope(2, 0, 1, 2, 0); scope(1, 0, 2, 2, 0); scope(1, 3, 1, 2, 0); scope(1, 0, 1, 2, 1); end(); is("a bridge, one behind it, another bus, another function", n, XG_DMAR_NONE, 0);
	start(); unit(0, 0, 1, 0xfed90000); scope(1, 0, 1, 2, 0); end(); is("another segment", n, XG_DMAR_NONE, 0);
	start(); unit(1, 0, 0, 0x6c000000); scope(1, 0, 1, 2, 0); end(); is("only reserved memory", n, XG_DMAR_NONE, 0);
	start(); end(); is("no units", n, XG_DMAR_NONE, 0); start(); unit(0, 0, 0, 0); scope(1, 0, 1, 2, 0); end(); is("a unit at 0", n, XG_DMAR_NONE, 0);
	start(); unit(0, 0, 0, 0xfed90000); scope(1, 0, 1, 31, 3); t[n - 7] = 0; scope(1, 0, 1, 2, 0); end(); is("a scope of length 0 ends the unit", n, XG_DMAR_NONE, 0);
	start(); unit(0, 0, 0, 0xfed90000); scope(1, 0, 1, 2, 0); end(); t[50] = 0; is("a unit of length 0 ends the table", n, XG_DMAR_NONE, 0); t[50] = 200; is("a unit past the end", n, XG_DMAR_NONE, 0);
	t[50] = 24; t[0] = 'X'; is("not a DMAR", n, XG_DMAR_NONE, 0);
	srand(7); for (int i = 0; i < 200000; i++) { start(); unit(0, rand() & 1, 0, 0xfed90000); scope(1, 0, 1, 2, 0); end(); unit(0, 1, 0, 0xfed91000); end(); for (int k = rand() % 6; k-- > 0;) t[rand() % n] = (unsigned char)rand();
		unsigned len = (unsigned)rand() % (n + 1); unsigned char *h = malloc(len ? len : 1); unsigned long long b = 0; memcpy(h, t, len); xg_dmar_unit(h, len, 0, 2, 0, &b); free(h); }
	checks += 4; if (!xg_dmar_translating(0x80000000u) || !xg_dmar_translating(0xc7000000u) || xg_dmar_translating(0x47000000u) || xg_dmar_translating(0xffffffffu)) { bad++; puts("WRONG status"); }
	printf("%s: %d checks\n", bad ? "FAILED" : "ok", checks); return bad != 0; }

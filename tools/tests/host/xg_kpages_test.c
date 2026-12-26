/* Threads allocating and freeing single pages; real.c is cut from shim/src/fbsd/xg_vm.c by tools/tests/test_xg_kpages.sh. */
#include <errno.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "xg_pgstat.h"
typedef unsigned int u_int; typedef unsigned long u_long, vm_paddr_t, vm_offset_t, vm_size_t; typedef int vm_memattr_t;
#undef PAGE_SIZE
#define PAGE_SIZE 4096ul
#define round_page(x) (((x) + 4095ul) & ~4095ul)
#define atop(x) ((x) >> 12)
#define MAX(a, b) ((a) > (b) ? (a) : (b))
#define VM_MEMATTR_DEFAULT 6
#define XG_RUN_KMEM 2
#define XG_KM_KMEM 1
#define M_NOWAIT 1
#define M_ZERO 256
#define M_XGVM 0
#define panic(...) do { fprintf(stderr, __VA_ARGS__); exit(3); } while (0)
#define pmap_page_get_memattr(m) ((m)->attr)
#define flsl(x) (0)
#define pmap_kextract(x) (x)
#define PHYS_TO_VM_PAGE(x) ((void *)(x))
#define linux_free_pages(p, o) ((void)(p))
#define xg_vm_virt_in_dmap(a) (0)
struct vm_page { vm_paddr_t pa; int attr, ref_count, junk; };
struct xg_vm_run { vm_paddr_t pa; u_long npages, nlive; char *kva; struct vm_page pages[4]; };
struct xg_vm_kmap { uint64_t kva; vm_size_t size; int kind; vm_paddr_t pa; struct xg_vm_run *run; struct xg_vm_kmap *next; };
static long made, gone; int xg_vm_kpages, xg_vm_fail;
static void xg_vm_page_init(struct vm_page *m, vm_paddr_t pa, int a) { m->pa = pa; m->attr = a; }
static struct xg_vm_run *xg_vm_run_alloc(u_long n, vm_paddr_t lo, vm_paddr_t hi, u_long al, vm_paddr_t bd, int ma, int kind, void **kva) {
	(void)lo; (void)hi; (void)al; (void)bd; (void)kind; struct xg_vm_run *r = calloc(1, sizeof *r); r->npages = n; r->kva = malloc(n << 12); memset(r->kva, 0xa5, n << 12); r->pa = (vm_paddr_t)r->kva; for (u_long i = 0; i < n; i++) xg_vm_page_init(&r->pages[i], r->pa + (i << 12), ma); *kva = r->kva; __atomic_fetch_add(&made, 1, 0); return r; }
static void xg_vm_run_destroy(struct xg_vm_run *r) { if (r->nlive != 1) panic("live count"); free(r->kva); free(r); __atomic_fetch_add(&gone, 1, 0); }
static pthread_mutex_t mx = PTHREAD_MUTEX_INITIALIZER; static struct xg_vm_kmap *tab[1024];
static int xg_vm_kmap_insert(struct xg_vm_kmap *k) { if (__atomic_load_n(&xg_vm_fail, 0)) return ENOMEM; pthread_mutex_lock(&mx); struct xg_vm_kmap **h = &tab[(k->kva >> 12) & 1023]; for (struct xg_vm_kmap *q = *h; q; q = q->next) if (q->kva == k->kva) panic("page in the table twice"); k->next = *h; *h = k; pthread_mutex_unlock(&mx); return 0; }
static struct xg_vm_kmap *xg_vm_kmap_take(vm_offset_t a, int kind) { (void)kind; pthread_mutex_lock(&mx); struct xg_vm_kmap **p = &tab[(a >> 12) & 1023], *k; while ((k = *p) && k->kva != a) p = &k->next; if (k) *p = k->next; pthread_mutex_unlock(&mx); return k; }
static struct xg_vm_kmap *look(void *a) { pthread_mutex_lock(&mx); struct xg_vm_kmap *k = tab[((uint64_t)a >> 12) & 1023]; while (k && k->kva != (uint64_t)a) k = k->next; pthread_mutex_unlock(&mx); return k; }
#define malloc(s, t, f) calloc(1, s)
#define free(p, t) (free)(p)
#include "real.c"
#undef malloc
#undef free
static int bad, checks; static void is(const char *w, long got, long want) { __atomic_fetch_add(&checks, 1, 0); if (got != want) { __atomic_fetch_add(&bad, 1, 0); printf("WRONG %s: %ld, expected %ld\n", w, got, want); } }
#define ALL (~(vm_paddr_t)0)
static void *get(int f) { return kmem_alloc_contig(PAGE_SIZE, f, 0, ALL, PAGE_SIZE, 0, VM_MEMATTR_DEFAULT); }
static int zero(const void *p, size_t n) { const uint64_t *q = p; for (size_t i = 0; i < n / 8; i++) if (q[i]) return 0; return 1; }
static long overlap;
static void *app(void *x) { unsigned s = (unsigned)(uintptr_t)x; void *p[90]; for (int k = 0; k < 400; k++) { int n = 1 + rand_r(&s) % 90; uint64_t id = ((uint64_t)(uintptr_t)x << 32) | (unsigned)k;
	for (int i = 0; i < n; i++) { int z = rand_r(&s) & 1; p[i] = get(z ? M_ZERO : 0); if (z && !zero(p[i], PAGE_SIZE)) __atomic_fetch_add(&overlap, 1, 0); uint64_t *q = p[i]; q[0] = id; q[511] = id + (unsigned)i; }
	for (int i = 0; i < n; i++) { uint64_t *q = p[i]; if (q[0] != id || q[511] != id + (unsigned)i) __atomic_fetch_add(&overlap, 1, 0); kmem_free(p[i], PAGE_SIZE); }
	if (rand_r(&s) % 40 == 0) (void)xg_vm_kpages_set(rand_r(&s) % 200); } return NULL; }
int main(void) {
	void *a = get(0), *b; is("off: new", made, 1); kmem_free(a, PAGE_SIZE); is("off: given back", gone, 1); is("nothing kept", xg_kpage_n, 0);
	is("bad size", xg_vm_kpages_set(-1), EINVAL); is("too many", xg_vm_kpages_set(513), EINVAL); is("on", xg_vm_kpages_set(4), 0);
	a = get(0); memset(a, 0x5a, PAGE_SIZE); look(a)->run->pages[0].junk = 7; look(a)->run->pages[0].ref_count = 9; kmem_free(a, PAGE_SIZE); is("kept", xg_kpage_n, 1); is("not given back", gone, 1); is("out of the table", look(a) != NULL, 0);
	b = get(M_ZERO); is("the same one", b == a, 1); is("zeroed", zero(b, PAGE_SIZE), 1); is("its structure is new", look(b)->run->pages[0].junk, 0); is("one reference", look(b)->run->pages[0].ref_count, 1); is("its address", (long)look(b)->run->pages[0].pa == (long)look(b)->pa, 1); kmem_free(b, PAGE_SIZE);
	b = kmem_alloc_contig(PAGE_SIZE, 0, 0, 0xffffffff, PAGE_SIZE, 0, VM_MEMATTR_DEFAULT); is("a limit of address: a new one", b != a, 1); kmem_free(b, PAGE_SIZE);
	b = kmem_alloc_contig(PAGE_SIZE, 0, 0, ALL, PAGE_SIZE, 0, 1); is("another kind: a new one", xg_kpage_n, 2); long n = xg_kpage_n; kmem_free(b, PAGE_SIZE); is("and not kept", xg_kpage_n, n);
	b = kmem_alloc_contig(3 * PAGE_SIZE, M_ZERO, 0, ALL, PAGE_SIZE, 0, VM_MEMATTR_DEFAULT); is("three pages: zeroed", zero(b, 3 * PAGE_SIZE), 1); kmem_free(b, 3 * PAGE_SIZE); is("three pages: not kept", xg_kpage_n, n);
	void *p[9]; for (int i = 0; i < 9; i++) p[i] = get(0); is("all used", xg_kpage_n, 0); for (int i = 0; i < 9; i++) kmem_free(p[i], PAGE_SIZE); is("the limit", xg_kpage_n, 4);
	xg_vm_fail = 1; is("no memory for the table", get(0) == NULL, 1); xg_vm_fail = 0; is("that page went back", xg_kpage_n, 3);
	is("lower limit", xg_vm_kpages_set(1), 0); is("the others went back", xg_kpage_n, 1); is("off again", xg_vm_kpages_set(0), 0); is("none kept", xg_kpage_n, 0); is("none lost", made, gone);
	xg_vm_kpages_set(128); pthread_t t[6]; for (long i = 0; i < 6; i++) pthread_create(&t[i], 0, app, (void *)(i + 1)); for (int i = 0; i < 6; i++) pthread_join(t[i], NULL);
	is("pages shared or not zeroed", overlap, 0); xg_vm_kpages_set(0); is("none kept after the threads", xg_kpage_n, 0); is("none lost after the threads", made - gone, 0); int left = 0; for (int i = 0; i < 512; i++) left += xg_kpage_slot[i] != NULL; is("slots empty", left, 0);
	printf("%s: %d checks, %ld pages made\n", bad ? "FAILED" : "ok", checks, made); return bad != 0;
}

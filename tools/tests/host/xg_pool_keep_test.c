/* Freed blocks kept above the store's size; real.c is cut from shim/src/fbsd/xg_vm.c by tools/tests/test_xg_pool_keep.sh. */
#include "xg_pool_host.h"
#include "real.c"
static int bad, checks; static void is(const char *w, long long got, int ok) { checks++; if (!ok) { bad++; printf("WRONG %s: %lld\n", w, got); } }
static void *worker(void *x) { for (;;) { pthread_mutex_lock(&tq.m); while (!tq.n) pthread_cond_wait(&tq.c, &tq.m); tq.n = 0; pthread_mutex_unlock(&tq.m); xg_vm_pool_work(NULL, 0); } return x; }
static long have(void) { mtx_lock(&xg_pool_mtx); long n = (long)(xg_pool_nclean + xg_pool_ndirty), k = 0; for (struct xg_vm_run *r = xg_pool_clean; r; r = r->pnext) k++; for (struct xg_vm_run *r = xg_pool_dirty; r; r = r->pnext) k++; mtx_unlock(&xg_pool_mtx); return n == k ? n : -1; }
static void put(int n) { for (int i = 0; i < n; i++) { struct xg_vm_run *r = xg_vm_run_alloc(16, 0, 0, 0, 0, 0, XG_RUN_PAGES, NULL); if (!xg_vm_pool_put(r)) xg_vm_run_destroy_now(r); } }
static vm_page_t ask(void) { return xg_vm_pool_take(16, VM_MEMATTR_DEFAULT); }
static int zeroed(vm_page_t m) { const uint64_t *p = (const uint64_t *)m[0].pa; for (size_t i = 0; i < ptoa(16) / 8; i++) if (p[i]) return 0; return 1; }
static void work(void) { xg_vm_pool_work(NULL, 0); }
static void later(void) { xg_pool_look.f(xg_pool_look.a); work(); }	/* the time has come */
static long notzero, single, whole;
/* a program that makes and drops pictures of 24 blocks: more than the store of 16 holds */
static void *app(void *x) { for (int k = 0; k < 150; k++) { struct xg_vm_run *r[24]; vm_page_t m[24]; for (int i = 0; i < 24; i++) { m[i] = ask(); r[i] = NULL;
		if (!m[i]) { __atomic_fetch_add(&single, 1, 0); r[i] = xg_vm_run_alloc(16, 0, 0, 0, 0, 0, XG_RUN_PAGES, NULL); m[i] = r[i]->pages; m[i][0].pa = r[i]->pa; } else { __atomic_fetch_add(&whole, 1, 0); if (!zeroed(m[i])) __atomic_fetch_add(&notzero, 1, 0); }
		memset((void *)m[i][0].pa, 0x5a, ptoa(16)); }
	for (int i = 0; i < 24; i++) { if (!r[i]) { r[i] = calloc(1, sizeof **r); r[i]->npages = 16; r[i]->kind = XG_RUN_PAGES; r[i]->pages = m[i]; r[i]->kva = (void *)m[i][0].pa; r[i]->pa = m[i][0].pa; } if (!xg_vm_pool_put(r[i])) xg_vm_run_destroy_now(r[i]); } } return x; }
static void empty(void) { mtx_lock(&xg_pool_mtx); struct xg_vm_run *l[2] = { xg_pool_clean, xg_pool_dirty }; xg_pool_clean = xg_pool_dirty = NULL; xg_pool_nclean = xg_pool_ndirty = 0; mtx_unlock(&xg_pool_mtx); for (int i = 0; i < 2; i++) for (struct xg_vm_run *r = l[i], *n; r; r = n) { n = r->pnext; xg_vm_run_destroy_now(r); } }
int main(void) {
	pthread_mutex_init(&xg_pool_mtx.m, NULL); xg_pool_tq = &tq; xg_pool_mb = 1; xg_pool_c = 16; xg_pool_state = 2;	/* 1 MB = 16 blocks */
	is("sizes", xg_vm_keep_auto_mb(16ull << 30), xg_vm_keep_auto_mb(16ull << 30) == 512 && xg_vm_keep_auto_mb(1ull << 30) == 128 && xg_vm_keep_auto_mb(128ull << 30) == 1024);
	put(40); is("off: only the store's size", have(), have() == 16); is("off: no timer", xg_pool_look.armed, xg_pool_look.armed == 0);
	xg_vm_keep = 2; put(60); is("on: 16 + 32 blocks", have(), have() == 48); is("one timer", xg_pool_look.armed, xg_pool_look.armed == 1); is("in 10 s", xg_pool_look.t / SBT_1S, xg_pool_look.t == 10 * SBT_1S);
	work(); is("the thread keeps them", have(), have() == 48); is("all zeroed", (long long)xg_pool_ndirty, xg_pool_ndirty == 0);
	/* the first look counts from when it was armed, with 17 blocks: only one was idle for sure */
	later(); is("the first look is careful", have(), have() == 47 && xg_pool_look.armed == 2);
	/* 20 of them needed for a moment: those stay, the 27 - 16 that nobody touched go */
	vm_page_t m[20]; for (int i = 0; i < 20; i++) { m[i] = ask(); is("a zeroed block", i, m[i] != NULL && zeroed(m[i])); } put(20); later();
	is("the idle ones went back", have(), have() == 47 - 11); is("still looking", xg_pool_look.armed, xg_pool_look.armed == 3 && xg_pool_looking);
	later(); is("nobody needed the rest", have(), have() == 16); is("no timer at rest", xg_pool_look.armed, xg_pool_look.armed == 3 && !xg_pool_looking);
	later(); is("a late timer takes nothing", have(), have() == 16);
	put(8); is("armed again", xg_pool_look.armed, xg_pool_look.armed == 4 && have() == 24);
	/* the time has come, but the blocks are taken before the thread gets there */
	xg_pool_look.f(xg_pool_look.a); for (int i = 0; i < 14; i++) (void)ask(); work(); is("taken meanwhile: nothing to give", have(), have() >= 10 && have() <= 16 && xg_pool_give == 0);
	/* half way through giving back, somebody takes the rest: it stops */
	put(60); empty(); put(24); mtx_lock(&xg_pool_mtx); xg_pool_give = 12; xg_pool_least = 0; mtx_unlock(&xg_pool_mtx); for (int i = 0; i < 14; i++) (void)ask(); u_long g0 = gone; work(); is("stops when the store needs them", (long long)(gone - g0), gone == g0 && xg_pool_give == 0 && have() >= 10);
	/* a lower limit, and off */
	put(60); is("full", have(), have() == 48); (void)xg_vm_keep_set(1); work(); is("lower limit", have(), have() == 32); (void)xg_vm_keep_set(0); work(); is("off again", have(), have() == 16);
	is("absurd sizes", 0, xg_vm_keep_set(-1) == EINVAL && xg_vm_keep_set(4096) == EINVAL && xg_vm_keep == 0);
	/* another block size: everything of the old one goes */
	xg_vm_keep = 2; put(40); xg_vm_chunk = 32; work(); is("another size", 0, xg_pool_c == 32 && have() >= 0); xg_vm_chunk = 16; work(); is("and back", have(), xg_pool_c == 16 && have() >= 12 && have() <= 16); empty();
	/* four programs at once, with a thread and slow memory */
	pthread_t w, a[4]; pthread_create(&w, 0, worker, NULL); long direct[2];
	for (int s = 0; s <= 1; s++) { (void)xg_vm_keep_set(s ? 16 : 0); __atomic_store_n(&slow_us, 20, 0); notzero = single = whole = 0; u_long made0 = __atomic_load_n(&made, 0); for (int i = 0; i < 4; i++) pthread_create(&a[i], 0, app, NULL);
		for (int k = 0; k < 40; k++) { usleep(2000); xg_vm_pool_tick(NULL); } for (int i = 0; i < 4; i++) pthread_join(a[i], NULL); direct[s] = single;
		is("blocks with old data", notzero, notzero == 0); is("asked", whole + single, whole + single == 4 * 150 * 24); printf("%s: %ld from the store, %ld without; %lu asked from the system\n", s ? "kept" : "not kept", whole, single, __atomic_load_n(&made, 0) - made0); }
	is("fewer without a block", direct[1], direct[1] * 4 < direct[0]); usleep(50000); (void)xg_vm_keep_set(0); usleep(100000); is("the count is right at the end", have(), have() >= 12 && have() <= 16);
	empty(); printf("%s: %d checks\n", bad ? "FAILED" : "ok", checks); return bad != 0;
}

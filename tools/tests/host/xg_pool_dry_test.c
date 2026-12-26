/* Threads asking for blocks of pages while the store is empty; real.c is cut from shim/src/fbsd/xg_vm.c by tools/tests/test_xg_pool_dry.sh. */
#include "xg_pool_host.h"
#include "real.c"
static int bad, checks; static void is(const char *w, long long got, int ok) { checks++; if (!ok) { bad++; printf("WRONG %s: %lld\n", w, got); } }
static void *worker(void *x) { for (;;) { pthread_mutex_lock(&tq.m); while (!tq.n) pthread_cond_wait(&tq.c, &tq.m); tq.n = 0; pthread_mutex_unlock(&tq.m); xg_vm_pool_work(NULL, 0); } return x; }
static struct xg_vm_run *owner(vm_page_t m) { static __thread struct xg_vm_run r; (void)m; return &r; }
/* what xg_vm_alloc_chunk does: take, else wait */
static vm_page_t ask(void) { vm_page_t m = xg_vm_pool_take(16, VM_MEMATTR_DEFAULT); if (!m && atomic_load_int(&xg_vm_dry)) m = xg_vm_pool_wait(16, VM_MEMATTR_DEFAULT); return m; }
static int zeroed(vm_page_t m) { const uint64_t *p = (const uint64_t *)m[0].pa; for (size_t i = 0; i < ptoa(16) / 8; i++) if (p[i]) return 0; for (int i = 0; i < 16; i++) if (m[i].flags != PG_ZERO || m[i].pa != m[0].pa + ptoa(i)) return 0; return 1; }
static void drain(void) { mtx_lock(&xg_pool_mtx); struct xg_vm_run *l[2] = { xg_pool_clean, xg_pool_dirty }; xg_pool_clean = xg_pool_dirty = NULL; xg_pool_nclean = xg_pool_ndirty = 0; mtx_unlock(&xg_pool_mtx);
	for (int i = 0; i < 2; i++) for (struct xg_vm_run *r = l[i], *n; r; r = n) { n = r->pnext; xg_vm_run_destroy_now(r); } }
static long notzero, single, whole;
/* asks for blocks, dirties them and gives them back, as windows opening and closing do */
static void *app(void *x) { for (int k = 0; k < 300; k++) { vm_page_t m[8]; for (int i = 0; i < 8; i++) { m[i] = ask(); if (!m[i]) { __atomic_fetch_add(&single, 1, 0); continue; } __atomic_fetch_add(&whole, 1, 0); if (!zeroed(m[i])) __atomic_fetch_add(&notzero, 1, 0); memset((void *)m[i][0].pa, 0x5a, ptoa(16)); }
	for (int i = 0; i < 8; i++) if (m[i]) { struct xg_vm_run *r = calloc(1, sizeof *r); r->npages = 16; r->kind = XG_RUN_PAGES; r->pages = m[i]; r->kva = (void *)m[i][0].pa; r->pa = m[i][0].pa; if (!xg_vm_pool_put(r)) xg_vm_run_destroy_now(r); } } return x; }
int main(void) {
	(void)owner; pthread_mutex_init(&xg_pool_mtx.m, NULL); xg_pool_tq = &tq; xg_pool_mb = 1; xg_pool_c = 16; xg_pool_state = 2; const u_long cap = xg_pool_cap_runs(); is("blocks in 1 MB", (long long)cap, cap == 16);
	/* no thread yet: a freed block, full of old data */
	struct xg_vm_run *r = xg_vm_run_alloc(16, 0, 0, 0, 0, 0, XG_RUN_PAGES, NULL); is("kept", 1, xg_vm_pool_put(r));
	xg_vm_dry = 0; is("off: a freed block is left to the thread", 0, ask() == NULL);
	unsigned long long t = xg_pgstat_now(); is("off: no wait", 0, xg_pgstat[XG_PG_POOL_WAIT].calls == 0 && xg_pgstat_now() - t < 50000000);
	xg_vm_dry = 1; vm_page_t m = ask(); is("on: the freed block", 0, m != NULL && zeroed(m)); is("no longer in the list", (long long)xg_pool_ndirty, xg_pool_ndirty == 0 && xg_pool_dirty == NULL); is("counted", 0, xg_pgstat[XG_PG_POOL_DIRTY].pages == 16);
	/* the thread never comes: one short wait, then none for a while */
	t = xg_pgstat_now(); is("nobody delivers", 0, ask() == NULL); long long d = (long long)(xg_pgstat_now() - t); is("waited the limit", d, d >= 200000 && d < 30000000); is("gave up once", 0, xg_pgstat[XG_PG_POOL_WAIT].calls == 1 && xg_pgstat[XG_PG_POOL_WAIT].pages == 0);
	for (int i = 0; i < 1000; i++) (void)ask(); is("no second wait at once", (long long)xg_pgstat[XG_PG_POOL_WAIT].calls, xg_pgstat[XG_PG_POOL_WAIT].calls <= 2);
	is("other kind of memory", 0, xg_vm_pool_wait(16, 1) == NULL); usleep(60000); (void)ask(); is("waits again later", (long long)xg_pgstat[XG_PG_POOL_WAIT].calls, xg_pgstat[XG_PG_POOL_WAIT].calls >= 2);
	/* the thread at work */
	pthread_t w, a[4]; pthread_create(&w, 0, worker, NULL); usleep(60000); taskqueue_enqueue(&tq, NULL); usleep(100000);
	for (int s = 0; s <= 1; s++) { __atomic_store_n(&slow_us, s ? 20 : 0, 0); notzero = single = whole = 0; for (int i = 0; i < 4; i++) pthread_create(&a[i], 0, app, NULL); for (int i = 0; i < 4; i++) pthread_join(a[i], NULL);
		is("blocks with old data", notzero, notzero == 0); is("whole blocks", whole, whole > 0); is("asked", whole + single, whole + single == 9600); printf("%s: %ld whole, %ld without a block\n", s ? "slow memory" : "fast memory", whole, single); }
	/* IOKit has none: everybody still comes back */
	__atomic_store_n(&broke, 1, 0); usleep(20000); drain(); t = xg_pgstat_now(); long none = 0; for (int i = 0; i < 2000; i++) none += ask() == NULL; d = (long long)(xg_pgstat_now() - t); is("no memory at all", none, none == 2000); is("and no long stop", d, d < 2000000000ll);
	usleep(20000); drain(); printf("%s: %d checks\n", bad ? "FAILED" : "ok", checks); return bad != 0;
}

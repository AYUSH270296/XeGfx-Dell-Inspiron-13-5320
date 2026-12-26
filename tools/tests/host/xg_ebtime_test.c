/* The execbuf timers (debug.xegfx_eb) outside the kernel: real.h is xg_eb_mark and eb_validate_vmas cut from
 * xkpi/src/i915/i915_gem_execbuffer.c by tools/tests/test_xg_ebtime.sh; the clock moves only where the stand-ins say. */
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
typedef uint64_t u64;
#define NSEC_PER_MSEC 1000000ull
#define READ_ONCE(x) (x)
#define WRITE_ONCE(x, v) ((x) = (v))
#define GEM_BUG_ON(x) ((void)(x))
#define I915_VMA_BIND_MASK 3
#define UPDATE 1
#define __EXEC_HAS_RELOC 2
enum { MAXB = 64, T_LOCK = 50, T_PIN = 100, T_FENCE = 7, T_UNBIND = 30, T_RESERVE = 900 };
struct resv { int id; }; struct obj { struct { struct resv *resv; } base; };
struct list_head { int n; }; struct drm_mm_node { int allocated; };
struct i915_vma { int id, bound; struct drm_mm_node node; struct obj *obj; };
struct drm_i915_gem_exec_object2 { u64 offset; };
struct eb_vma { struct i915_vma *vma; struct list_head bind_link; unsigned flags; };
struct args { u64 flags; };
struct i915_execbuffer { unsigned buffer_count, num_batches; struct drm_i915_gem_exec_object2 *exec; struct eb_vma *vma; struct list_head unbound; struct args *args; };
static u64 now; static int reads; static u64 ktime_get_ns(void) { reads++; return now; }
/* where it fails: lock, deadlock at buffer i, pin (goes to the unbound list) at i, unbind at i, fences at i */
static int f_lock, f_dead, f_pin, f_unbind, f_fence, f_reserve; static unsigned trace;
static void ev(int what, int id) { trace = trace * 31 + (unsigned)(what * 100 + id); }
static int eb_lock_vmas(struct i915_execbuffer *eb) { (void)eb; now += T_LOCK; ev(1, 0); return f_lock ? -EINTR : 0; }
static int i915_vma_is_bound(struct i915_vma *v, int m) { (void)m; return v->bound; }
static u64 i915_vma_offset(struct i915_vma *v) { return 0x1000u * (unsigned)(v->id + 1); }
static int eb_pin_vma(struct i915_execbuffer *eb, struct drm_i915_gem_exec_object2 *e, struct eb_vma *v) { (void)eb; (void)e; const int i = v->vma->id; now += T_PIN; ev(2, i); return i == f_dead ? -EDEADLK : i == f_pin || i == f_unbind ? -ENOSPC : 0; }
static void eb_unreserve_vma(struct eb_vma *v) { ev(3, v->vma->id); }
#define INIT_LIST_HEAD(l) ((l)->n = 0)
#define list_empty(l) ((l)->n == 0)
#define list_add_tail(e, l) ((void)(e), (l)->n++)
static int drm_mm_node_allocated(struct drm_mm_node *n) { return n->allocated; }
static int i915_vma_unbind(struct i915_vma *v) { now += T_UNBIND; ev(4, v->id); return v->id == f_unbind ? -EIO : 0; }
static int dma_resv_reserve_fences(struct resv *r, unsigned n) { (void)n; now += T_FENCE; ev(5, r->id); return r->id == f_fence ? -ENOMEM : 0; }
static int eb_vma_misplaced(struct drm_i915_gem_exec_object2 *e, struct i915_vma *v, unsigned f) { (void)e; (void)v; (void)f; return 0; }
static int eb_reserve(struct i915_execbuffer *eb) { (void)eb; now += T_RESERVE; ev(6, 0); return f_reserve ? -ENOSPC : 0; }
#include "xg_ebtime.h"
#include "real.h"

static int bad, checks;
#define ok(c, ...) do { checks++; if (!(c)) { bad++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); putchar('\n'); } } while (0)
static void none(void) { f_lock = f_reserve = 0; f_dead = f_pin = f_unbind = f_fence = -1; }
static int run(unsigned n, const char *what) {
	static struct resv rs[MAXB]; static struct obj os[MAXB]; static struct i915_vma vs[MAXB]; static struct eb_vma ev_[MAXB]; static struct drm_i915_gem_exec_object2 ex[MAXB]; struct args a = { 0 };
	for (unsigned i = 0; i < n; i++) { rs[i].id = (int)i; os[i].base.resv = &rs[i]; vs[i] = (struct i915_vma){ (int)i, i % 3 != 0, { 1 }, &os[i] }; ev_[i] = (struct eb_vma){ &vs[i], { 0 }, 0 }; ex[i].offset = i % 2 ? 0x1000u * (i + 1) : 0; }
	struct i915_execbuffer eb = { n, 1, ex, ev_, { 0 }, &a };
	memset(xg_eb_ns, 0, sizeof xg_eb_ns); memset(xg_eb_max, 0, sizeof xg_eb_max); memset(xg_eb_slow, 0, sizeof xg_eb_slow); xg_eb_bufs = xg_eb_binds = 0; reads = 0; trace = 0;
	const u64 t0 = now; const int r = eb_validate_vmas(&eb); u64 sum = 0; for (int i = 0; i < XG_EB_PHASES; i++) sum += xg_eb_ns[i];
	/* what must be the same before and after the change: compare this line between two versions of the file */
	printf("same: %s n %u ret %d trace %08x bufs %llu binds %llu flags %llu lock %llu pin+fences %llu reserve %llu\n", what, n, r, trace, (unsigned long long)xg_eb_bufs, (unsigned long long)xg_eb_binds, (unsigned long long)a.flags,
	    (unsigned long long)xg_eb_ns[8], (unsigned long long)(xg_eb_ns[9] + xg_eb_ns[10]), (unsigned long long)xg_eb_ns[11]);
	ok(sum == now - t0, "%s: %llu ns counted of %llu", what, (unsigned long long)sum, (unsigned long long)(now - t0));
	ok(xg_eb_ns[10] == 0 && xg_eb_max[10] == 0, "%s: r_fences is not 0", what);
	return r; }

int main(void) {
	for (unsigned n = 1; n <= MAXB; n *= 4) { none();
		ok(run(n, "all bound") == 0 && reads == 3, "n %u: %d clock reads, not 3", n, reads);
		ok(xg_eb_ns[8] == T_LOCK && xg_eb_ns[9] == n * (T_PIN + T_FENCE) && xg_eb_max[9] == xg_eb_ns[9], "n %u: r_pin is not the whole loop", n);
		ok(xg_eb_bufs == n && xg_eb_binds == (n + 2) / 3, "n %u: bufs or binds", n); }
	none(); f_pin = 5; ok(run(16, "one to reserve") == 0 && reads == 4, "%d clock reads, not 4", reads);
	ok(xg_eb_ns[9] == 16 * (T_PIN + T_FENCE) + T_UNBIND && xg_eb_ns[11] == T_RESERVE, "reserve");
	f_reserve = 1; ok(run(16, "reserve fails") == -ENOSPC, "return");
	none(); f_lock = 1; ok(run(16, "lock fails") == -EINTR && xg_eb_bufs == 0, "return");
	none(); f_dead = 7; ok(run(16, "deadlock") == -EDEADLK && xg_eb_ns[9] == 8 * T_PIN + 7 * T_FENCE, "return or time");
	none(); f_fence = 3; ok(run(16, "no fence slot") == -ENOMEM && xg_eb_ns[9] == 4 * (T_PIN + T_FENCE), "return or time");
	none(); f_unbind = 2; ok(run(16, "unbind fails") == -EIO, "return");
	printf("%d of %d checks\n", checks - bad, checks); return bad != 0; }

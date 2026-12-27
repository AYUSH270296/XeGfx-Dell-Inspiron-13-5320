/* A GPU with strict priority bands and 1 ms slices, and the worker that moves waiting requests up; real.c is cut from
 * xkpi/src/i915/intel_guc_submission.c by tools/tests/test_xg_aging.sh. Time is simulated: one step is 1 ms, hz = 1000. */
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "xg_aging.h"
typedef uint8_t u8; typedef uint32_t u32; typedef uint64_t u64;
static unsigned long jiffies;
#define msecs_to_jiffies(x) (x)
#define time_after(a, b) ((long)((b) - (a)) < 0)
#define READ_ONCE(x) (x)
#define container_of(p, t, m) ((t *)((char *)(p) - offsetof(t, m)))
#include <stddef.h>
#define I915_MAX_GT 2
#define I915_NUM_ENGINES 8
#define CTX_TIMESTAMP 3
#define GUC_CLIENT_PRIORITY_KMD_HIGH 0
#define GUC_CLIENT_PRIORITY_HIGH 1
#define GUC_CLIENT_PRIORITY_KMD_NORMAL 2
#define GUC_CLIENT_PRIORITY_NORMAL 3
enum intel_engine_id { RCS0 }; typedef int intel_wakeref_t; struct work_struct { int d; }; struct delayed_work { struct work_struct work; };
struct intel_engine_cs { u32 now; };
struct i915_request { struct { u64 context, seqno; } fence; struct { struct i915_request *link; } sched; unsigned long emitted_jiffies; u8 guc_prio; int left; bool done; };
struct intel_context { int ref; struct { int lock; struct i915_request *requests; int prio_count[4]; int prio; } guc_state; struct { u32 id; } guc_id; u32 *lrc_reg_state; u32 regs[8]; };
struct rpm { int d; }; struct i915 { struct rpm runtime_pm; }; struct intel_gt { struct i915 *i915; struct intel_engine_cs e; int bad; };
struct intel_guc { struct intel_gt *gt; struct { struct intel_context *c[64]; } context_lookup; };
#define guc_to_gt(g) ((g)->gt)
#define intel_runtime_pm_get_if_active(x) 1
#define intel_runtime_pm_put(x, w) ((void)(w))
#define intel_gt_reset_trylock(g, s) (*(s) = 0)
#define intel_gt_reset_unlock(g, s) ((void)(s))
#define for_each_engine(en, g, i) for ((i) = RCS0, (en) = &(g)->e; (i) < 1; (i)++)
static void __get_engine_usage_record(struct intel_engine_cs *e, u32 *l, u32 *id, u32 *t) { *l = *t = 1; *id = e->now; }
#define xa_lock_irqsave(x, f) ((f) = 0)
#define xa_unlock_irqrestore(x, f) ((void)(f))
#define xa_lock(x) ((void)0)
#define xa_unlock(x) ((void)0)
#define xa_for_each(x, i, ent) for ((i) = 0; (i) < 64; (i)++) if (((ent) = (x)->c[i]) != NULL)
#define kref_get_unless_zero(r) (*(r) = 1)
#define spin_lock(x) ((void)0)
#define spin_unlock(x) ((void)0)
#define intel_context_put(c) ((void)(c))
#define list_for_each_entry(r, h, m) for ((r) = *(h); (r); (r) = (r)->sched.link)
#define i915_request_completed(r) ((r)->done)
#define sub_context_inflight_prio(c, p) ((c)->guc_state.prio_count[p]--)
#define add_context_inflight_prio(c, p) ((c)->guc_state.prio_count[p]++)
static void update_context_prio(struct intel_context *c) { int p = 0; while (p < 3 && !c->guc_state.prio_count[p]) p++; c->guc_state.prio = p; }
#define system_highpri_wq 0
#define mod_delayed_work(q, w, t) ((void)(w))
#include "real.c"

static struct intel_gt gt; static struct i915 dev; static struct intel_guc guc; static struct intel_context cx[8]; static u64 seq;
static void add(struct intel_context *c, int prio, int ms) { struct i915_request *r = calloc(1, sizeof *r), **p = &c->guc_state.requests; r->fence.context = 100 + c->guc_id.id; r->fence.seqno = ++seq; r->emitted_jiffies = jiffies; r->guc_prio = (u8)prio; r->left = ms; while (*p) p = &(*p)->sched.link; *p = r; c->guc_state.prio_count[prio]++; update_context_prio(c); }
static int queued(struct intel_context *c) { int n = 0; for (struct i915_request *r = c->guc_state.requests; r; r = r->sched.link) n++; return n; }
static void reset(int n) { seq = 0; for (int i = 0; i < 8; i++) { while (cx[i].guc_state.requests) { struct i915_request *r = cx[i].guc_state.requests; cx[i].guc_state.requests = r->sched.link; free(r); } memset(&cx[i], 0, sizeof cx[i]); cx[i].guc_id.id = (u32)(5 + i); cx[i].lrc_reg_state = cx[i].regs; guc.context_lookup.c[5 + i] = i < n ? &cx[i] : NULL; }
	dev.runtime_pm.d = 0; gt.i915 = &dev; guc.gt = &gt; memset(xg_aging, 0, sizeof xg_aging); xg_aging[0].guc = &guc; jiffies = 5000000; gt.e.now = ~0u; xg_aging_raised = xg_aging_spared = 0; }
/* 1 ms: the best band's contexts take turns; a context's GPU time is saved when it leaves the GPU */
static int turn; static void step(void) { static u32 ran[8]; int best = -1; for (int k = 1; k <= 8; k++) { int i = (turn + k) % 8; if (guc.context_lookup.c[5 + i] && cx[i].guc_state.requests && (best < 0 || cx[i].guc_state.prio < cx[best].guc_state.prio)) best = i; }
	if (best != turn) cx[turn].regs[CTX_TIMESTAMP] = ran[turn]; gt.e.now = best < 0 ? ~0u : cx[best].guc_id.id; jiffies++;
	if (best >= 0) { turn = best; ran[best] += 19200; struct i915_request *r = cx[best].guc_state.requests; if (--r->left <= 0) { cx[best].guc_state.requests = r->sched.link; cx[best].guc_state.prio_count[r->guc_prio]--; update_context_prio(&cx[best]); free(r); } }
	if (jiffies % 100 == 0) xg_aging_worker(&xg_aging[0].work.work); }
static int bad, checks; static void is(const char *w, long got, int ok) { checks++; if (!ok) { bad++; printf("WRONG %s: %ld\n", w, got); } }
/* five programs with eight requests of `ms` each always queued, in band hp; a light one asks for 2 ms in band 2 and waits for it. Its longest wait after the first 5 s */
static long light(int fair, int hp, int ms, long *mean) { reset(6); xg_aging_fair = fair; long worst = 0, sum = 0, n = 0; unsigned long t = jiffies; for (int i = 1; i < 6; i++) while (queued(&cx[i]) < 8) add(&cx[i], hp, ms); add(&cx[0], 2, 2);
	for (int k = 0; k < 40000; k++) { step(); for (int i = 1; i < 6; i++) while (queued(&cx[i]) < 8) add(&cx[i], hp, ms); if (!queued(&cx[0]) && jiffies % 50 == 0) { add(&cx[0], 2, 2); t = jiffies; } if (queued(&cx[0]) && k > 5000 && (long)(jiffies - t) > worst) worst = (long)(jiffies - t); if (queued(&cx[0]) == 0 && k > 5000) { n++; } else if (k > 5000) sum++; }
	*mean = 100 * sum / (sum + n); return worst; }
/* a hog in band `hog` that never stops; how long until one request in band `prio` is done */
static long starved(int fair, int hog, int prio) { reset(2); xg_aging_fair = fair; for (int k = 0; k < 3000; k++) { while (queued(&cx[1]) < 4) add(&cx[1], hog, 30); step(); } unsigned long t = jiffies; add(&cx[0], prio, 2); for (int k = 0; k < 20000 && queued(&cx[0]); k++) { while (queued(&cx[1]) < 4) add(&cx[1], hog, 30); step(); } return queued(&cx[0]) ? -1 : (long)(jiffies - t); }
int main(void) { long m, w;
	static const int band[2] = { 2, 3 }, len[3] = { 20, 120, 900 };
	for (int b = 0; b < 2; b++) for (int l = 0; l < 3; l++) { long o = light(0, band[b], len[l], &m), mo = m; w = light(1, band[b], len[l], &m); unsigned long long sp = xg_aging_spared, ra = xg_aging_raised;
		printf("heavy ones in band %d, %3d ms each: the light one waits up to %4ld ms by age (%2ld %% of the time), %3ld ms by service (%2ld %%)\n", band[b], len[l], o, mo, w, m);
		is("light program, by service", w, w >= 0 && w <= 40); if (band[b] == 2 && len[l] > 20) is("by age: the fault is in the model", o, o >= 1500); if (len[l] > 20) is("the heavy ones were seen", (long)sp, sp > 0 && (band[b] == 3 || ra == 0)); }
	/* who really gets nothing still goes up */
	for (int f = 0; f <= 1; f++) { w = starved(f, 1, 2); is("band 2 under a hog in 1", w, w >= 2000 && w <= 2200); w = starved(f, 2, 3); is("band 3 under a hog in 2", w, w >= 200 && w <= 420); w = starved(f, 0, 2); is("never to band 0", w, w == -1); }
	/* the function by itself */
	struct xg_aging_seen s = { 0 }; is("new: the request's age", 0, xg_aging_since(&s, 7, 1, 5, 0, 900, 1000) == 900); is("nothing happened", 0, xg_aging_since(&s, 7, 1, 5, 0, 900, 1100) == 900); is("GPU time", 0, xg_aging_since(&s, 7, 1, 6, 0, 900, 1200) == 1200);
	is("still counts from there", 0, xg_aging_since(&s, 7, 1, 6, 0, 900, 1300) == 1200); is("a request finished", 0, xg_aging_since(&s, 7, 2, 6, 0, 950, 1400) == 1400); is("one that came after the last look", 0, xg_aging_since(&s, 7, 3, 6, 0, 1450, 1500) == 1450);
	is("on the GPU", 0, xg_aging_since(&s, 7, 3, 6, 1, 1450, 1600) == 1600); is("another context", 0, xg_aging_since(&s, 8, 3, 6, 0, 1550, 1700) == 1550);
	unsigned long z = ~0ul - 50; s.ctx = 0; is("the clock wraps", 0, xg_aging_since(&s, 9, 1, 1, 0, z, z + 20) == z && xg_aging_since(&s, 9, 2, 1, 0, z + 100, z + 120) == z + 100);
	printf("%s: %d checks\n", bad ? "FAILED" : "ok", checks); return bad != 0; }

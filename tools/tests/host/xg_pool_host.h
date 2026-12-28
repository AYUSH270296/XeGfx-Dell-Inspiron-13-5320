/* What shim/src/fbsd/xg_vm.c's store of ready pages needs around it on the host: test_xg_pool_dry.sh, test_xg_pool_keep.sh. */
#include <errno.h>
#include <pthread.h>
#include <sched.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "xg_pgstat.h"
typedef unsigned int u_int; typedef unsigned long u_long, vm_paddr_t; typedef int vm_memattr_t;
#include <sys/cdefs.h>
#define ptoa(x) ((u_long)(x) << 12)
#define PG_ZERO 2
#define VM_MEMATTR_DEFAULT 6
#define XG_RUN_PAGES 1
#define cpu_spinwait() sched_yield()
#define atomic_load_int(p) __atomic_load_n(p, __ATOMIC_RELAXED)
#define atomic_load_long(p) __atomic_load_n(p, __ATOMIC_RELAXED)
#define atomic_load_acq_int(p) __atomic_load_n(p, __ATOMIC_ACQUIRE)
#define atomic_store_rel_int(p, v) __atomic_store_n(p, v, __ATOMIC_RELEASE)
#define atomic_store_rel_long(p, v) __atomic_store_n(p, v, __ATOMIC_RELEASE)
struct mtx { pthread_mutex_t m; };
#define mtx_lock(x) pthread_mutex_lock(&(x)->m)
#define mtx_unlock(x) pthread_mutex_unlock(&(x)->m)
struct vm_page { union { vm_paddr_t pa, phys_addr; }; int flags; }; typedef struct vm_page *vm_page_t;
struct xg_vm_run { struct xg_vm_run *pnext; vm_paddr_t pa; u_long npages, nlive; int kind; char *kva; struct xg_vm_run *part, *whole; struct vm_page *pages; };
#define atop(x) ((u_long)(x) >> 12)
#define XG_RUN_PART 5
#define XG_LOOSE_HELPERS_ONLY
#include "xg_loose.h"
struct task { int d; }; struct taskqueue { pthread_mutex_t m; pthread_cond_t c; int n; }; static struct taskqueue tq = { PTHREAD_MUTEX_INITIALIZER, PTHREAD_COND_INITIALIZER, 0 };
static void taskqueue_enqueue(struct taskqueue *q, struct task *t) { (void)t; pthread_mutex_lock(&q->m); q->n = 1; pthread_cond_signal(&q->c); pthread_mutex_unlock(&q->m); }
struct xg_pgstat xg_pgstat[XG_PG_N]; int xg_vm_chunk = 16, xg_vm_guard = 1, xg_vm_dry, xg_vm_keep, xg_vm_loose;	/* loose chunks: test_xg_loose.sh */
unsigned long long xg_pgstat_now(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
static void xg_vm_page_init(vm_page_t m, vm_paddr_t pa, vm_memattr_t a) { (void)a; m->pa = pa; }
static int slow_us, broke; static u_long made, gone;
static struct xg_vm_run *xg_vm_run_alloc(u_long n, vm_paddr_t lo, vm_paddr_t hi, u_long al, u_long bd, vm_memattr_t a, int kind, void *x) {
	(void)lo; (void)hi; (void)al; (void)bd; (void)a; (void)x; if (atomic_load_int(&broke)) return NULL; int us = atomic_load_int(&slow_us); if (us) usleep((unsigned)us);
	struct xg_vm_run *r = calloc(1, sizeof *r); r->npages = n; r->kind = kind; r->kva = malloc(ptoa(n)); memset(r->kva, 0xa5, ptoa(n)); r->pages = calloc(n, sizeof *r->pages); r->pa = (vm_paddr_t)r->kva; for (u_long i = 0; i < n; i++) r->pages[i].pa = r->pa + ptoa(i); __atomic_fetch_add(&made, 1, __ATOMIC_RELAXED); return r; }
static struct xg_vm_run *xg_vm_loose_alloc(u_long n) { (void)n; abort(); }
static void xg_vm_run_destroy_now(struct xg_vm_run *r) { free(r->kva); free(r->pages); free(r); __atomic_fetch_add(&gone, 1, __ATOMIC_RELAXED); }
/* the timer: only noted; the test says when its time has come */
typedef void callout_func_t(void *); struct callout { callout_func_t *f; void *a; long long t; int armed; };
#define SBT_1S (1ll << 32)
#define callout_reset_sbt(c, s, p, fn, arg, fl) ((c)->f = (fn), (c)->a = (arg), (c)->t = (s), (c)->armed++)

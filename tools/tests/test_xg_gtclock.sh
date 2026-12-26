#!/bin/bash
# GT clocks to nanoseconds and back (xkpi/src/i915/intel_gt_clock_utils.c, the code itself): right after 960.8 s of busy time, where
# the old sum wrapped and debug.xegfx_busy stopped, and equal to the old sum before it.
set -euo pipefail
R="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -r "$T"' EXIT; V=${1:-$R/xkpi/src/i915/intel_gt_clock_utils.c}
awk '/^static u64 div_u64_roundup/{p=1} /^u64 intel_gt_ns_to_pm_interval/{exit} p{print}' "$V" > "$T/real.c"
grep -q '^u64 intel_gt_clock_interval_to_ns' "$T/real.c"
cat > "$T/t.c" <<'C'
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64; typedef uint32_t u32; typedef unsigned __int128 u128;
#define NSEC_PER_SEC 1000000000L
struct intel_gt { u32 clock_frequency; };
static u64 div_u64(u64 a, u32 b) { return a / b; }
#include "real.c"
static u64 exact(u64 x, u64 m, u64 d) { return (u64)(((u128)x * m + d - 1) / d); }
int main(void) {
	static const u32 f[] = { 12000000, 12500000, 19200000, 24000000, 25000000, 38400000 }; long bad = 0, n = 0; u64 s = 1;
	for (int i = 0; i < 6; i++) { struct intel_gt gt = { f[i] };
		/* one year of busy time, in steps, and random ones */
		for (int k = 0; k < 400000; k++) { s = s * 6364136223846793005ull + 1442695040888963407ull; u64 c = k < 1000 ? (u64)k : (s >> 8) % ((u64)f[i] * 31536000ull), ns = k < 1000 ? (u64)k : (s >> 8) % (31536000ull * 1000000000ull);
			n += 2; bad += intel_gt_clock_interval_to_ns(&gt, c) != exact(c, NSEC_PER_SEC, f[i]); bad += intel_gt_ns_to_clock_interval(&gt, ns) != exact(ns, f[i], NSEC_PER_SEC); } }
	struct intel_gt gt = { 19200000 }; u64 before = 0; for (u64 t = 900; t < 1100; t++) { u64 ns = intel_gt_clock_interval_to_ns(&gt, t * 19200000); n++; bad += ns != t * 1000000000ull || ns <= before; before = ns; }
	printf("%s: %ld sums, %ld wrong\n", bad ? "FAILED" : "ok", n, bad); return bad != 0;
}
C
cc -O1 -Wall -fsanitize=undefined,address -I"$T" "$T/t.c" -o "$T/t"; "$T/t"

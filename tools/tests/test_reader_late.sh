#!/bin/bash
# When does an app stop leaving its wait to WindowServer? nvmtl_rw_slow() from plugin/xg_readerwait.h, taken from the file as it is.
#   bash tools/tests/test_reader_late.sh
set -euo pipefail
R=$(cd "$(dirname "$0")/../.." && pwd); T=$(mktemp -d "${TMPDIR:-/tmp}/late.XXXXXX")
{ echo '#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>'
sed -n '/^static int nvmtl_rw_slow/,/^}/p' "$R/plugin/xg_readerwait.h"
cat <<'C'
static int bad; static void ok(const char *w, int c) { printf("%s %s\n", c ? "ok  " : "FAIL", w); bad += !c; }
// trips in n layers when `late` in 1000 take over the limit; sorted out by a fixed generator
static int trips(int n, int late, double over) { int s = 0, t = 0; unsigned x = 12345; for (int i = 0; i < n; i++) { x = x * 1103515245u + 12345u; t += nvmtl_rw_slow(&s, (int)((x >> 16) % 1000) < late ? (uint64_t)(12.5e6 * over) : 5000000, 12500000); } return t; }
static int first(double over) { int s = 0; for (int i = 1; i < 100; i++) if (nvmtl_rw_slow(&s, (uint64_t)(12.5e6 * over), 12500000)) return i; return 0; }
int main(void) {
    ok("all in time: never", trips(100000, 0, 1.2) == 0);
    ok("exactly at the limit is in time", first(1.0) == 0);
    ok("one late alone does not stop it", ({ int s = 0; !nvmtl_rw_slow(&s, 13000000, 12500000); }));
    ok("one at over twice the limit stops it at once", first(2.01) == 1);
    ok("all late: stops at the 4th", first(1.2) == 4);
    int a = trips(9000, 100, 1.2), b = trips(9000, 300, 1.2), c = trips(9000, 500, 1.2);
    printf("     stops in 9000 layers: 10%% late %d, 30%% late %d, 50%% late %d\n", a, b, c);
    ok("one in ten late: almost never", a <= 20); ok("three in ten late: often", b >= 60); ok("half late: soon", c >= 500);
    ok("the count never stays below zero", ({ int s = 0; for (int i = 0; i < 50; i++) nvmtl_rw_slow(&s, 1, 12500000); s == 0; }));
    return bad != 0; }
C
} > "$T/t.c"
clang -O1 -Wall -Werror -Wno-gnu-statement-expression "$T/t.c" -o "$T/t" && "$T/t"

#!/bin/bash
# The execbuf timers with the real eb_validate_vmas and xg_eb_mark: the clock is read once for the loop over the buffers, no
# time is lost, errors come back the same, and every name the scripts of g15/ and tools/ read is still in debug.xegfx_eb.
# usage: test_xg_ebtime.sh [another i915_gem_execbuffer.c: only prints its lines, to compare two versions]
set -euo pipefail
R="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -r "$T"' EXIT; I="$R/xkpi/src/i915"
corta() { awk '/^u64 xg_eb_ns\[/{p=1} p{print} p&&/^\/\* <\/wtl> \*\//{exit}' "$1"; awk '/^static int eb_validate_vmas\(/{p=1} p{print} p&&/^}/{exit}' "$1"; }
faz() { cc -std=gnu11 -O1 -g -Wall -Wextra -fsanitize=address,undefined -fno-sanitize-recover=all -I"$T" "$R/tools/tests/host/xg_ebtime_test.c" -o "$T/o"; }
sed '/^#include/d' "$I/xg_ebtime.h" > "$T/xg_ebtime.h"; corta "${1:-$I/i915_gem_execbuffer.c}" > "$T/real.h"
grep -q '^static int eb_validate_vmas' "$T/real.h" && grep -q '^void xg_eb_mark' "$T/real.h" || { echo "not found in the source"; exit 1; }
faz; [ $# = 0 ] || { "$T/o" | grep '^same: ' || true; exit 0; }
"$T/o" | grep -v '^same: '; cp "$T/real.h" "$T/bom.h"; n=0
mut() { sed -E "$2" "$T/bom.h" > "$T/real.h"; cmp -s "$T/bom.h" "$T/real.h" && { echo "the mistake did not go in: $1"; exit 1; }; faz; if "$T/o" > /dev/null 2>&1; then echo "NOT CAUGHT: $1"; exit 1; fi; n=$((n+1)); }
mut "a clock read for each buffer" 's/^(		err = eb_pin_vma.*)$/\1 xg_eb_mark(9, \&xt);/'
mut "the loop is not timed" '/^	xg_eb_mark\(9, /d'
mut "time lost when it fails" '/^			xg_eb_mark\(9, /d'
mut "fences timed apart" 's/^	xg_eb_mark\(9, /	xg_eb_mark(10, /'
mut "a buffer not counted" 's/eb->buffer_count, __ATOMIC/eb->buffer_count - 1, __ATOMIC/'
K="$R/shim/src/xnu/xg_kext.cpp"; N=$(awk '/^xegfx_eb_sysctl\(/{p=1} p&&/name\[24\]/{q=1} q{print} q&&/};/{exit}' "$K" | tr -d '\n' | sed 's/.*= *{//; s/}.*//' | tr -d '" \t' | tr ',' ' ')
set -- $N; [ $# = 24 ] && [ "${10}" = r_pin ] && [ "${11}" = r_fences ] || { echo "the names of debug.xegfx_eb changed: $N"; exit 1; }
for k in lookup reloc submit release r_throttle v_pages; do case " $N " in *" $k "*) ;; *) echo "a script reads $k, which is gone"; exit 1;; esac; done
u=$(grep -rlE '\br_(pin|fences)\b' "$R/g15" "$R/tools" --exclude='*xg_ebtime*' || true); [ -z "$u" ] || { echo "reads r_pin or r_fences, whose meaning changed: $u"; exit 1; }
echo "ok: $n mistakes put in on purpose, all caught; the names the scripts read are there"

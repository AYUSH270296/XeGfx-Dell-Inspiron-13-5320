#!/bin/bash
# Freed pages of kernel memory kept for the next caller (debug.xegfx_vm_kpages; shim/src/fbsd/xg_vm.c, the code itself, with threads):
# no page given to two callers, none lost, zeroed when asked, only plain pages, and with 0 nothing is kept.
set -euo pipefail
R="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -r "$T"' EXIT; V=${1:-$R/shim/src/fbsd/xg_vm.c}; C="$R/tools/tests/host/xg_kpages_test.c"
awk '/^#define XG_VM_KPAGES_MAX/{p=1} p{print} p&&/^kmem_free\(/{f=1} f&&/^}/{exit}' "$V" > "$T/real.c"
grep -q '^kmem_free' "$T/real.c" && grep -q '^xg_vm_kpage_take' "$T/real.c" || { echo "the code was not found"; exit 1; }
F="-std=gnu11 -O1 -g -Wall -Wno-unused-function -I$R/shim/include -fno-sanitize-recover=all"
cc $F -fsanitize=thread -I"$T" "$C" -o "$T/t"; "$T/t"; cc $F -fsanitize=address,undefined -I"$T" "$C" -o "$T/a"; "$T/a" > /dev/null
n=0; mut() { mkdir -p "$T/m"; perl -0pe "$2" "$T/real.c" > "$T/m/real.c"; cmp -s "$T/real.c" "$T/m/real.c" && { echo "the mistake did not go in: $1"; exit 1; }
  cc $F -w -fsanitize=address -I"$T/m" "$C" -o "$T/m/o"; if ( perl -e 'alarm 20; exec @ARGV or die' "$T/m/o" || exit 1 ) > /dev/null 2>&1; then echo "NOT CAUGHT: $1"; exit 1; fi; n=$((n+1)); }
mut "the page stays in its slot" 's/__atomic_exchange_n\(&xg_kpage_slot\[at\], NULL, __ATOMIC_ACQUIRE\)/__atomic_load_n(&xg_kpage_slot[at], __ATOMIC_ACQUIRE)/'
mut "old data in a page asked for zeroed" 's/if \(\(flags & M_ZERO\) != 0\)\n\t\t\tmemset\(\(void \*\)k->kva, 0, size\);/;/'
mut "keeps a page of another kind of memory" 's/pmap_page_get_memattr\(&k->run->pages\[0\]\) != VM_MEMATTR_DEFAULT \|\|//'
mut "gives one to a caller with a limit of address" 's/high == ~\(vm_paddr_t\)0 && //'
mut "keeps a larger piece" 's/k->size != PAGE_SIZE \|\|//'
mut "the structure of the page is not made new" 's/memset\(&k->run->pages\[0\], 0[^\n]*\n//'
mut "goes over the limit" 's/ \|\|\n\t    __atomic_load_n\(&xg_kpage_n, __ATOMIC_RELAXED\) >= __atomic_load_n\(&xg_vm_kpages, __ATOMIC_RELAXED\)//'
echo "ok: $n mistakes put in on purpose, all caught"

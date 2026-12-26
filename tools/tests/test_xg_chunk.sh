#!/bin/bash
# Memory running out while a page or a block of pages enters an object (shim/src/fbsd/xg_vm.c, the code itself): no panic, no page lost or
# given twice, and who asks for a page waits for memory without the lock instead of trying for ever.
set -euo pipefail
R="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -r "$T"' EXIT; V=${1:-$R/shim/src/fbsd/xg_vm.c}; C="$R/tools/tests/host/xg_chunk_test.c"
for f in xg_vm_page_release xg_vm_insert_done xg_vm_remove_done vm_page_iter_insert xg_vm_insert xg_vm_alloc_chunk xg_vm_chunk_fill xg_vm_alloc_wait xg_vm_alloc_obj xg_vm_grab_pflags vm_page_grab_iter; do
  awk -v f="$f" 'index($0, f "(") == 1 && !p {print prev; p=1} p{print} p&&/^}/{exit} {prev=$0}' "$V" > "$T/one"; [ -s "$T/one" ] || { echo "not found: $f"; exit 1; }; cat "$T/one" >> "$T/real.c"; done
F="-std=gnu11 -O1 -g -Wall -Wno-unused-variable -I$R/shim/include -fsanitize=address,undefined -fno-sanitize-recover=all"; cc $F -I"$T" "$C" -o "$T/o"; "$T/o"
n=0; mut() { mkdir -p "$T/m"; sed -E "$2" "$T/real.c" > "$T/m/real.c"; cmp -s "$T/real.c" "$T/m/real.c" && { echo "the mistake did not go in: $1"; exit 1; }
  cc $F -w -I"$T/m" "$C" -o "$T/m/o"; if ( "$T/m/o" || exit 1 ) > /dev/null 2>&1; then echo "NOT CAUGHT: $1"; exit 1; fi; n=$((n+1)); }
mut "goes on after a failure" 's/^			return \(i\);//'; mut "the rest is not given back" 's/xg_vm_page_release\(m \+ k\);.*$/;/'; mut "gives back one too many" 's/for \(u_long k = i; k < np/for (u_long k = i - 1; k < np/'
mut "leaves the first of the rest" 's/for \(u_long k = i; k < np/for (u_long k = i + 1; k < np/'; mut "says it entered" 's/^			n->valid = 0;//'
mut "tries for ever when the tree has no memory" '/^		vm_page_free\(m\);/,/return/{/xg_vm_alloc_wait/d;}'; mut "waits with the lock held" 's/^	VM_OBJECT_WUNLOCK\(object\);//'; mut "waits when told not to" 's/^	if \(\(req & VM_ALLOC_WAITFAIL\) == 0\)/	if (0)/'
mut "the old place of the iterator" 's/^		pctrie_iter_reset\(pages\);$/		;/'
echo "ok: $n mistakes put in on purpose, all caught"

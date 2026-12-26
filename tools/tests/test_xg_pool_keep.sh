#!/bin/bash
# Freed blocks kept above the store's size (debug.xegfx_vm_keep; shim/src/fbsd/xg_vm.c, the code itself, with real threads): always
# zeroed, never over the limit, given back when nobody needed them, no timer at rest; 0 = as before.
set -euo pipefail
R="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -r "$T"' EXIT; V=${1:-$R/shim/src/fbsd/xg_vm.c}; C="$R/tools/tests/host/xg_pool_keep_test.c"
{ awk '/^static struct mtx xg_pool_mtx;/{p=1} /^int$/{h=$0; next} /^xg_vm_pool_set\(/{exit} h!=""{if(p)print h; h=""} p{print}' "$V"
  awk '/^int$/{h=$0; next} /^xg_vm_keep_set\(/{p=1; print h} {h=""} p{print} p&&/^}/{exit}' "$V"; } > "$T/real.c"
grep -q '^xg_vm_pool_looked' "$T/real.c" && grep -q '^xg_vm_keep_set' "$T/real.c" || { echo "the code was not found"; exit 1; }
F="-std=gnu11 -O1 -g -Wall -Wno-unused-function -I$R/shim/include -I$R/tools/tests/host -fno-sanitize-recover=all"
echo "race:xg_vm_pool_wait" > "$T/s"
cc $F -fsanitize=thread -I"$T" "$C" -o "$T/t" & a=$!; cc $F -fsanitize=address,undefined -I"$T" "$C" -o "$T/a" & b=$!; wait $a; wait $b
TSAN_OPTIONS="suppressions=$T/s print_suppressions=0" "$T/t"; "$T/a" > /dev/null
mut() { local d="$T/m$1"; mkdir -p "$d"; perl -0pe "$3" "$T/real.c" > "$d/real.c"; if cmp -s "$T/real.c" "$d/real.c"; then echo "the mistake did not go in: $2"; return 1; fi
  cc $F -w -fsanitize=address -I"$d" "$C" -o "$d/o"; if ( perl -e 'alarm 25; exec @ARGV or die' "$d/o" || exit 1 ) > /dev/null 2>&1; then echo "NOT CAUGHT: $2"; return 1; fi; }
p=(); 
mut 1 "keeps with the switch off" 's/\+ xg_pool_keep_runs\(\)\) \{\n\t\tr->pnext/+ 32) {\n\t\tr->pnext/' & p+=($!)
mut 2 "never gives back" 's/xg_pool_give = idle > cap \? idle - cap : 0;/xg_pool_give = 0;/' & p+=($!)
mut 3 "gives back what was in use" 's/idle = xg_pool_least < n \? xg_pool_least : n;/idle = n;/' & p+=($!)
mut 4 "the timer goes on at rest" 's/if \(xg_pool_looking \|\| n <= xg_pool_cap_runs\(\)\)/if (xg_pool_looking)/; s/if \(n - xg_pool_give > cap\) \{/if (1) {/' & p+=($!)
mut 5 "gives below the size of the store" 's/\t\tif \(xg_pool_give > 0 && xg_pool_nclean \+ xg_pool_ndirty <= xg_pool_cap_runs\(\)\)\n[^\n]*\n//' & p+=($!)
mut 6 "a freed block handed out with its old data" 's/if \(dirty\) \{\n\t\tmemset[^\n]*\n/if (dirty) {\n/' & p+=($!)
for i in "${p[@]}"; do wait "$i"; done
echo "ok: 6 mistakes put in on purpose, all caught"

#!/bin/bash
# The store of ready pages when it runs dry (shim/src/fbsd/xg_vm.c, the code itself, with real threads): with debug.xegfx_vm_dry the caller
# gets a whole zeroed block and never waits past the limit; a thread that does not deliver is left alone for a while; 0 = as before.
set -euo pipefail
R="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -r "$T"' EXIT; V=${1:-$R/shim/src/fbsd/xg_vm.c}; C="$R/tools/tests/host/xg_pool_dry_test.c"
awk '/^static struct mtx xg_pool_mtx;/{p=1} /^int$/{h=$0; next} /^xg_vm_pool_set\(/{exit} h!=""{if(p)print h; h=""} p{print}' "$V" > "$T/real.c"
grep -q '^xg_vm_pool_wait' "$T/real.c" && grep -q '^xg_vm_pool_work' "$T/real.c" || { echo "the code was not found"; exit 1; }
F="-std=gnu11 -O1 -g -Wall -Wno-unused-function -I$R/shim/include -I$R/tools/tests/host -fno-sanitize-recover=all"
# the wait looks at the two counts without the lock, on purpose: only a hint, the take itself locks
echo "race:xg_vm_pool_wait" > "$T/s"
cc $F -fsanitize=thread -I"$T" "$C" -o "$T/t"; TSAN_OPTIONS="suppressions=$T/s print_suppressions=0" "$T/t"; cc $F -fsanitize=address,undefined -I"$T" "$C" -o "$T/a"; "$T/a" > /dev/null
n=0; mut() { mkdir -p "$T/m"; perl -0pe "$2" "$T/real.c" > "$T/m/real.c"; cmp -s "$T/real.c" "$T/m/real.c" && { echo "the mistake did not go in: $1"; exit 1; }
  cc $F -w -fsanitize=address -I"$T/m" "$C" -o "$T/m/o"; if ( perl -e 'alarm 20; exec @ARGV or die' "$T/m/o" || exit 1 ) > /dev/null 2>&1; then echo "NOT CAUGHT: $1"; exit 1; fi; n=$((n+1)); }
mut "a freed block handed out with its old data" 's/if \(dirty\) \{\n\t\tmemset[^\n]*\n/if (dirty) {\n/'
mut "the freed block stays in the list" 's/xg_pool_dirty = r->pnext;\t[^\n]*\n/;\n/'
mut "waits for ever" 's/while \(xg_pgstat_now\(\) - t0 < XG_VM_DRY_NS\)/while (1)/'
mut "waits again at once after giving up" 's/__atomic_store_n\(&xg_pool_rest[^\n]*\n//'
mut "does it with the switch off" 's/\(atomic_load_int\(&xg_vm_dry\) != 0 \|\| atomic_load_int\(&xg_vm_keep\) != 0 \|\| xg_pool_loose\) &&//'
echo "ok: $n mistakes put in on purpose, all caught"

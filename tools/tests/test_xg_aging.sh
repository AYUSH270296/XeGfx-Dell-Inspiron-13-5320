#!/bin/bash
# Which waiting GPU contexts go up a priority band (xg_aging_worker of xkpi/src/i915/intel_guc_submission.c, the code itself, in a simulated
# GPU): a light program next to five heavy ones, and one that a higher band really keeps out.
set -euo pipefail
R="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -r "$T"' EXIT; V=${1:-$R/xkpi/src/i915/intel_guc_submission.c}; C="$R/tools/tests/host/xg_aging_test.c"
{ awk '/^#define XG_AGING_PERIOD/{p=1} /^static void guc_enable_busyness_worker/{exit} p{print}' "$V"
  awk '/^static void xg_aging_worker/{p=1} p{print} p&&/^}/{exit}' "$V"; } > "$T/real.c"
grep -q 'xg_aging_since' "$T/real.c" && grep -q '^unsigned long long xg_aging_raised' "$T/real.c" || { echo "the code was not found"; exit 1; }
F="-std=gnu11 -O1 -g -Wall -Wno-unused-function -I$R/shim/include -fsanitize=address,undefined -fno-sanitize-recover=all"
cc $F -I"$T" "$C" -o "$T/t"; "$T/t"
mut() { local d="$T/m$1"; mkdir -p "$d"; cp "$T/real.c" "$d/"; cp "$R/shim/include/xg_aging.h" "$d/"; perl -0pi -e "$3" "$d/real.c" "$d/xg_aging.h"; if cmp -s "$T/real.c" "$d/real.c" && cmp -s "$R/shim/include/xg_aging.h" "$d/xg_aging.h"; then echo "the mistake did not go in: $2"; return 1; fi
  cc -I"$d" $F -w "$C" -o "$d/o"; if ( perl -e 'alarm 25; exec @ARGV or die' "$d/o" || exit 1 ) > /dev/null 2>&1; then echo "NOT CAUGHT: $2"; return 1; fi; }
p=()
mut 1 "GPU time does not count as service" 's/ \|\| s->ran != ran//' & p+=($!)
mut 2 "nobody goes up any more" 's/if \(fair && !time_after\(jiffies, since \+ limit\)\)/if (fair)/' & p+=($!)
mut 3 "being on the GPU does not count" 's/else if \(on_gpu\)\n\t\ts->since = now;/else if (0)\n\t\t;/' & p+=($!)
mut 4 "a finished request does not count" 's/s->seqno != seqno \|\| //' & p+=($!)
mut 5 "the switch does nothing" 's/if \(fair && !looked\)/if (0)/; s/if \(fair && !time/if (0 && !time/' & p+=($!)
mut 6 "a late request counts from the look" 's/> 0 \? emitted : now/> 0 ? now : now/' & p+=($!)
for i in "${p[@]}"; do wait "$i"; done
echo "ok: 6 mistakes put in on purpose, all caught"

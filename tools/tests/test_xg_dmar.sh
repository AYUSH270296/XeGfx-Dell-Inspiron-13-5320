#!/bin/bash
# Which VT-d unit covers the iGPU (shim/include/xg_dmar.h, the code itself), and that XeGfx declines only when that unit translates.
set -euo pipefail
R="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -r "$T"' EXIT; F="-std=gnu11 -O1 -g -Wall -Wextra -Werror"; C="$R/tools/tests/host/xg_dmar_test.c"
cc $F -fsanitize=address,undefined -fno-sanitize-recover=all -I"$R/shim/include" "$C" -o "$T/o"; "$T/o"
n=0; mut() { sed -E "$2" "$R/shim/include/xg_dmar.h" > "$T/xg_dmar.h"; cmp -s "$T/xg_dmar.h" "$R/shim/include/xg_dmar.h" && { echo "the mistake did not go in: $1"; exit 1; }
  cc -std=gnu11 -O1 -w -fsanitize=address,undefined -fno-sanitize-recover=all -I"$T" "$C" -o "$T/m"; if ( "$T/m" || exit 1 ) > /dev/null 2>&1; then echo "NOT CAUGHT: $1"; exit 1; fi; n=$((n+1)); }
mut "any function" 's/ && t\[q \+ 7\] == func//'; mut "any bus" 's/ && t\[q \+ 5\] == bus//'; mut "a path of two steps" 's/ && sl == 8 / /'; mut "a bridge too" 's/t\[q\] == 1 && //'
mut "any segment" 's/ \|\| xg_dmar_get\(t \+ p \+ 6, 2\) != 0//'; mut "reads past the table" 's/ \|\| l > len - p//'; mut "the unit for all wins" 's/^			continue;	.. its scope.*$/			break;/'; mut "nothing there counts as on" 's/gsts != 0xffffffffu && //'
echo "ok: $n mistakes put in on purpose, all caught"

#!/bin/bash
# The backlight over the eDP AUX channel (kexts/XeGfxIntelFB/xifb_auxbl.h) against a model of the panel, then the same with a mistake
# planted in a copy of the header, which must fail each time. No kernel, no display.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); FB="$HERE/../../kexts/XeGfxIntelFB"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; R=0
CXX=${CXX:-/usr/bin/clang++}
"$CXX" -std=c++17 -Wall -Wextra -fsanitize=address,undefined -I"$FB" "$HERE/host/xifb_auxbl_test.cpp" -o "$T/t" && "$T/t" || R=1
plant() { # name, sed expression
    mkdir "$T/$1"; cp "$FB/xifb_vbt.h" "$T/$1/"; sed -E "$2" "$FB/xifb_auxbl.h" > "$T/$1/xifb_auxbl.h"
    if cmp -s "$FB/xifb_auxbl.h" "$T/$1/xifb_auxbl.h"; then echo "FAIL planted: $1 changes nothing"; return 1; fi
    "$CXX" -std=c++17 -I"$T/$1" "$HERE/host/xifb_auxbl_test.cpp" -o "$T/$1/t" || { echo "FAIL planted: $1 does not build"; return 1; }
    if "$T/$1/t" > "$T/$1/out"; then echo "FAIL planted: $1 was not noticed"; return 1; fi
    echo "ok   planted: $1 is noticed"
}
P=()
plant no-wait 's/a\.ms\(wait\); helloMs = wait;//' & P+=($!)
plant control-first 's/^( *)ok &= nits\(a, v\); level = v; sets\+\+;$/\1level = v; sets++;/; s/^( *)(if \(!had \|\| n != c\) ok &= put\(a, 0x344, n\);)$/\1\2 ok \&= nits(a, v);/' & P+=($!)
plant exact-level 's/<= 2 \+ v \/ 16/== 0/' & P+=($!)
plant no-check 's/on = took\(a, v\);/on = true;/' & P+=($!)
plant never-late 's/ && spare && a\.rd/ \&\& false \&\& a.rd/' & P+=($!)
plant for-ever 's/spare--; late\+\+;/late++;/' & P+=($!)
plant bit7-always-out 's/noSdp \|\| !\(caps\[1\] & 0x40\)/true/' & P+=($!)
plant mute-four-times 's/^( *)if \(!here && !had\).*$/\1(void)here;/' & P+=($!)
plant lit-at-zero 's/v < min \? min : v > max/v > max/' & P+=($!)
for p in "${P[@]}"; do wait "$p" || R=1; done
[ $R = 0 ] && echo "all ok" || echo FAILED; exit $R

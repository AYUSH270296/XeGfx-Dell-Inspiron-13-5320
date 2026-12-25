#!/bin/bash
# What a sleep with the power cut takes from the panel's side (kexts/XeGfxIntelFB/xifb_lost.h) against a model of the registers;
# then the same with a mistake planted in a copy of the header, which must fail each time; then the display 13 sequence that
# calls it, and the order of the calls in panelUp(). No kernel, no display.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); FB="$HERE/../../kexts/XeGfxIntelFB"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
CXX=${CXX:-/usr/bin/clang++}; F="-std=c++17 -Wall -Wextra -fsanitize=address,undefined"; R=0
"$CXX" $F -I"$FB" "$HERE/host/xifb_lost_test.cpp" -o "$T/t" && "$T/t" || R=1
plant() { # name, sed expression
    mkdir "$T/$1"; sed -E "$2" "$FB/xifb_lost.h" > "$T/$1/xifb_lost.h"
    if cmp -s "$FB/xifb_lost.h" "$T/$1/xifb_lost.h"; then echo "FAIL planted: $1 changes nothing"; return 1; fi
    "$CXX" -std=c++17 -I"$T/$1" "$HERE/host/xifb_lost_test.cpp" -o "$T/$1/t" || { echo "FAIL planted: $1 does not build"; return 1; }
    if "$T/$1/t" > "$T/$1/out"; then echo "FAIL planted: $1 was not noticed"; return 1; fi
    echo "ok   planted: $1 is noticed"
}
P=()
plant one-lane '/TX_DW8/s/0x1626a0/0x1628a0/' & P+=($!)
plant init-first '/kXifbPhy\[\] = \{/a\
    { 0x162100, 0x162100, 1u << 31 },
' & P+=($!)
plant forgotten-reference 's/, \{ 0x162128, 0x162128, ~0u \}//' & P+=($!)
plant whole-register 's/\(h\.rd\(kXifbPhy\[i\]\.from\) & ~kXifbPhy\[i\]\.mask\) \| p\.v\[i\]/p.v[i]/' & P+=($!)
plant always-write 's/if \(lost & \(1u << i\)\) h\.wr/h.wr/' & P+=($!)
plant zero-kept 's/if \(period\) s\.period/s.period/' & P+=($!)
plant pwm-running 's/if \(c & \(1u << 31\)\) h\.wr\(pwm, c & ~\(1u << 31\)\);//' & P+=($!)
plant power-bits 's/\(c & ~kXifbPpCycle\) \| s\.cycle/s.cycle/' & P+=($!)
plant phy-any-field 's/ \|\| \(h\.rd\(kXifbPhyInit\) & \(1u << 31\)\)\) return 0;/) return 0;/' & P+=($!)
plant cut-always 's/^    return \(p\.held && !\(h\.rd/    return true || (p.held \&\& !(h.rd/' & P+=($!)
for p in "${P[@]}"; do wait "$p" || R=1; done
"$CXX" -std=c++17 "$HERE/../../g15/teste_dc13.cpp" -o "$T/dc13" && "$T/dc13" || R=1
# panelUp(): each of these must be there once and after the one before
awk '/^    bool panelUp\(\) \{/ { on = 1 } on { print } on && /^    }$/ { exit }' "$FB/intelfb.cpp" > "$T/up"
L=0
for s in 'const bool cut = fLostPhy || xifbPowerCut(lost' 'xifbPhyRestore(lost' 'wr(pllEn(s.dpll), rd(pllEn(s.dpll)) | (1u << 27))' 'xifbPpsRestore(lost' '~4u) | 1u | 2u)' 'linkTrain()' 'wr(XIFB_TRANSCONF, s.conf)' \
         'const bool cur = cut && (gRestore & 4) && lostCursor()' 'xifbPwmRestore(lost' 'wr(fBlCtl + 8, s.blduty)' 'wr(fBlCtl, s.blctl)'; do
    N=$(grep -nF "$s" "$T/up" | cut -d: -f1); case $N in ''|*[!0-9]*) echo "FAIL panelUp: '$s' found on lines '$N'"; R=1; continue;; esac
    [ "$N" -gt "$L" ] || { echo "FAIL panelUp: '$s' comes too early"; R=1; }; L=$N
done
[ $R = 0 ] && echo "all ok" || echo FAILED; exit $R

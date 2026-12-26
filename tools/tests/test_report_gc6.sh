#!/bin/bash
# tools/report.sh with a pretended NVRM: what its GC6 part shows, and that nothing personal gets out, whatever the Mac is called. Nothing on this machine is changed.
set -u
R=$(cd "$(dirname "$0")/../.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir "$T/bin"; bad=0
stub() { printf '#!/bin/bash\nT=%s\n%s\n' "$T" "$2" > "$T/bin/$1"; chmod 755 "$T/bin/$1"; }
stub ioreg 'case "$*" in *NVRMGC6Status*) cat "$T/status" 2>/dev/null;; *NVRMGpuPowerProvider*) cat "$T/owner" 2>/dev/null;; *IOPCIDevice*) echo "      \"vendor-id\" = <$(cat "$T/vendor")>";; esac'
stub sysctl 'case "$*" in "-n kern.bootargs") echo "keepsyms=1 nvrmgc6=1 serial=C02SECRET nvregdwords=A=1;B=2 -nvoff";; "-n hw.model") echo MacBookPro16,1;; "-n machdep.cpu.brand_string") cat "$T/cpu" 2>/dev/null;; -a) echo "debug.nvrm_gc6_x: 3";; esac'
stub nvram 'printf "nvrm-gc6-starts\t%%01\n"'
stub hostname 'cat "$T/host" 2>/dev/null'; stub id 'cat "$T/user" 2>/dev/null || /usr/bin/id "$@"'
for c in kmutil sw_vers; do stub $c :; done; stub system_profiler '[ ! -f "$T/status" ] || sed -i "" "s/\"gc6\"/\"active\"/" "$T/status"   # wakes the GPU'
sed -e "s#^export PATH=.*#export PATH=$T/bin:/usr/bin:/bin:/usr/sbin:/sbin#" -e "s#/Library/#$T/Library/#g" "$R/tools/report.sh" > "$T/report.sh"
L=$T/Library/XeGfx-G15; mkdir -p "$L/logs/1" "$T/Library/Extensions/NVRM.kext/Contents/MacOS"; echo "x NVRMGC6Status" > "$T/Library/Extensions/NVRM.kext/Contents/MacOS/NVRM"; echo "nvrm-gc6-starts" > "$L/guarda.sh"
printf '10:00:00 boot-args: serial=C02SECRET\n10:01:00 GC6 CONFIRMADO (%%00)\n10:03:00 CONFIRMADO: 3 min\n10:09:00 guardas: serial=C02SECRET\n' > "$L/logs/1/guarda.log"
has() { if grep -qF -- "$2" "$T/out"; then echo "ok: $1"; else echo "BAD: $1: no '$2'"; bad=1; fi; }
no() { if grep -qF -- "$2" "$T/out"; then echo "BAD: $1: '$2' is there"; bad=1; else echo "ok: $1"; fi; }
echo de100000 > "$T/vendor"
echo "      \"NVRMGC6Status\" = {\"State\"=\"gc6\",\"Cut\"=\"unavailable\",\"CutWhy\"=\"no _PR3 for $(id -un) at /Users/$(id -un)/x A1B2C3D4-1111-2222-3333-444455556666\",\"Entries\"=4,\"Failures\"=1,\"CutResource\"=\"PXP1\"}" > "$T/status"
echo "+-o OwnFan  <class OwnFan, id 0x1, registered>" > "$T/owner"
bash "$T/report.sh" > "$T/out" 2>&1
has "state, counters and reason" '"State"="gc6","Cut"="unavailable","CutWhy"="no _PR3'; has "failures" '"Failures"=1'; has "the power resource" '"CutResource"="PXP1"'
has "kext, guard and count" 'NVRM with GC6: yes | start guard: yes | nvrm-gc6-starts: %01'; has "its boot arguments, no others" 'boot args: nvrmgc6=1 nvregdwords=A=1;B=2 -nvoff'
has "the start guard" 'start guard: xegfx-boot-starts %01, xeintelfb-starts %01 | last word: 10:03:00 CONFIRMADO: 3 min'
has "another owner" 'power switched by: OwnFan'; has "the guard's word" 'guard: 10:01:00 GC6 CONFIRMADO'; has "the counters of NVRM" 'debug.nvrm_gc6_x: 3'
no "no serial" C02SECRET; no "no user" "$(id -un)"; no "no UUID" A1B2C3D4
rm "$T/status" "$T/owner"; bash "$T/report.sh" > "$T/out" 2>&1; has "a driver that says nothing" 'status: none'; no "nobody else" 'power switched by'
echo 86800000 > "$T/vendor"; bash "$T/report.sh" > "$T/out" 2>&1; no "no NVIDIA GPU, no section" GC6
# the name of the Mac and of its user: none, very short, a word that is also part of a model, and one with a dot
rep() { printf %s "$1" > "$T/host"; printf %s "$2" > "$T/user"; echo "$3" > "$T/cpu"; bash "$T/report.sh" > "$T/out" 2>&1; }
rep "" ann "x"; has "a Mac without a name still reports" 'model    MacBookPro16,1 | x'
rep Mac ann "Mac Mac MAC. ann Ann, anna Mac"; has "a Mac called Mac" 'model    MacBookPro16,1 | <host> <host> <host>. <user> <user>, anna <host>'
rep a.b-c x9 "a.b-c a-b-c x9"; has "a dot is a dot or like one, two letters stay" '| <host> <host> x9'
rep Mac ann "00:11:22:33:44:55 /Users/ann/x"; has "the other marks stay whole" '| <mac> /Users/<user>/x'
[ "$bad" = 0 ] && echo "all ok"; exit $bad

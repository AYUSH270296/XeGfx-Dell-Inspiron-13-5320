#!/bin/bash
# The GC6 part of g15/guarda.sh, run whole, in pretended time and with a pretended NVRM and NVRAM. Nothing on this machine is asked or changed.
set -u
R=$(cd "$(dirname "$0")/../.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir "$T/bin"; N=0
stub() { printf '#!/bin/bash\nnow=$(<"$W/now")\n%s\n' "$2" > "$T/bin/$1"; chmod 755 "$T/bin/$1"; }   # W: the folder of one case
stub sysctl 'case "$2" in kern.bootargs) cat "$W/args";; debug.xeaccel_iop_ok) echo 900;; esac'
stub pgrep '[ -f "$W/restless" ] && echo "$now" || { [ "$now" -ge 10 ] && echo 77; }'   # WindowServer appears at 10 s; restless: another one at each look
stub nvram 'case "$1" in nvrm-gc6-starts=*) echo "$now" >> "$W/writes"; echo "${1#*=}" > "$W/count";; nvrm-gc6-starts) [ -f "$W/count" ] && printf "nvrm-gc6-starts\t%s\n" "$(<"$W/count")";; esac'
# the status file has lines "<from second> <the dictionary>"; the last one that applies is shown as ioreg shows it
stub ioreg 'case "$*" in *NVRMGC6Status*) awk -v n="$now" "\$1<=n{l=\$0} END{sub(/^[0-9]+ /,\"\",l); if (l!=\"\") print \"      \\\"NVRMGC6Status\\\" = {\" l \"}\"}" "$W/status";; esac'
for c in kmutil dmesg launchctl sync; do stub $c :; done
# only its folder and its clock are replaced: a sleep moves the time on, and at the second in "end" the Mac is gone
sed -e "s#^export PATH=.*#export PATH=$T/bin:/usr/bin:/bin:/usr/sbin:/sbin; tick() { SECONDS=\$((SECONDS + \$1)); echo \$SECONDS > \$W/now; [ \$SECONDS -lt \$(<\$W/end) ] || kill -9 \$\$; }#" \
    -e "s#/Library/XeGfx-G15#\$W/lib#g" -e 's/seq 1 720/seq 1 60/' -e 's/sleep \([0-9][0-9]*\)/tick \1/g' "$R/g15/guarda.sh" > "$T/guarda.sh"
grep -q 'tick 5' "$T/guarda.sh" && ! grep -q '^[^#]*sleep' "$T/guarda.sh" || { echo "the clock was not replaced"; exit 1; }
st() { echo "$1 \"Wanted\"=Yes,\"State\"=\"$2\",\"Cut\"=\"yes\",\"CutWhy\"=\"\",\"CutNow\"=No,\"Entries\"=$3,\"Exits\"=$4,\"Failures\"=0,\"Cuts\"=$3,\"CutBusy\"=0,\"BackMs\"=1200,\"HeldOff\"=${5:-No},\"Why\"=\"\""; }
# one <name> <when it was confirmed: a-b seconds, or never> <boot args> <count before> <end> <flags...>
one() { local name=$1 want=$2 args=$3 got ok=; echo 0 > "$W/now"; echo "$3" > "$W/args"; [ "$4" = none ] || echo "$4" > "$W/count"; echo "$5" > "$W/end"; mkdir "$W/lib"
  shift 5; while [ $# -gt 0 ]; do case $1 in probe) touch "$W/lib/sem-sonda";; *) touch "$W/$1";; esac; shift; done
  { bash "$T/guarda.sh" > "$W/out" 2>&1; } 2>/dev/null; got=$(cat "$W/writes" 2>/dev/null | tr '\n' ' ')
  case $want in never|nothing) [ -z "$got" ] && ok=1;; *) [ "$(echo $got | wc -w)" -eq 1 ] && [ $got -ge "${want%-*}" ] && [ $got -le "${want#*-}" ] && [ "$(<"$W/count")" = %00 ] && ok=1;; esac
  [ "$want" = nothing ] && [ -e "$W/lib/logs" ] && ok=
  if [ -n "$ok" ] && [ ! -s "$W/out" ]; then echo "ok: [$args] $name"; else echo "BAD: [$args] $name: written at '$got', expected $want; $(head -3 "$W/out")"; fi; }
t() { N=$((N + 1)); export W=$T/$(printf %03d $N); mkdir "$W"; cat > "$W/status"; one "$@" > "$W/said" 2>&1 & }   # the status comes on stdin
awake() { st 0 active 0 0; }; asleep() { awake; st 100 gc6 1 0; }; cycle() { asleep; st 130 active 1 1; }; lost() { awake; st 40 lost 2 1; }; held() { st 0 off 0 0 Yes; }
for a in "nvrmgc6=1" "-xegfxteste xegfxboot=1 nvrmgc6=1" "nvrmgc6=2"; do
  t "in and back once" 130-140 "$a" %01 1500 < <(cycle)
  t "never goes in" 185-200 "$a" %01 1500 < <(awake)
  t "asleep, and it never comes back" 185-200 "$a" %01 1500 < <(asleep)
  t "shut down while asleep, a minute after it went in" never "$a" %01 165 < <(asleep)
  t "lost after a long sleep: confirmed before that" 185-200 "$a" %01 1500 < <(asleep; st 1200 lost 1 1)
  t "back while the desktop is still coming up" 70-80 "$a" %01 900 < <(st 0 active 2 2)
  t "held off: the count stays" never "$a" %01 900 < <(held)
  t "the GPU did not come back" never "$a" %01 900 < <(lost)
  t "confirmed already: nothing written" never "$a" %00 900 < <(cycle)
  t "no count: nothing written" never "$a" none 900 < <(cycle)
  t "a driver without GC6" never "$a" %01 900 < /dev/null
  t "WindowServer keeps dying" never "$a" %01 900 restless < <(cycle)
  t "restarted two minutes after the desktop" never "$a" %01 130 < <(awake)
  t "GC6 refused by RM" 185-200 "$a" %01 900 < <(st 0 off 0 0)
done
t "with the probes off once XeGfx is confirmed" 185-260 "-xegfxteste xegfxboot=1 nvrmgc6=1" %01 1500 probe < <(asleep; st 1200 active 1 1)
for a in "keepsyms=1" "nvrmgc6=0" "xnvrmgc6=1" "nvrmgc6=10"; do t "without the argument: nothing at all" nothing "$a" %01 900 < <(cycle); done
t "XeGfx without GC6: the count is not touched" never "-xegfxteste xegfxboot=1" %01 900 < <(cycle)
wait; cat "$T"/[0-9]*/said; n=$(cat "$T"/[0-9]*/said | grep -c '^ok'); [ "$n" = "$N" ] && echo "all ok ($n)"; [ "$n" = "$N" ]

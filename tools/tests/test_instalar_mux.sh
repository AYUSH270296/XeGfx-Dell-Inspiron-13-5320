#!/bin/bash
# g15/instalar.sh mux and mux-voltar in a pretended /Library: the collection and the signing are stand-ins that can fail. Nothing on this machine is asked or changed.
set -u
R=$(cd "$(dirname "$0")/../.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0
# this package's two binaries and an earlier one's: any Mach-O files do, the NVRMFBs with the arguments only ours have
KEXTS=$T/new; mkdir -p "$KEXTS" "$T/old"; cp /bin/cp "$KEXTS/NVRM"; cp /bin/mv "$KEXTS/NVRMFB"; cp /bin/ln "$T/old/NVRM"; cp /bin/mkdir "$T/old/NVRMFB"
for f in "$KEXTS/NVRMFB" "$T/old/NVRMFB"; do chmod u+w "$f"; printf 'nvfbmuxpanel' >> "$f"; done; chmod u+w "$KEXTS/NVRM" "$T/old/NVRM"; printf 'nvrmmux nvrmgc6' >> "$KEXTS/NVRM"; printf 'nvrmmux' >> "$T/old/NVRM"; cp "$R/g15/guarda.sh" "$T/"
lib() { /usr/libexec/PlistBuddy -c "Print :OSBundleLibraries:$1" "$T/L/Extensions/NVRM.kext/Contents/Info.plist" 2>/dev/null; }
awk -v T="$T" '/^case "\$ACAO" in/ { print "EXT=" T "/L/Extensions; GB=" T "/L/GPU; BASE=" T "/L/XeGfx; KC=" T "/L/aux.kc; NG=$BASE/nullmoth-antes; NMV=" T "/L/driver-version; FORA=$BASE/retirados/$RANDOM$RANDOM; PACOTE=" T "/P"
  print "install() { while [ $# -gt 2 ]; do shift; case $1 in */*.sh) cp \"$1\" \"$BASE/\";; esac; done; }"
  print "nvram() { echo \"$*\" >> " T "/nvram; case $1 in *=*) echo \"${1#*=}\" > " T "/count;; nvrm-gc6-starts) [ ! -f " T "/count ] || printf \"nvrm-gc6-starts\\t%s\\n\" \"$(cat " T "/count)\";; esac; }; sysctl() { cat " T "/args; }"
  print "raiz() { :; }; confere_pacote() { :; }; confere_assina() { :; }; sync() { :; }"
  print "assina_itens() { [ \"${FALHA:-}\" != assina ]; }; monta() { [ \"${FALHA:-}\" != monta ] || return 1; cat \"$EXT\"/*.kext/Contents/MacOS/* | shasum > \"$3\"; }" } { print }' "$R/g15/instalar.sh" > "$T/instalar.sh"
base() { rm -rf "$T/L" "$T/P" "$T/count" "$T/nvram"; echo "keepsyms=1" > "$T/args"; mkdir -p "$T/L/Extensions" "$T/L/XeGfx" "$T/P/nullmoth-mux"; local k; cp "$KEXTS/NVRM" "$KEXTS/NVRMFB" "$T/P/nullmoth-mux/"
  printf '{"OSBundleLibraries": {"com.apple.kpi.bsd": "8.0", "com.apple.driver.AppleACPIPlatform": "6.1"}}' | plutil -convert xml1 -o "$T/P/nullmoth-mux/NVRM-Info.plist" -
  for k in NVRM NVRMFB NVAccel; do mkdir -p "$T/L/Extensions/$k.kext/Contents/MacOS"; cp /bin/ls "$T/L/Extensions/$k.kext/Contents/MacOS/$k"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string com.nullmoth.$k" "$T/L/Extensions/$k.kext/Contents/Info.plist" >/dev/null
    /usr/libexec/PlistBuddy -c "Add :OSBundleLibraries:com.apple.kpi.bsd string 8.0.0" "$T/L/Extensions/$k.kext/Contents/Info.plist" >/dev/null; done
  mkdir -p "$T/L/Extensions/XeGfx.kext/Contents/MacOS"; echo x > "$T/L/Extensions/XeGfx.kext/Contents/MacOS/XeGfx"
  echo 3.4.1 > "$T/L/driver-version"; cat "$T/L/Extensions"/*.kext/Contents/MacOS/* | shasum > "$T/L/aux.kc"; }
soma() { ( cd "$T/L" && find Extensions aux.kc -type f | sort | xargs shasum | shasum | cut -c1-12 ); }
run() { bash "$T/instalar.sh" "$@" > "$T/out" 2>&1; }
ok() { if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "BAD: $1 ($2, expected $3)"; tail -3 "$T/out"; bad=1; fi; }
ours() { cmp -s "$T/L/Extensions/NVRM.kext/Contents/MacOS/NVRM" "$KEXTS/NVRM" && cmp -s "$T/L/Extensions/NVRMFB.kext/Contents/MacOS/NVRMFB" "$KEXTS/NVRMFB" && echo yes || echo no; }
limpo() { find "$T/L" -path '*/retirados' -prune -o -name '*.novo' -o -name '*.g15-new' -o -name '*.troca' | grep -v retirados | wc -l | tr -d ' '; }

base; before=$(soma); run mux; ok "installs" "$?" 0; ok "our two binaries are there" "$(ours)" yes
ok "NVAccel untouched" "$(cmp -s /bin/ls "$T/L/Extensions/NVAccel.kext/Contents/MacOS/NVAccel" && echo yes)" yes
ok "collection rebuilt" "$(cat "$T/L/Extensions"/*.kext/Contents/MacOS/* | shasum | cmp -s - "$T/L/aux.kc" && echo yes)" yes; ok "nothing half made" "$(limpo)" 0
run mux; ok "twice: nothing to do" "$? $(grep -c 'ja estao' "$T/out")" "0 1"
run mux-voltar; ok "back" "$?" 0; ok "exactly as before" "$(soma)" "$before"
run mux-voltar; ok "back twice: nothing to undo" "$?" 1; ok "still as before" "$(soma)" "$before"
for f in assina monta; do base; before=$(soma); FALHA=$f run mux; ok "fails at $f" "$?" 1; ok "  as before" "$(soma)" "$before"; ok "  nothing half made" "$(limpo)" 0; done
base; before=$(soma); run mux; FALHA=monta run mux-voltar; ok "back without a new collection: the copy" "$?" 0; ok "  as before" "$(soma)" "$before"
for c in "echo 3.5 > $T/L/driver-version" "rm $T/L/driver-version" "rm -r $T/L/Extensions/NVAccel.kext" "rm -r $T/L/Extensions/XeGfx.kext" "rm -r $T/P/nullmoth-mux"; do
  base; eval "$c"; before=$(soma); run mux; ok "refused after: ${c%% *} ${c##*/}" "$?" 1; ok "  untouched" "$(soma)" "$before"; done
base; run mux; cp /bin/cat "$T/L/Extensions/NVRM.kext/Contents/MacOS/NVRM"; cat "$T/L/Extensions"/*.kext/Contents/MacOS/* | shasum > "$T/L/aux.kc"; before=$(soma); run mux; ok "over a newer NullMoth" "$? $(ours)" "0 yes"; run mux-voltar; ok "  back to the newer one" "$(soma)" "$before"
# NullMoth updated after "mux": the copy is older than its NVAccel now, so it does not go back
newer() { cp /bin/cat "$T/L/Extensions/NVRM.kext/Contents/MacOS/NVRM"; cp /bin/date "$T/L/Extensions/NVRMFB.kext/Contents/MacOS/NVRMFB"; cat "$T/L/Extensions"/*.kext/Contents/MacOS/* | shasum > "$T/L/aux.kc"; }
base; run mux; newer; before=$(soma); run mux-voltar; ok "back over a newer NullMoth: refused" "$? $(grep -c 'atualizado depois' "$T/out")" "1 1"; ok "  untouched, and the copy is still there" "$(soma) $(ls "$T/L/XeGfx/nullmoth-antes" | wc -l | tr -d ' ')" "$before 3"
run mux; ok "  ours over it again" "$? $(ours)" "0 yes"; run mux-voltar; ok "  and back to the newer one" "$? $(soma)" "0 $before"
base; before=$(soma); run mux; rm -r "$T/L/Extensions/NVRM.kext"; cp /bin/ls "$T/L/Extensions/NVRMFB.kext/Contents/MacOS/NVRMFB"; run mux-voltar; ok "back from half a change: goes on" "$? $(soma)" "0 $before"
# GC6: the libraries of the new NVRM, the guard that confirms the starts, and the count of the ones nobody confirmed
base; before=$(soma); run mux; ok "gc6: the missing library is named, the others stay" "$(lib com.apple.driver.AppleACPIPlatform) $(lib com.apple.kpi.bsd)" "6.1 8.0.0"
ok "gc6: the guard comes along" "$(cmp -s "$R/g15/guarda.sh" "$T/L/XeGfx/guarda.sh" && cmp -s "$T/instalar.sh" "$T/L/XeGfx/instalar.sh" && echo yes)" "yes"
ok "gc6: told, and off" "$(grep -c 'boot-arg nvrmgc6=1' "$T/out")" 1; ok "gc6: no count, NVRAM not written" "$(grep -c = "$T/nvram")" 0
/usr/libexec/PlistBuddy -c "Delete :OSBundleLibraries:com.apple.driver.AppleACPIPlatform" "$T/L/Extensions/NVRM.kext/Contents/Info.plist"; run mux; ok "gc6: same binary, library gone: installed again" "$? $(lib com.apple.driver.AppleACPIPlatform)" "0 6.1"
base; echo %01 > "$T/count"; run mux; ok "gc6: a new driver starts the count again" "$(cat "$T/count")" %00
echo %01 > "$T/count"; echo "x nvrmgc6=1" > "$T/args"; run mux-voltar; ok "gc6: back clears it and says what is left in the EFI" "$(cat "$T/count") $(grep -c 'nvrmgc6 continua na EFI' "$T/out")" "%00 1"
base; run mux; run mux-voltar; ok "gc6: nothing said without the argument" "$(grep -c 'continua na EFI' "$T/out")" 0
base; mv "$T/P/nullmoth-mux/NVRM-Info.plist" "$T/P/x"; run mux; ok "a package without the list" "$? $(ours)" "0 yes"; ok "  Info.plist as it was" "$(lib com.apple.driver.AppleACPIPlatform)" ""
# over an earlier package of ours: the copy of NullMoth's own stays the way back
velho() { base; before=$(soma); cp "$KEXTS"/* "$T/keep/"; cp "$T/old"/* "$T/P/nullmoth-mux/"; run mux; cp "$T/keep"/* "$T/P/nullmoth-mux/"; }
mkdir "$T/keep"; velho; ok "an earlier package of ours" "$(cmp -s "$T/L/Extensions/NVRM.kext/Contents/MacOS/NVRM" "$T/old/NVRM" && echo yes)" yes
run mux; ok "  replaced by the new one" "$? $(ours) $(limpo)" "0 yes 0"; run mux-voltar; ok "  and back to NullMoth's own" "$? $(soma)" "0 $before"
for f in assina monta; do velho; mid=$(soma); FALHA=$f run mux; ok "  fails at $f" "$?" 1; ok "    the earlier one is back" "$(soma) $(limpo)" "$mid 0"; run mux-voltar; ok "    and the way back is still there" "$? $(soma)" "0 $before"; done
[ "$bad" = 0 ] && echo "all ok"; exit $bad

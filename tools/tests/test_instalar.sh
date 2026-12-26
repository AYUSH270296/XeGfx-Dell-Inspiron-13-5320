#!/bin/bash
# g15/instalar.sh instalar, plugin and voltar in a pretended /Library, with each step made to fail in turn. The collection and the signing are
# stand-ins. Nothing on this machine is asked or changed. What must hold: a step that fails leaves exactly what was installed before.
set -u
R=$(cd "$(dirname "$0")/../.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0; KX="XeGfx XeGfxAccel XeGfxIntelFB XeGfxAGDC"
awk -v T="$T" '/^case "\$ACAO" in/ { print "RAIZ=${RAIZ:-}; EXT=" T "/L/Extensions; GB=" T "/L/GPU; BASE=" T "/L/XeGfx; BK=$BASE/backup; KC=" T "/L/AuxiliaryKernelExtensions.kc; LD=" T "/L/g15.xegfx.plist; NG=$BASE/nullmoth-antes; FORA=$BASE/retirados/$RANDOM$RANDOM; PACOTE=" T "/P"
  print "chown() { :; }; estado() { :; }; raiz() { :; }; confere_pacote() { :; }; confere_assina() { :; }; sync() { :; }"
  print "install() { [ \"${FALHA:-}\" != \"install ${@: -1}\" ] || return 1; while [ \"${1#-}\" != \"$1\" ]; do shift 2; done; cp \"$@\"; }"
  print "ditto() { case \"$1\" in *\"${FALHA_DITTO:-nenhum}\") mkdir -p \"$2\"; return 1;; esac; command ditto \"$@\"; }"
  print "nvram() { echo \"$*\" >> " T "/nvram; }; sysctl() { case $2 in kern.boottime) echo \"{ sec = 1, usec = 0 }\";; *) echo keepsyms=1;; esac; }"
  print "assina_itens() { case \"${FALHA:-} $1\" in \"assina \"*.kext|\"assina-plugin \"*.bundle) return 1;; esac; }"
  print "monta() { echo \"monta $2\" >> " T "/montas; [ \"${FALHA:-}\" != monta ] || { echo parcial > \"$3\"; return 1; }; cat \"$EXT\"/*.kext/Contents/MacOS/* | shasum > \"$3\"; }" } { print }' "$R/g15/instalar.sh" > "$T/instalar.sh"; cp "$R/g15/guarda.sh" "$R/g15/g15.xegfx.plist" "$T/"; echo "#" > "$T/xegfx-mux"
kext() { mkdir -p "$1/Contents/MacOS"; echo "$2" > "$1/Contents/MacOS/x"; }
pack() { local k; mkdir -p "$T/P/kexts" "$T/P/nvmtl-xe" "$T/P/NVMTLDriverXe.bundle"; for k in $KX; do kext "$T/P/kexts/$k.kext" "$k $1"; done
  echo "plugin $1" > "$T/P/NVMTLDriverXe.bundle/x"; echo "mesa $1" > "$T/P/nvmtl-xe/lib.dylib"; echo "$1" > "$T/P/VERSAO"; for k in xgprobe mtlprobe mtlbench; do echo "$1" > "$T/P/$k"; done; }
clean() { rm -rf "$T/L" "$T/P"; mkdir -p "$T/L/Extensions" "$T/L/GPU" "$T/L/XeGfx"; kext "$T/L/Extensions/Other.kext" other; kext "$T/L/Extensions/NMXGPU.kext" port
  echo other > "$T/L/GPU/other.txt"; cat "$T/L/Extensions"/*.kext/Contents/MacOS/* | shasum > "$T/L/AuxiliaryKernelExtensions.kc"; : > "$T/nvram"; : > "$T/montas"; }
run() { bash "$T/instalar.sh" "$@" > "$T/out" 2>&1; }
# what the next start would use; the scripts in XeGfx/ may be newer, the version may not
state() { ( cd "$T/L" && { find Extensions GPU AuxiliaryKernelExtensions.kc g15.xegfx.plist XeGfx/VERSAO -type f 2>/dev/null; find Extensions GPU -type d; } | sort | while read -r f; do echo "$f"; [ -d "$f" ] || shasum < "$f"; done | shasum | cut -c1-12 ); }
ok() { if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "BAD: $1 ($2, expected $3)"; tail -3 "$T/out"; bad=1; fi; }
matches() { cat "$T/L/Extensions"/*.kext/Contents/MacOS/* | shasum | cmp -s - "$T/L/AuxiliaryKernelExtensions.kc" && echo yes || echo no; }
half() { find "$T/L" -path "$T/L/XeGfx/retirados" -prune -o \( -name '*.g15-new' -o -name '*.novo' -o -name '*.2' \) -print | wc -l | tr -d ' '; }
used() { pack A; run instalar; echo "1981833728 1" > "$T/L/GPU/nvmtl-xe/xe-live"; echo kept > "$T/L/GPU/nvmtl-xe/aircache/note"; : > "$T/nvram"; pack B; }

clean; pack A; first=$(state); run instalar; ok "first installation" "$? $(cat "$T/L/XeGfx/VERSAO") $(matches)" "0 A yes"; ok "  the old port left" "$(ls "$T/L/Extensions" | tr '\n' ' ')" "Other.kext XeGfx.kext XeGfxAGDC.kext XeGfxAccel.kext XeGfxIntelFB.kext "
echo "1981833728 1" > "$T/L/GPU/nvmtl-xe/xe-live"; pack B; run instalar; ok "a new version" "$? $(cat "$T/L/XeGfx/VERSAO") $(matches) $(cat "$T/L/GPU/NVMTLDriverXe.bundle/x")" "0 B yes plugin B"
ok "  the switches stay" "$(cat "$T/L/GPU/nvmtl-xe/xe-live")" "1981833728 1"; run voltar; ok "taken out" "$? $(state)" "0 $first"; run voltar; ok "taken out twice: nothing to undo" "$?" 1

STEPS="FALHA=assina FALHA=assina-plugin FALHA=monta FALHA_DITTO=kexts/XeGfx.kext FALHA_DITTO=kexts/XeGfxAGDC.kext FALHA_DITTO=NVMTLDriverXe.bundle FALHA_DITTO=/nvmtl-xe"
for f in $STEPS "FALHA=install $T/L/g15.xegfx.plist"; do
  clean; used; before=$(state); env "$f" bash "$T/instalar.sh" instalar > "$T/out" 2>&1; ok "update fails at ${f/$T/}" "$? $(state) $(half)" "1 $before 0"
  ok "  the counts of starts stay" "$(grep -c -- '-d' "$T/nvram")" 0; run instalar; ok "  and then it installs" "$? $(cat "$T/L/XeGfx/VERSAO") $(cat "$T/L/GPU/nvmtl-xe/xe-live") $(matches)" "0 B 1981833728 1 yes"
  run voltar; ok "  and comes out" "$? $(state)" "0 $first"; done
for f in $STEPS; do clean; pack A; env "$f" bash "$T/instalar.sh" instalar > "$T/out" 2>&1; ok "first installation fails at $f" "$? $(state) $(half)" "1 $first 0"
  kext "$T/L/Extensions/Later.kext" later; cat "$T/L/Extensions"/*.kext/Contents/MacOS/* | shasum > "$T/L/AuxiliaryKernelExtensions.kc"; later=$(state); run instalar; ok "  then it installs, with a copy of now" "$? $(cmp -s <(cat "$T/L/XeGfx/backup/AuxiliaryKernelExtensions.kc") <(kc=$(cd "$T/L/Extensions"; kext "$T/x/NMXGPU.kext" port; cat Later.kext/Contents/MacOS/* "$T/x/NMXGPU.kext/Contents/MacOS/x" Other.kext/Contents/MacOS/* | shasum); echo "$kc") && echo yes)" "0 yes"
  run voltar; ok "  and comes out" "$? $(state)" "0 $later"; done
for f in FALHA=assina-plugin FALHA_DITTO=NVMTLDriverXe.bundle FALHA_DITTO=/nvmtl-xe; do clean; used; before=$(state); env "$f" bash "$T/instalar.sh" plugin > "$T/out" 2>&1; ok "plugin alone fails at $f" "$? $(state) $(half)" "1 $before 0"
  run plugin; ok "  and then it goes in" "$? $(cat "$T/L/XeGfx/VERSAO") $(cat "$T/L/GPU/NVMTLDriverXe.bundle/x") $(cat "$T/L/GPU/nvmtl-xe/xe-live")" "0 B plugin B 1981833728 1"; done
# taking it out with a collection that cannot be made: the copy of the first installation is old, and would take kexts installed since
clean; used; kext "$T/L/Extensions/Later.kext" later; cat "$T/L/Extensions"/*.kext/Contents/MacOS/* | shasum > "$T/L/AuxiliaryKernelExtensions.kc"; before=$(state); FALHA=monta run voltar; ok "taking out fails: all stays" "$? $(state) $(half)" "1 $before 0"
ok "  the counts of starts stay" "$(grep -c -- '-d' "$T/nvram")" 0; run voltar; ok "  and then it comes out, the later kext stays" "$? $(matches) $(ls "$T/L/Extensions" | tr '\n' ' ')" "0 yes Later.kext NMXGPU.kext Other.kext "
[ "$bad" = 0 ] && echo "all ok"; exit $bad

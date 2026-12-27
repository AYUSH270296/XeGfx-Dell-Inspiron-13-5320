#!/bin/bash
# A hora da tela depois de uma pausa: com o PSR ligado a varredura para e volta em outra fase, e o macOS so acerta a hora dele a cada 5 s. Quanto isso custa?
# Um quadrado anda 1 s e para 1,5 s, 5 vezes, com o PSR ligado, desligado, ligado e desligado. ~70 s; pede a senha uma vez; nada instalado; no fim volta ao que era.
#   bash g15/medir/fase-pausa.sh            Claude fechado, sem mexer no mouse. Resultado em out/fase-pausa-<dia-hora>.txt
#   ENSAIO=1 bash g15/medir/fase-pausa.sh   nao troca nada
#   bash g15/medir/fase-pausa.sh ler <arquivo .trechos>    refaz a conta de um teste de ate ~10 min atras
set -u; cd "$(dirname "$0")/../.." || exit 1; O=debug.xefb_power; ler() {   # <trechos> <hora do comeco>
  /usr/bin/log show --start "$2" --signpost --style compact --predicate 'process == "WindowServer" AND subsystem == "com.apple.SkyLight" AND (eventMessage BEGINSWITH "CompositeLoop" OR eventMessage BEGINSWITH "FrameLifetime")' 2>/dev/null > "$1.log"
  [ "$(wc -l < "$1.log")" -gt 100 ] || /usr/bin/log show --start "$2" --signpost --style compact --predicate 'process == "WindowServer" AND subsystem == "com.apple.SkyLight"' 2>/dev/null | /usr/bin/grep -E 'CompositeLoop|FrameLifetime' > "$1.log"
  python3 -I g15/medir/fase-pausa.py "$1" "$1.log"; }
[ "${1:-}" = ler ] && { ler "$2" "$(sed -n '1s/^# //p' "$2")"; exit; }
[ -x out/fase-pausa ] && [ out/fase-pausa -nt g15/medir/fase-pausa.swift ] || swiftc -O g15/medir/fase-pausa.swift -o out/fase-pausa || exit 1
P0=$(sysctl -n $O) && [ $((P0 & 0x1000)) != 0 ] || { echo "o PSR nao esta ligado neste boot ($O=${P0:-?})"; exit 1; }
SEM=$((P0 & ~0x7000)); [ -n "${ENSAIO:-}" ] || sudo -v || exit 1
R=out/fase-pausa-$(date +%d-%H%M%S).txt T=${R%.txt}.trechos; INI=$(date '+%F %T'); echo "# $INI" > "$T"
poe() { [ -n "${ENSAIO:-}" ] || [ "$(sysctl -n $O)" = "$1" ] || sudo sysctl $O="$1" > /dev/null; }
fim() { trap - EXIT INT TERM; poe "$P0"; echo "$O=$(sysctl -n $O) (era $P0)"; }; trap fim EXIT; trap 'echo parado; exit 130' INT TERM
caffeinate -di -w $$ & pgrep -x Claude > /dev/null && echo "AVISO: Claude aberto: a tela nao para, o teste nao vale"
for v in $P0 $SEM $P0 $SEM; do poe "$v"; sleep 1; echo "estado $([ "$v" = "$P0" ] && echo com-PSR || echo sem-PSR) $(sysctl -n $O)" >> "$T"
  c() { sysctl -n debug.xefb_power_info | /usr/bin/grep -oE 'dc6 [0-9]+' | awk '{print $2}'; }; a=$(c); out/fase-pausa "${VOLTAS:-5}" 1.0 1.5 >> "$T"; echo "dc6 $a $(c)" >> "$T"; done
fim; { echo "$INI, $(out/tela 2>/dev/null | head -1)"; ler "$T" "$INI"; } | tee "$R"; echo "resultado em $R"

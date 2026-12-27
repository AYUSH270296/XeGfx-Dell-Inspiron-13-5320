#!/bin/bash
# A hora da tela depois de uma pausa: com o PSR ligado a varredura para e volta em outra fase, e o macOS so acerta a hora dele a cada 5 s. Quanto isso custa?
# E a preparacao: os primeiros quadros depois da pausa demoram mais que os do meio? Por causa do relogio da GPU, que estava baixo?
# Um quadrado anda 1 s e para 1,5 s, 4 vezes, em 3 estados, 2 rodadas: normal, so o PSR (sem DC5/DC6) e sem PSR. RELOGIO=1 troca o 2o pelo relogio da GPU ja no alto (27/12: nao e ele). ~80 s; pede a senha uma vez; nada instalado; no fim volta ao que era.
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
F=debug.xegfx_freq B=debug.xeaccel_boost; B0=$(sysctl -n $B 2>/dev/null || echo 0)
# o reforco sobe o piso por instantes quando a tela se mexe: espera soltar, senao ele e lido como o piso de sempre
solta() { for _ in $(seq 50); do [ "$(sysctl -n ${B}_now 2>/dev/null || echo 0)" = 0 ] && return; sleep 0.1; done; }
solta; M0=$(sysctl -n $F | sed -E 's/.* min ([0-9]+).*/\1/') MX=$(sysctl -n $F | sed -E 's/.* RP0 ([0-9]+).*/\1/'); case "$M0$MX" in *[!0-9]*|"") echo "nao li o relogio da GPU"; exit 1;; esac; [ "$M0" -lt "$MX" ] || { echo "o piso do relogio ja esta no alto ($M0): espere a tela parar e rode de novo"; exit 1; }
SEM=$((P0 & ~0x7000)) SO=$((P0 & ~0x6000)); [ -n "${RELOGIO:-}" ] && X=relogio-alto || X=so-PSR; [ -n "${ENSAIO:-}" ] || sudo -v || exit 1
R=out/fase-pausa-$(date +%d-%H%M%S).txt T=${R%.txt}.trechos; INI=$(date '+%F %T'); echo "# $INI" > "$T"
piso() { sysctl -n $F | sed -E 's/.* min ([0-9]+).*/\1/'; }
ALTO=; poe() { [ -n "${ENSAIO:-}" ] && return; [ "$(sysctl -n $O)" = "$1" ] || sudo sysctl $O="$1" > /dev/null; 
  if [ "$2" = "$MX" ]; then ALTO=1; sudo sysctl $B=0 > /dev/null; solta; sudo sysctl ${F}_min="$2" > /dev/null; elif [ -n "$ALTO" ]; then sudo sysctl ${F}_min="$2" $B="$B0" > /dev/null; ALTO=; fi; }
fim() { trap - EXIT INT TERM; poe "$P0" "$M0"; echo "$O=$(sysctl -n $O) (era $P0), piso do relogio $(piso) (era $M0), reforco $(sysctl -n $B) (era $B0)"; }; trap fim EXIT; trap 'echo parado; exit 130' INT TERM
caffeinate -di -w $$ & pgrep -x Claude > /dev/null && echo "AVISO: Claude aberto: a tela nao para, o teste nao vale"
for v in normal sem-PSR $X $X sem-PSR normal; do case $v in sem-PSR) poe "$SEM" "$M0";; so-PSR) poe "$SO" "$M0";; relogio-alto) poe "$P0" "$MX";; *) poe "$P0" "$M0";; esac; sleep 1; echo "estado $v $(sysctl -n $O) $(piso) reforco $(sysctl -n $B)" >> "$T"
  c() { sysctl -n debug.xefb_power_info | /usr/bin/grep -oE 'dc6 [0-9]+' | awk '{print $2}'; }; a=$(c); out/fase-pausa "${VOLTAS:-4}" 1.0 1.5 >> "$T"; echo "dc6 $a $(c)" >> "$T"; done
fim; { echo "$INI, $(out/tela 2>/dev/null | head -1)"; ler "$T" "$INI"; } | tee "$R"; echo "resultado em $R"

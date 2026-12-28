#!/bin/bash
# A espera da troca de quadro em cada taxa da tela (120, 90, 60 e 48 Hz), com debug.xeaccel_iop_xe_flip_pause 0 e 1. ~75 s. A tela pisca a cada troca de
# taxa e volta sozinha. Pede a senha so para a chave, que volta ao que era. Watts so valem com o Claude fechado e sem mexer no Mac.
#   bash g15/medir/ab-pausa.sh [taxas, ex.: "60 48"]        ENSAIO=1: nao muda a chave nem pede senha
cd "$(dirname "$0")/../.." || exit 1; K=debug.xeaccel_iop_xe_flip_pause; M=/private/tmp/xegfx-medindo; P=../xegfx-build/testes/bin/pkgc
A=$(sysctl -n $K 2>/dev/null); [ -n "$A" ] || [ -n "$ENSAIO" ] || { echo "PAREI: este driver ainda nao tem a chave $K (instale o pacote novo e reinicie)"; exit 1; }
for f in out/espia-troca out/quadros out/tela-hz "$P"; do [ -x "$f" ] || { echo "PAREI: falta $f"; exit 1; }; done
[ -e $M ] && { echo "PAREI: ja ha uma medida rodando ($M)"; exit 1; }
[ -n "$ENSAIO" ] || sudo -v || exit 1
chave() { [ -n "$ENSAIO" ] || sudo -n sysctl $K="$1" >/dev/null; }
touch $M; trap 'chave "${A:-0}"; /bin/rm -f $M; kill $(jobs -p) 2>/dev/null' EXIT; trap 'exit 1' INT TERM
estados() { "$P" 4 2>/dev/null | awk '$2=="MSR_IA32_PKG_ENERGY_STATUS"{e=$3} $2~/PP0_ENERGY/{c=$3} match($2,/PKG_C[0-9]+_RES/){r[substr($2,RSTART+5,RLENGTH-9)+0]=$3/2.6112e7/4} END{printf "%.1f W, nucleos %.1f W | C2 %.0f%% C3 %.0f%% C6 %.0f%% C8 %.0f%% C10 %.0f%%\n", e/16384/4, c/16384/4, r[2], r[3], r[6], r[8], r[10]}'; }
um() { chave "$2"; sleep 0.5; local a=$(sysctl -n ${K}s 2>/dev/null) l=$(sysctl -n ${K}_late 2>/dev/null)
  echo "$1 Hz, chave $2: $(out/espia-troca 2)"; echo "        $(estados)"; echo "        dormiu ate a troca: $(( $(sysctl -n ${K}s 2>/dev/null || echo 0) - ${a:-0} )), acordou com o quadro ja na tela: $(( $(sysctl -n ${K}_late 2>/dev/null || echo 0) - ${l:-0} ))"; }
S=out/pausa-$(date +%d-%H%M%S).txt; o="0 1"
{ sw_vers -productVersion; pmset -g batt | head -1; echo "tela no inicio: $(out/tela-hz agora) Hz, chave ${A:-nao existe}"
  for hz in ${1:-120 90 60 48}; do
    f=$(mktemp -u /tmp/pausa.XXXX); mkfifo "$f"; out/tela-hz "$hz" < "$f" > "$f.txt" & t=$!; exec 9> "$f"; sleep 2
    if [ "$(out/tela-hz agora)" = "$hz" ]; then out/quadros $((hz < 60 ? hz : 60)) 16 & q=$!; sleep 1; for k in $o; do um "$hz" "$k"; done; kill $q 2>/dev/null; wait $q 2>/dev/null
    else echo "$hz Hz: $(cat "$f.txt")"; fi
    exec 9>&-; wait $t 2>/dev/null; /bin/rm -f "$f" "$f.txt"; [ "$o" = "0 1" ] && o="1 0" || o="0 1"; sleep 1
  done; echo "tela no fim: $(out/tela-hz agora) Hz, falhas da GPU: $(sysctl -n debug.xeaccel_iop_fail)"; } | tee "$S"
echo "gravado em $S"

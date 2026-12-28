#!/bin/bash
# A espera da troca de quadro (debug.xeaccel_iop_xe_flip_pause 0 e 1) em cada taxa da tela, 3 min por taxa: 9 pares de trechos de 8 s, um com a chave
# e outro sem, em ordem alternada. Em cada trecho anota tambem quanto os OUTROS programas trabalharam; os trechos fora do normal saem da conta
# (g15/medir/pausa-conta.py, regra fixa, igual para os dois lados). Espera o Mac se acalmar antes de comecar. ~13 min nas quatro taxas.
#   bash g15/medir/ab-pausa-longa.sh [taxas, ex.: "60 48"]     feche o Claude e nao use o Mac; Ctrl+C para, e tudo volta ao que era
#   PARES=9 SEG=8        ENSAIO=1: nao muda a chave, nao pede senha nem espera a calma
export LC_ALL=C   # no Terminal em portugues o awk e o ps usam virgula, e o tempo dos programas perdia os centesimos
cd "$(dirname "$0")/../.." || exit 1; K=debug.xeaccel_iop_xe_flip_pause; M=/private/tmp/xegfx-medindo; P=../xegfx-build/testes/bin/pkgc
PARES=${PARES:-9}; SEG=${SEG:-8}; A=$(sysctl -n $K 2>/dev/null); [ -n "$A" ] || { echo "PAREI: este driver nao tem a chave $K"; exit 1; }
for f in out/espia-troca out/quadros out/tela-hz "$P"; do [ -x "$f" ] || { echo "PAREI: falta $f"; exit 1; }; done
[ -e $M ] && { echo "PAREI: ja ha uma medida rodando ($M)"; exit 1; }
[ -n "$ENSAIO" ] || sudo -v || exit 1
chave() { [ -n "$ENSAIO" ] && return 0; sudo -n sysctl $K="$1" >/dev/null && [ "$(sysctl -n $K)" = "$1" ]; }
S=out/pausa-longa-$(date +%d-%H%M%S).txt; T=${S%.txt}.tsv; diz() { echo "$@" | tee -a "$S"; }
touch $M; caffeinate -dims -w $$ &
trap 'chave "$A"; /bin/rm -f $M; kill $(jobs -p) 2>/dev/null' EXIT; trap 'exit 1' INT TERM HUP
# segundos de processador gastos ate agora por todos os outros programas (fora a tela, a janelinha do teste e esta medida)
outros() { ps -Ao time=,comm= | awk '{n=$2; for(i=3;i<=NF;i++) n=n" "$i; sub(/.*\//,"",n)} n~/^(WindowServer|quadros|pkgc|espia-troca|tela-hz|ps|awk|bash|sleep|sysctl|sudo|tee|caffeinate)$/{next} {k=split($1,a,":"); s=0; for(i=1;i<=k;i++) s=s*60+a[i]; t+=s} END{printf "%.2f\n",t}'; }
pct() { awk -v a="$1" -v b="$2" -v s="$3" 'BEGIN{v=(b-a)*100/s; if (v<0) v=0; printf "%.1f", v}'; }   # % de um nucleo
trecho() { # taxa chave
  chave "$2" || { diz "PAREI: a chave nao mudou para $2"; exit 1; }
  sleep 0.7; local a=$(outros) e o
  e=$("$P" "$SEG" 2>/dev/null | awk -v s="$SEG" '$2=="MSR_IA32_PKG_ENERGY_STATUS"{e=$3} $2~/PP0_ENERGY/{c=$3} match($2,/PKG_C[0-9]+_RES/){r[substr($2,RSTART+5,RLENGTH-9)+0]=$3/2.6112e7/s} END{printf "%.2f\t%.2f\t%.0f\t%.0f\t%.0f\t%.0f\t%.0f", e/16384/s, c/16384/s, r[2], r[3], r[6], r[8], r[10]}')
  o=$(pct "$a" "$(outros)" "$SEG"); printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$e" "$o" "$(out/tela-hz agora)" >> "$T"; }
diz "macOS $(sw_vers -productVersion), $(pmset -g batt | head -1 | sed "s/.*'\(.*\)'.*/\1/"), tela em $(out/tela-hz agora) Hz, $PARES pares de $SEG s por taxa, ligado ha $(uptime | sed -E 's/.*up +//; s/, +[0-9]+ user.*//')"
if [ -z "$ENSAIO" ]; then   # tres leituras calmas seguidas, no maximo 4 min
  echo "esperando o Mac se acalmar (feche o Claude e solte o mouse)..."; ok=0; o=0
  for i in $(seq 48); do sudo -n -v; a=$(outros); sleep 5; o=$(pct "$a" "$(outros)" 5); awk -v o="$o" 'BEGIN{exit !(o<8)}' && ok=$((ok+1)) || ok=0; [ $ok = 3 ] && break; done
  [ $ok = 3 ] && diz "Mac calmo: outros programas em $o% de um nucleo" || diz "AVISO: o Mac nao se acalmou em 4 min (outros programas em $o%); a conta tira os piores trechos"
fi
for hz in ${1:-120 90 60 48}; do
  f=$(mktemp -u /tmp/pausa.XXXX); mkfifo "$f"; out/tela-hz "$hz" < "$f" > "$f.txt" & t=$!; exec 9> "$f"; sleep 2
  if [ "$(out/tela-hz agora)" = "$hz" ]; then
    out/quadros $((hz < 60 ? hz : 60)) $((PARES * 2 * (SEG + 4) + 30)) & q=$!; sleep 2
    for i in $(seq "$PARES"); do   # 0 1, 1 0, 0 1...: o que sobe ou desce devagar pesa igual nos dois lados
      if [ $((i % 2)) = 1 ]; then trecho "$hz" 0; trecho "$hz" 1; else trecho "$hz" 1; trecho "$hz" 0; fi; printf '\r%s Hz: par %s de %s ' "$hz" "$i" "$PARES"
    done; echo
    for k in 0 1; do chave $k; sleep 0.5; echo "$hz Hz, chave $k: $(out/espia-troca 3)" >> "$S"; done
    kill $q 2>/dev/null; wait $q 2>/dev/null
  else diz "$hz Hz: $(cat "$f.txt")"; fi
  exec 9>&-; wait $t 2>/dev/null; /bin/rm -f "$f" "$f.txt"; sleep 1
done
python3 -I g15/medir/pausa-conta.py "$T" | tee -a "$S"
diz "tela no fim: $(out/tela-hz agora) Hz, falhas da GPU: $(sysctl -n debug.xeaccel_iop_fail)"; echo "gravado em $S"

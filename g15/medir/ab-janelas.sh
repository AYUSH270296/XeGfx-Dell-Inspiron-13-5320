#!/bin/bash
# As mesmas animacoes de janela (entrar e sair da tela cheia, minimizar, restaurar, ampliar, reduzir) com uma chave do xe-live desligada e ligada,
# no mesmo boot. O xe-live volta ao que era no fim, mesmo com Ctrl+C. ~3 min; nao mexa no Mac. Feche o Claude antes.
# A tela vai a 120 Hz durante o teste, no tamanho em que estiver (apaga por ~1 s), e volta sozinha: a 60 Hz a tela esconde a diferenca. TAXA=60 nao troca.
#   sudo bash g15/medir/ab-janelas.sh [bits do segundo numero; padrao 805306368 = as duas esperas, 268435456 + 536870912]
#   ENSAIO=1 RODADAS="D L" bash g15/medir/ab-janelas.sh     sem sudo: roda as janelas, mas escreve num arquivo de mentira
set -euo pipefail; export LC_ALL=C
R=$(cd "$(dirname "$0")/../.." && pwd); F=/Library/GPUBundles/nvmtl-xe/xe-live; BIT=${1:-805306368}; ORDEM=${RODADAS:-D L L D D L L D}; HZ=${TAXA:-120}; U=${SUDO_USER:-$(id -un)}
[[ $BIT =~ ^[0-9]+$ ]] || { echo "bits invalidos: $BIT"; exit 1; }
T=$(mktemp -d /tmp/ab-janelas.XXXXXX)
if [ -n "${ENSAIO:-}" ]; then cp "$F" "$T/xe-live"; F=$T/xe-live; app() { "$@"; }
else [ "$(id -u)" = 0 ] || { echo "rode com sudo"; exit 1; }; app() { launchctl asuser "$(id -u "$U")" sudo -u "$U" "$@"; }; fi
ANTES=$(cat "$F"); read -r N1 N2 <<<"$ANTES" || true; [ -n "${N2:-}" ] || { echo "nao entendi o xe-live: $ANTES"; exit 1; }
poe() { echo "$1" > "$F.novo"; chmod 644 "$F.novo"; mv -f "$F.novo" "$F"; }
trap 'poe "$ANTES"; rm -f "$T/fica"; wait 2>/dev/null || true; rm -rf "$T"' EXIT; trap 'exit 130' INT TERM
cp "$R/out/tela-cheia" "$T/tc"; cp "$R/out/janelas" "$T/j"; cp "$R/out/tela" "$T/t"; : > "$T/fica"; chmod -R a+rX "$T"; : > "$T/tudo"
echo "xe-live: $ANTES | compara $BIT"; f0=$(sysctl -n debug.xeaccel_iop_fail)
if [ "$HZ" != 60 ]; then app "$T/t" taxa "$HZ" "$T/fica" > "$T/taxa" 2>&1 & for i in 1 2 3 4 5 6 7 8; do sleep .5; [ -s "$T/taxa" ] && break; done; grep -q "^agora" "$T/taxa" || { cat "$T/taxa"; exit 1; }; cat "$T/taxa"; sleep 2; else "$T/t"; fi
for m in $ORDEM; do
  case $m in D) v=$((N2 & ~BIT)); n=desligadas;; L) v=$((N2 | BIT)); n=ligadas;; *) echo "rodada $m?"; exit 1;; esac
  poe "$N1 $v"; sleep 1.3; echo "== $n $v" >> "$T/tudo"; echo "rodada: $n"
  app "$T/tc" nativa 2 >> "$T/tudo" 2>&1 || echo "tela-cheia falhou"; app "$T/j" 1 >> "$T/tudo" 2>&1 || echo "janelas falhou"
done
O=$R/out/ab-janelas-$(date +%d-%H%M%S).txt; { echo "xe-live $ANTES | bits $BIT | $(app "$T/t") | falhas novas $(( $(sysctl -n debug.xeaccel_iop_fail) - f0 ))"; cat "$T/tudo"; } > "$O"; [ -n "${ENSAIO:-}" ] || chown "$U" "$O"
python3 -I "$R/g15/medir/ab-janelas.py" "$O"; echo "gravado em $O"

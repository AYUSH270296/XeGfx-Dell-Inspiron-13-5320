#!/bin/bash
# Quantas vezes o WindowServer pinta cada pixel quando uma janela se move, troca de conteudo ou muda de tamanho.
# A janela de teste se mexe sozinha; as passadas vem do "passtime" do plugin (pixels pintados, carrega/limpa, linear).
#   sudo bash g15/medir/passadas-janela.sh [segundos por fase, padrao 3]        (~35 s, sem mexer em chave nenhuma)
set -euo pipefail
R=$(cd "$(dirname "$0")/../.." && pwd); S=${1:-3}; REQ=/tmp/nvmtl-passtime-request; T=$(mktemp -d /tmp/passadas-janela.XXXXXX)
[ "$(id -u)" = 0 ] || { echo "rode com sudo (o registro e do WindowServer)"; exit 1; }
U=${SUDO_USER:?}; rodar() { launchctl asuser "$(id -u "$U")" sudo -u "$U" env BORDA=0 SOMBRA=0 TAM=0.5 FUNDO=1 "$@"; }
trap 'rm -f "$REQ"; rm -rf "$T"' EXIT
chmod 755 "$T"; clang -fobjc-arc -O1 -w -framework AppKit -framework Metal -framework QuartzCore -framework IOSurface "$R/g15/medir/anim-janela.m" -o "$T/anim"
WS=$(pgrep -x WindowServer | head -1)
achar() { ls "/tmp/nvmtl-passtime-$WS.log" 2>/dev/null || find /private/var/folders -maxdepth 5 -name "nvmtl-passtime-$WS.log" 2>/dev/null | head -1; }
pedir() { echo "$1 pixels pid $WS" > "$T/pedido"; chmod 666 "$T/pedido"; mv -f "$T/pedido" "$REQ"; }
pedir 20; sleep 1.5; LOG=$(achar || true); [ -n "$LOG" ] || { echo "registro do WindowServer nao apareceu"; exit 1; }
B=$R/out/passadas-janela-$(date +%d-%H%M%S).txt; : > "$B"
for f in parada mover trocar mudar; do
  rodar "$T/anim" vazia $f $((S + 1)) > "$T/$f.txt" 2>/dev/null & P=$!
  sleep 4.6; pedir 12000; sleep 0.4                       # 4,2 s de preparo da janela; o plugin le o pedido em ate 250 ms
  n0=$(wc -l < "$LOG"); q0=$(sysctl -n debug.xeaccel_iop_ok); sleep "$S"
  n1=$(wc -l < "$LOG"); q1=$(sysctl -n debug.xeaccel_iop_ok); wait $P || true; rm -f "$REQ"
  echo "fase $f quadros $((q1 - q0)) segundos $S" >> "$B"; [ "$n1" -le "$n0" ] || sed -n "$((n0 + 1)),${n1}p" "$LOG" >> "$B"
  echo "resumo $f $(tr '\n' ' ' < "$T/$f.txt")" >> "$B"
done
chown "$U" "$B"; python3 -I "$R/g15/medir/passadas-janela.py" "$B"; echo; echo "PRONTO: $B"

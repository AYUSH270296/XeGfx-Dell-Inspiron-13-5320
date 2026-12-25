#!/bin/bash
# O WindowServer desenha direto na tela ou numa imagem a parte, copiada no fim (o GPUPass do CoreDisplay)? Repete o
# passadas-janela.sh em cada tamanho pedido e devolve o tamanho de antes, mesmo se for interrompido.
#   sudo bash g15/medir/passadas-tamanhos.sh [1080 | 1440 | 1800 | 4k ...]        (padrao 1080; ~45 s por tamanho)
set -euo pipefail
R=$(cd "$(dirname "$0")/../.." && pwd); [ "$(id -u)" = 0 ] || { echo "rode com sudo (o registro e do WindowServer)"; exit 1; }
U=${SUDO_USER:?}; tela() { launchctl asuser "$(id -u "$U")" sudo -u "$U" "$R/out/tela" "$@"; }
[ -x "$R/out/tela" ] || { echo "falta out/tela: swiftc -O g15/tela.swift -o out/tela"; exit 1; }
[ $# -gt 0 ] || set -- 1080
ERA=$(tela); case "$ERA" in *"em 1920x"*) V=1080;; *"em 2560x"*) V=1440;; *"em 3200x"*) V=1800;; *"em 3840x"*) V=4k;; *) echo "tamanho desconhecido: $ERA"; exit 1;; esac
volta() { tela "$V" || echo "NAO VOLTOU: rode out/tela $V"; }; trap volta EXIT; trap 'exit 1' INT TERM
for t in "$@"; do
  echo; echo "######## $t"; tela "$t"; sleep 4
  bash "$R/g15/medir/passadas-janela.sh" 3
done
echo

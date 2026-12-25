#!/bin/bash
# Com e sem debug.xegfx_agdc_scaled: a copia final do CoreDisplay some no modo reduzido, e quanto muda a GPU por quadro?
# O WindowServer so pergunta na troca de modo, por isso cada volta passa pelo 1080p. No fim, chave e tamanho voltam ao que eram.
#   sudo bash g15/medir/ab-copia-final.sh [ordem, padrao "0 1"; "0 1 1 0" para repetir]    (~35 s por volta; feche o Claude e rode no Terminal do macOS)
set -euo pipefail
R=$(cd "$(dirname "$0")/../.." && pwd); [ "$(id -u)" = 0 ] || { echo "rode com sudo"; exit 1; }
K=debug.xegfx_agdc_scaled; U=${SUDO_USER:?}; tela() { launchctl asuser "$(id -u "$U")" sudo -u "$U" "$R/out/tela" "$@"; }
sysctl -n $K >/dev/null 2>&1 || { echo "o kext instalado nao tem $K: instale o pacote novo e reinicie"; exit 1; }
[ -x "$R/out/tela" ] || { echo "falta out/tela"; exit 1; }
ERA=$(tela); case "$ERA" in *"em 3840x"*) V=4k;; *"em 3200x"*) V=1800;; *"em 2560x"*) V=1440;; *) echo "ponha a tela no 4K reduzido antes (out/tela 4k); agora: $ERA"; exit 1;; esac
K0=$(sysctl -n $K); S=$R/out/ab-copia-final-$(date +%d-%H%M%S).txt; : > "$S"
troca() { sysctl $K="$1" >/dev/null; tela 1080 >/dev/null; sleep 3; tela "$V"; sleep 4; }
fim() { echo; echo "devolvendo a chave ($K0) e o tamanho ($V)"; troca "$K0" || echo "NAO VOLTOU: rode out/tela $V"; chown "$U" "$S"; }
trap fim EXIT; trap 'exit 1' INT TERM
for k in ${1:-0 1}; do
  echo; echo "######## chave $k"; troca "$k"
  FASES="mover trocar mudar" bash "$R/g15/medir/passadas-janela.sh" 3 > "$S.volta" 2>&1 || { cat "$S.volta"; exit 1; }
  { echo "######## chave $k"; cat "$S.volta"; } >> "$S"
  grep -E '^== |por quadro:|copia final' "$S.volta"
done
rm -f "$S.volta"; echo; echo "PRONTO: $S"

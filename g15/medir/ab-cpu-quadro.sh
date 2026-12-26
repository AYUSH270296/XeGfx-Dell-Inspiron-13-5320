#!/bin/bash
# CPU do WindowServer por quadro entregue a tela, com as tres chaves de CPU desligadas e ligadas no mesmo boot (xe-live, segundo numero:
# 2097152 conjuntos de dois em dois, 4194304 relogio uma vez por envio, 8388608 soltar um envio sem a trava). Uma janela com texto cresce e diminui.
# Conta instrucoes, que quase nao variam com o relogio do processador. O xe-live volta ao que era no fim, mesmo com Ctrl+C. ~1 minuto (samplers e lista: ~2); nao mexa no Mac.
# A primeira rodada, "aquecimento", sai mais cara e nao entra na conta. As outras formam pares vizinhos (uma desligada e uma ligada); so vale como ganho se a ligada for menor em todos os pares.
#   sudo bash g15/medir/ab-cpu-quadro.sh
#   sudo bash g15/medir/ab-cpu-quadro.sh samplers     so a chave 16777216 (samplers fixos do shader postos uma vez); as outras ficam como estao
#   sudo bash g15/medir/ab-cpu-quadro.sh lista        so a chave 33554432 (a lista de comandos comeca em 128 KB)
#   ENSAIO=1 bash g15/medir/ab-cpu-quadro.sh     sem sudo: um arquivo de mentira e este proprio shell no lugar do WindowServer, so para testar o script
set -euo pipefail; export LC_ALL=C   # ponto decimal: o Terminal em portugues escreve virgula
R=$(cd "$(dirname "$0")/../.." && pwd); F=/Library/GPUBundles/nvmtl-xe/xe-live; P=/Library/GPUBundles/NVMTLDriverXe.bundle/Contents/MacOS/NVMTLDriverXe; BIT=$((2097152 + 4194304 + 8388608)); TEM=NVMTL_FREE_QUIET; ORDEM="D L L D D L"
case "${1:-}" in '') ;; samplers) BIT=16777216; TEM=NVMTL_BIND_QUICK; ORDEM="D L L D D L L D D L L D";;   # ganho menor: mais rodadas
  lista) BIT=33554432; TEM=NVMTL_LARGE_BATCHES; ORDEM="D L L D D L L D D L L D";;
  *) echo "nao conheco '$1'"; exit 1;; esac
T=$(mktemp -d /tmp/ab-cpu.XXXXXX); U=${SUDO_USER:-$(id -un)}
if [ -n "${ENSAIO:-}" ]; then cp "$F" "$T/xe-live"; F=$T/xe-live; ID=$$; app() { env "$@"; }
else [ "$(id -u)" = 0 ] || { echo "rode com sudo"; exit 1; }
  grep -aq "$TEM" "$P" || { echo "o plugin instalado nao tem a novidade: instale o pacote e reinicie"; exit 1; }
  ID=$(pgrep -x WindowServer); app() { launchctl asuser "$(id -u "$U")" sudo -u "$U" env "$@"; }; fi
ANTES=$(cat "$F"); read -r N1 N2 <<<"$ANTES" || true; N2=${N2:-0}
poe() { echo "$1" > "$F.novo"; chmod 644 "$F.novo"; mv -f "$F.novo" "$F"; }   # inteiro de uma vez
trap 'poe "$ANTES"; rm -rf "$T"' EXIT; trap 'exit 130' INT TERM
cp "$R/out/zoom-passos" "$T/z"; cp "$R/out/conta-processo" "$T/c"; chmod -R a+rX "$T"
echo "xe-live: $ANTES | compara a chave $BIT"
for m in A $ORDEM; do case $m in A) set -- aquecimento 0;; D) set -- desligadas 0;; L) set -- ligadas "$BIT";; esac
  poe "$N1 $(( (N2 & ~BIT) | $2 ))"; sleep 1.3   # o arquivo tem hora em segundos inteiros
  a=$("$T/c" "$ID"); app CENA=texto RITMO=1 "$T/z" 1 2>"$T/erro" > "$T/r" || true; b=$("$T/c" "$ID")
  [ -s "$T/r" ] || { echo "a janela de teste nao rodou:" >&2; tail -3 "$T/erro" >&2; exit 1; }
  echo "$a $b" | awk -v n="$1" '{q = $8 - $4; if (q < 1) q = 1; printf "== %-11s | %4d quadros | por quadro: %.3f milhoes de instrucoes, %.3f milhoes de ciclos, %.2f ms de CPU\n", n, $8 - $4, ($5 - $1) / q / 1e6, ($6 - $2) / q / 1e6, ($7 - $3) / q / 1e6}'
  cat "$T/r"
done | tee "$T/tudo" | grep -E '^==|passos do app|perdid' | cut -c1-170
awk '/^==/ {split($0, a, ": "); n = split(a[2], v, ", "); for (i = 1; i <= n; i++) { x = v[i] + 0; s[$2, i] += x; w[$2, i] = x }; k[$2]++; if ($2 != "aquecimento" && ++c % 2 == 0) for (i = 1; i <= n; i++) if (w["ligadas", i] < w["desligadas", i]) g[i]++} END {if (!k["desligadas"] || !k["ligadas"]) exit; u[1] = "milhoes de instrucoes"; u[2] = "milhoes de ciclos"; u[3] = "ms de CPU"; for (i = 1; i <= 3; i++) if (s["desligadas", i]) printf "media por quadro: %.2f -> %.2f %s (%+.1f %%), ligada menor em %d de %d pares\n", s["desligadas", i] / k["desligadas"], s["ligadas", i] / k["ligadas"], u[i], 100 * (s["ligadas", i] / k["ligadas"] / (s["desligadas", i] / k["desligadas"]) - 1), g[i], c / 2}' "$T/tudo" | tee -a "$T/tudo"
O=$R/out/ab-cpu-quadro-$(date +%H%M%S).txt; cp "$T/tudo" "$O"; [ -n "${ENSAIO:-}" ] || chown "$U" "$O"; echo "resultado: $O"

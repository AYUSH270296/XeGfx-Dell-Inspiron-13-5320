#!/bin/bash
# O teste dos Visions do tempo do WEX/XeGuC, agora no XeGfx: abre <copias> programas que leem paginas pelo Vision sem parar, presos na UHD, e a cada
# 5 s mostra os quadros da mesa, a espera da GPU por quadro, as falhas e a memoria livre. Para sozinho se a GPU falhar ou a memoria acabar.
#   bash g15/medir/visions.sh [copias=5] [minutos=10] [paralelo=8]      Ctrl-C para tudo.   Resultado em out/visions-<dia-hora>.txt
set -u; cd "$(dirname "$0")/../.." || exit 1
N=${1:-5} M=${2:-10} P=${3:-8}; X=out/visions; [ -x $X ] || swiftc -O g15/medir/visions.swift -o $X || exit 1
D=$(mktemp -d "${TMPDIR:-/tmp}/visions.XXXXXX"); R=out/visions-$(date +%d-%H%M%S).txt; pids=() vig=
s() { sysctl -n "$1" 2>/dev/null; }
livre() { memory_pressure -Q 2>/dev/null | awk '/free percentage/ {sub("%","",$NF); print $NF}'; }
gc6() { ioreg -r -k NVRMGC6Status -d1 -w0 | sed -n 's/.*"State"="\([a-z0-9]*\)".*/\1/p' | head -1; }
rend() { s debug.xegfx_busy | sed 's/now \([0-9]*\) render \([0-9]*\).*/\1 \2/'; }   # relogio e trabalho, em ns
falhas() { echo "$(s debug.xeaccel_iop_fail) $(s debug.xeaccel_iop_xe_async_lost) $(s debug.xeaccel_iop_xe_async_stuck) $(s debug.xeaccel_iop_xe_async_slow)"; }
fim() { trap - INT TERM; [ ${#pids[@]} = 0 ] || kill "${pids[@]}" 2>/dev/null; [ -z "$vig" ] || kill "$vig" 2>/dev/null; wait 2>/dev/null; }
trap 'echo parado; fim; exit 130' INT TERM
f0=$(falhas); q0=$(s debug.xeaccel_iop_ok); read -r t0 r0 < <(rend); ini=$(date '+%Y-%m-%d %H:%M:%S')
{ echo "$ini $N copias, $P pedidos cada, $M min | falhas antes (fail lost stuck slow): $f0 | RTX $(gc6) | memoria livre $(livre)%"; } | tee "$R"
caffeinate -di -t $((M * 60 + 900)) & vig=$!
for i in $(seq "$N"); do NVMTL_PROCESS_ENV=1 NVMTL_ML_ON_INTEL=1 $X "$P" "$M" intel > "$D/$i" 2>&1 & pids+=($!); done
baixo=0
while :; do
  vivos=0; for p in "${pids[@]}"; do kill -0 "$p" 2>/dev/null && vivos=$((vivos + 1)); done; [ $vivos -gt 0 ] || break
  # 5 s: quadros da mesa, a maior espera vista e quanto a GPU trabalhou
  mx=0; for k in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do v=$(s debug.xeaccel_iop_xe_async_us); [ "${v:-0}" -gt $mx ] && mx=$v; sleep 0.23; done
  q=$(s debug.xeaccel_iop_ok); read -r t r < <(rend); f=$(falhas); m=$(livre); dt=$(((t - t0) / 1000000)); [ $dt -gt 0 ] || dt=1
  echo "$(date +%T) abertos $vivos | mesa $(((q - q0) * 1000 / dt)) q/s, espera ate $((mx / 1000)) ms | GPU $(((r - r0) / dt / 10000))% | falhas $f | livre $m% | RTX $(gc6) | mudaram $(cat "$D"/* | grep -c mudou) erros $(cat "$D"/* | grep -c ERRO)" | tee -a "$R"
  q0=$q r0=$r t0=$t
  if [ "$f" != "$f0" ] && [ "${f% *}" != "${f0% *}" ]; then echo "A GPU FALHOU ($f0 -> $f): paro aqui" | tee -a "$R"; break; fi
  if [ "${m:-99}" -lt 8 ]; then baixo=$((baixo + 1)); else baixo=0; fi; [ $baixo -lt 3 ] || { echo "memoria acabando: paro aqui" | tee -a "$R"; break; }
done
fim
for i in $(seq "$N"); do echo "copia $i: $(grep -hE '^FIM' "$D/$i" || echo "nao terminou: $(tail -1 "$D/$i" | cut -c1-200)")"; done | tee -a "$R"
grep -hE 'mudou|ERRO' "$D"/* | cut -c1-200 | sort | uniq -c | sort -rn | head -20 >> "$R"
{ echo "== kernel"; perl -e 'alarm 60; exec @ARGV' /usr/bin/log show --start "$ini" --style compact --predicate 'process == "kernel" AND (eventMessage CONTAINS "XeGfx" OR eventMessage CONTAINS "NMXAccel" OR eventMessage CONTAINS "i915" OR eventMessage CONTAINS "GUC")' 2>/dev/null | grep -iE 'hang|reset|cat[ _]error|fault|fail|timeout|timed out|lost|wedged|out of memory|not ready' | cut -c1-230 | head -30; } | tee -a "$R"
echo "fim: $(falhas) | livre $(livre)% | resultado em $R"

#!/bin/bash
# Minimizar de verdade com a GPU cheia: abre N Visions, voce minimiza e restaura uma janela, e o log do macOS diz quanto durou cada animacao (normal: ~0,5 s) e
# quanto tempo a tela ficou parada ("Render::Server callback delayed"). A regra da fila da GPU (debug.xegfx_aging) fica no valor pedido o tempo todo e volta no fim.
#   bash g15/medir/janelas-carga.sh [regra=1] [segundos=60] [copias=5]
#   bash g15/medir/janelas-carga.sh log "2026-12-26 23:11:15" "2026-12-26 23:13:46"     so le o log desse periodo (sem senha)
cd "$(dirname "$0")/../.." || exit 1
ler() {
  local t; t=$(mktemp) || return 1
  perl -e 'alarm 80; exec @ARGV or die' /usr/bin/log show --start "$1" --end "$2" --style compact --info --predicate 'process == "WindowServer" AND (eventMessage CONTAINS "joined space" OR eventMessage CONTAINS "destroy space" OR eventMessage CONTAINS "callback delayed")' > "$t" 2>/dev/null
  /usr/bin/python3 -I - "$t" <<'PY'
import datetime as d, re, sys
L = []
for l in open(sys.argv[1], errors='replace'):
    m = re.match(r'(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3}) \S+\s+WindowServer\[\d+:\w+\] (.*)', l)
    if m: L.append((d.datetime.fromisoformat(m[1]), m[2]))
L.sort(key=lambda x: x[0]); dur = []
for i, (t, x) in enumerate(L):
    m = re.search(r'\[AddWindowToSpace\]: window (\w+) joined space (\w+)', x)
    if not m: continue
    e = next((a for a, y in L[i + 1:] if re.search(r'destroy space %s$' % m[2], y)), None)
    s = (e - t).total_seconds() if e else None; dur.append(s)
    print('animacao %s  %s' % (t.time().isoformat()[:12], 'nao terminou no periodo' if s is None else '%.2f s%s' % (s, '   <-- PAROU' if s > 1 else '')))
par = sorted({(t, float(m[1])) for t, x in L for m in [re.search(r'callback delayed by ([\d.]+)s', x)] if m})
for t, s in par: print('tela parada %.2f s, ate %s' % (s, t.time().isoformat()[:12]))
ok = [s for s in dur if s is not None and s <= 1]
print('RESUMO: %d animacoes de minimizar e restaurar, %d normais, %d pararam; tela parada %d vezes, pior %.2f s' % (len(dur), len(ok), len(dur) - len(ok), len(par), max([s for _, s in par], default=0)))
PY
  /usr/bin/trash "$t" 2>/dev/null
}
if [ "$1" = log ]; then ler "$2" "$3"; exit; fi
V=${1:-1}; SEG=${2:-60}; N=${3:-5}; O=debug.xegfx_aging; S=${ENSAIO:+1}; R=out/janelas-carga-$(date +%d-%H%M%S).txt; pids=()
s() { sysctl -n "$1" 2>/dev/null; }
[ -x out/visions ] || swiftc -O g15/medir/visions.swift -o out/visions || exit 1
antes=$(s $O); [ -n "$antes" ] || { echo "este boot nao tem $O"; exit 1; }
chave() { [ -n "$S" ] || [ "$(s $O)" = "$1" ] || sudo sysctl "$O=$1" > /dev/null; }
[ -n "$S" ] || sudo -v || exit 1
fim() { [ ${#pids[@]} -gt 0 ] && kill "${pids[@]}" 2>/dev/null; wait 2>/dev/null; pids=(); chave "$antes"; }
trap 'fim; exit 1' INT TERM
chave "$V"; f0=$(s debug.xeaccel_iop_fail); ini=$(date '+%Y-%m-%d %H:%M:%S')
echo "$ini regra $(s $O), $N Visions, $SEG s" | tee "$R"
for i in $(seq "$N"); do NVMTL_PROCESS_ENV=1 NVMTL_ML_ON_INTEL=1 out/visions 8 10 intel > /dev/null 2>&1 & pids+=($!); done
echo ">>> AGORA: minimize e restaure uma janela, sem parar, por $SEG segundos (umas 10 vezes)."
sleep "$SEG"; ate=$(date '+%Y-%m-%d %H:%M:%S'); echo ">>> Pode parar. Lendo o log (uns 30 s)."
fim; sleep 1; ler "$ini" "$ate" | tee -a "$R"
echo "falhas da GPU: $f0 -> $(s debug.xeaccel_iop_fail) | regra agora: $(s $O) | resultado em $R" | tee -a "$R"

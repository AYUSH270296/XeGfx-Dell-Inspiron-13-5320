# fase-pausa.py <trechos> <log do WindowServer>: conta de fase-pausa.sh. Acordada = CompositeLoop; troca real = fim do FrameLifetime. Tudo em ns do mesmo relogio.
import re, sys, math, statistics as st
P = None; w = []; v = []; vida = {}      # vida: fim -> quanto o quadro levou do comeco da composicao ate a tela
for l in open(sys.argv[2], errors='replace'):
    m = re.search(r'refresh_interval=(\d+)', l)
    if m and int(m[1]) > 10**6: P = int(m[1]) / 1e6
    b = re.search(r'begin_time#_##_#(\d+)', l); e = re.search(r'end_time#_##_#(\d+)', l)
    if 'CompositeLoop' in l and b: w.append(int(b[1]) / 1e6)
    elif 'FrameLifetime' in l and e: v.append(int(e[1]) / 1e6); vida[v[-1]] = (v[-1] - int(b[1]) / 1e6) if b else None
w.sort(); v.sort()
if not P or not v: sys.exit('o log nao tem os quadros do WindowServer: rode ate ~10 min depois do teste')
def circ(x):
    a = [2 * math.pi * i / P for i in x]; s = sum(map(math.sin, a)) / len(a); c = sum(map(math.cos, a)) / len(a)
    return (math.atan2(s, c) * P / 2 / math.pi) % P, math.hypot(s, c)
est = None; tot = {}; ordem = []
for l in open(sys.argv[1]):
    f = l.split()
    if f[0] == 'estado': est = f[1]; tot.setdefault(est, dict(p=0, q=0, g2=0, g3=0, ini=[], at=[], com=[], meio=[], mhz=[], dc=0)); ordem.append((est, []))
    elif f[0] == 'dc6' and len(f) == 3: tot[est]['dc'] += int(f[2]) - int(f[1])
    elif f[0] == 'anda':
        a, b, n = int(f[1]) / 1e6, int(f[2]) / 1e6, int(f[3]); q = [x for x in v if a <= x <= b + 2 * P]; k = [y - x for x, y in zip(q, q[1:])]; at = []
        for x in w:
            if a + 3 * P <= x <= a + 500:       # so o comeco: depois o macOS ja pode ter acertado a hora
                ant = [y for y in q if y <= x]
                if ant: at.append((x - ant[-1]) % P)
        t = tot[est]; t['p'] += n; t['q'] += len(q); t['g2'] += sum(1.5 * P < i < 2.5 * P for i in k); t['g3'] += sum(i >= 2.5 * P for i in k)
        if len(f) == 7: t['mhz'].append([int(x) if x.isdigit() else 0 for x in f[4:]])
        if q: t['ini'].append(q[0] - a)
        t['com'] += [vida[x] for x in q[:3] if vida[x]]; t['meio'] += [vida[x] for x in q[20:] if vida[x]]
        if len(at) > 5: m = circ(at)[0]; t['at'].append(m); ordem[-1][1].append('%.1f' % m)
print('periodo %.3f ms. "atraso" = quanto depois da troca real o macOS acorda; espalhado entre pausas = fora de hora' % P)
for e, t in tot.items():
    if not t['p'] or not t['at']: print(e, 'sem dados'); continue
    m, r = circ(t['at'])
    print('%s: %d passos, %d quadros (%.1f%%) | buracos de 2 vblanks %.1f%%, de 3 ou mais %.1f%% | 1o quadro em %.1f ms (pior %.1f) | atraso medio %.1f ms, concentracao %.2f (1 = sempre igual) | descansos DC6 %d'
          % (e, t['p'], t['q'], 100 * t['q'] / t['p'], 100 * t['g2'] / max(1, t['q']), 100 * t['g3'] / max(1, t['q']), st.median(t['ini']), max(t['ini']), m, r, t['dc']))
print('PREPARACAO: do comeco da composicao ate a tela, 3 primeiros quadros depois da pausa contra os do 21o em diante')
for e, t in tot.items():
    if t['com'] and t['meio']: print('%s: primeiros %.1f ms (pior %.1f, %.0f%% com 3+ vblanks) | meio %.1f ms (%.0f%% com 3+) | relogio no 1o, 3o e 20o passo: %s MHz' % (e, st.median(t['com']), max(t['com']),
        100 * sum(x > 2.5 * P for x in t['com']) / len(t['com']), st.median(t['meio']), 100 * sum(x > 2.5 * P for x in t['meio']) / len(t['meio']), '/'.join('%d' % st.median(c) for c in zip(*t['mhz'])) or '?'))
print('atraso por pausa (ms): ' + ' | '.join('%s %s' % (e, ' '.join(x)) for e, x in ordem))

#!/bin/bash
# The arithmetic of g15/medir/medir.py on invented measurements where the right answer is known: it must not find a difference that is not there,
# must find a small real one, must drop what background programs spoiled, and must say so when the Mac was too busy. No measuring here, ~10 s.
cd "$(dirname "$0")/../.." || exit 1
exec python3 -I - "$PWD/g15/medir/medir.py" <<'P'
import importlib.util, io, math, random, sys, tempfile, os
sp = importlib.util.spec_from_file_location('medir', sys.argv[1]); M = importlib.util.module_from_spec(sp); sp.loader.exec_module(M)
erros = 0
def ok(c, t):
    global erros; print(('ok   ' if c else 'FAIL ') + t); erros += not c
def inventa(r, dif, pares=10, fundo=.08, escondido=.02, so_b=0.0, leituras=0, deriva=.5):
    """One run: slow drift, noise of each reading (0.25 W; the G15 showed 0.06 to 0.28), background programs that wake up for a while and cost power
    (16% of the time), and spikes nobody owns. leituras=0: the block goes on until it has its good readings, as the meter does."""
    am = []; t = 0; fase = r.random() * 6.28; resta = 0; peso = 0.0
    for i in range(pares):
        for j, l in enumerate('AB' if i % 2 == 0 else 'BA'):
            x = boas = 0
            while x == 0 or (x <= leituras if leituras else M.falta(boas, x - 1)):
                if resta: resta -= 1
                elif r.random() < fundo: resta = r.randint(1, 4); peso = r.uniform(20, 150)
                f = r.uniform(1, 5) + (peso if resta else 0); w = 8 + (dif if l == 'B' else 0) + deriva * math.sin(fase + t / 95) + r.gauss(0, .25) + .04 * (f - 3)
                if r.random() < escondido: w += r.uniform(1, 4)
                if l == 'B' and r.random() < so_b: w += r.uniform(3, 6)
                a = {c: 0.0 for c in M.COL}; a.update(t=float(t), hz=60.0, lado=l, bloco=2 * i + j, vale=float(x > 0), W=w, outros=f, tela=60.0, fonte='tomada', fundo=f'mds {f:.1f}', nums='', num={}, ws=20.0, total=25 + f + r.uniform(0, 3)); am.append(a); t += 5
                if x: boas += M.limpa(a, M.limites(am, l))
                x += 1
    return am
res = lambda am: M.compara_ab(am, 'W', M.corta(am))
N = 400; r = random.Random(7)
falso = [res(inventa(r, 0)) for _ in range(N)]; v = sum(c['certo'] for c in falso); ok(v <= .06 * N, f'no difference: finds one in {v} of {N} runs (up to 6%)')
real = [res(inventa(r, -.3)) for _ in range(N)]; v = sum(c['certo'] and c['m'] < 0 for c in real); ok(v >= .9 * N, f'a real -0.30 W in 8 W: found in {v} of {N} runs (at least 90%)')
v = sum(c['lo'] <= -.3 <= c['hi'] for c in real); ok(v >= .9 * N, f'the 95% interval holds the real value in {v} of {N} runs')
ok(not any(c['certo'] and c['m'] > 0 for c in real), 'never the wrong sign')
err = sorted(abs(c['m'] + .3) for c in real)[int(.95 * N)]
curto = sorted(abs((lambda q: sum(b - a for a, b in q) / len(q))(M.pares(a, 'W', None)) + .3) for a in (inventa(r, -.3, pares=2, leituras=2) for _ in range(N)))[int(.95 * N)]
ok(err < .25 and curto > 2.5 * err, f'error of the result, 95 of 100 runs: {err:.2f} W; the old way (2 pairs of 10 s, nothing dropped): {curto:.2f} W')
am = inventa(r, -.3, fundo=0, escondido=0); alvo = [a for a in am if a['vale']][5:9]
for a in alvo: a['outros'] = 90.0; a['W'] += 5
pq = M.corta(am); ok([pq[id(a)] for a in alvo] == ['fundo'] * 4 and sum(v is not None for v in pq.values()) <= 6, 'readings with a busy background program are dropped, and few others')
am = inventa(r, 0, fundo=0, escondido=0); a = [x for x in am if x['vale']]; a[3]['tela'] = 120.0; a[8]['fonte'] = 'bateria'; a[12]['falhas'] = 1.0; a[20]['W'] += 9; a[30]['total'] += 50; pq = M.corta(am)
ok([pq[id(a[i])] for i in (3, 8, 12, 20, 30)] == ['taxa', 'tomada', 'falha', 'valor', 'curto'], 'another refresh rate, the charger, a GPU failure, a lone spike and programs that came and went are dropped')
am = inventa(r, 0, fundo=0, escondido=0)
for a in am: a['total'] += 40.0 if a['lado'] == 'A' else 0.0
ok('curto' not in M.corta(am).values(), 'a switch that makes the driver itself work more is measured, not dropped')
ok(all(id(x) not in pq for x in am if not x['vale']), 'the reading right after a change never counts')
am = inventa(r, 0, fundo=0, escondido=0)
for i, x in enumerate(am): x['outros'] = 200.0 if (x['bloco'] // 2) % 2 and i % 2 else 3.0
t = '\n'.join(M.conta(am)); ok('REFACA' in t and 'B MENOR' not in t and 'B MAIOR' not in t, 'a Mac busy half of the time: asks to do it again, no verdict')
am = inventa(r, -3); t = '\n'.join(M.conta(am, curto=True)); ok('B MENOR' not in t and 'ensaio' in t, 'less than 5 minutes a side: no verdict, even for a big difference')
t = '\n'.join(M.conta(am)); ok('B MENOR' in t and 'WindowServer' in t, 'the same data in a full run: verdict')
v = sum(res(inventa(r, 0, so_b=.03))['certo'] for _ in range(200)); ok(v <= 24, f'rare spikes only on one side do not become a verdict ({v} of 200)')
f = tempfile.NamedTemporaryFile('w', suffix='.tsv', delete=False, encoding='utf-8'); f.write('# a=x\n# b=y\n# minutos=5\n' + '\t'.join(M.COL) + '\n'); am = inventa(r, -.5); am[1]['nums'] = 'ms=12.5; ms=13.5'
for a in am: f.write('\t'.join(a[c] if c in M.TXT else f'{a[c]:.6f}' for c in M.COL) + '\n')
f.close(); c, bm = M.le(f.name); os.unlink(f.name); x, y = res(am), res(bm); ok(c['b'] == 'y' and abs(x['m'] - y['m']) < 1e-4 and bm[1]['num'] == {'ms': [12.5, 13.5]}, 'the recorded file gives the same result')
a = {'1': (5, 1.0, '/x/WindowServer'), '2': (9, 2.0, '/x/mds'), '3': (7, 1.0, '/x/teste')}; b = {'1': (5, 2.0, '/x/WindowServer'), '2': (9, 2.5, '/x/mds'), '3': (7, 1.5, '/x/teste'), '4': (8, .25, '/A b/Safari'), '5': (os.getpgrp(), 9.0, 'ps')}
ok(M.parcelas(a, b, 5, 7, ['safari']) == (20.0, 15.0, 10.0, 'mds 10.0'), 'each program goes to its place: WindowServer, the test, the background, not this meter')
ok(M.nomes_usb('+-o Root  <a>\n  +-o XHCI@14000000  <b>\n    +-o USB Receiver@14a00000  <c>\n    +-o AW-ELC@14700000  <d>\n') == 'AW-ELC, USB Receiver' and M.nomes_usb('+-o Root\n') == 'nada', 'the USB devices are listed by name')
print('failures:', erros); sys.exit(bool(erros))
P

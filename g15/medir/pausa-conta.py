#!/usr/bin/env python3
"""Conta de g15/medir/ab-pausa-longa.sh. Cada linha do .tsv: taxa, chave, W, W dos nucleos, C2, C3, C6, C8, C10, outros programas (% de um nucleo), taxa vista.
Sai da conta, dos dois lados igual e sem olhar os watts: trecho em que os outros programas passaram de 2 x a mediana + 5 pontos, ou em outra taxa.
O resultado e a mediana das diferencas entre trechos vizinhos (com a chave menos sem)."""
import sys
from statistics import median
def q(v, p): v = sorted(v); i = (len(v) - 1) * p; a = int(i); b = min(a + 1, len(v) - 1); return v[a] + (v[b] - v[a]) * (i - a)
n = lambda x, d=1: f'{x:.{d}f}'.replace('.', ',')
def conta(linhas):
    fora = {}; r = []
    d = [[float(x.replace(',', '.')) for x in l.split('\t')] for l in linhas if l.strip()]
    if not d: return ['nenhum trecho']
    lim = 2 * median(x[9] for x in d) + 5; r.append(f'trechos: {len(d)}; fora da conta: outros programas acima de {n(lim)}% de um nucleo')
    for hz in dict.fromkeys(int(x[0]) for x in d):
        t = [x for x in d if int(x[0]) == hz]; bom = [x[9] <= lim and int(x[10]) == hz for x in t]
        lado = {k: [x for x, b in zip(t, bom) if b and int(x[1]) == k] for k in (0, 1)}
        dif = []; nuc = []
        for i in range(0, len(t) - 1, 2):
            if bom[i] and bom[i + 1]:
                a, b = (t[i], t[i + 1]) if t[i][1] == 0 else (t[i + 1], t[i]); dif.append(b[2] - a[2]); nuc.append(b[3] - a[3])
        r.append(f'{hz} Hz ({len(t) - sum(bom)} de {len(t)} trechos fora)')
        for k in (0, 1):
            v = lado[k]
            if v: r.append(f'   chave {k}: {n(median(x[2] for x in v), 2)} W (metade entre {n(q([x[2] for x in v], .25), 2)} e {n(q([x[2] for x in v], .75), 2)}), nucleos {n(median(x[3] for x in v), 2)} W, '
                           f'descanso do chip: C2 {median(x[4] for x in v):.0f}% C6 {median(x[6] for x in v):.0f}% C8 {median(x[7] for x in v):.0f}% C10 {median(x[8] for x in v):.0f}%')
        if len(dif) < 4: r.append('   poucos pares bons: nao da para concluir'); continue
        m = median(dif); baixo = sum(x < 0 for x in dif); certo = max(baixo, len(dif) - baixo) >= 0.85 * len(dif) and abs(m) >= 0.1
        r.append(f'   com a chave: {"+" if m > 0 else ""}{n(m, 2)} W (nucleos {n(median(nuc), 2)}), gastou menos em {baixo} de {len(dif)} pares -> ' + (('GANHA' if m < 0 else 'PIORA') if certo else 'sem diferenca clara'))
    return r
if __name__ == '__main__': print('\n'.join(conta(open(sys.argv[1]).read().split('\n'))))

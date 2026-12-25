# Onde a GPU gasta por tamanho de tela: le as marcas de fase e o log de passadas do WindowServer (passtime). Usado pelo ab-pixels.sh.
#   python3 -I pixels-gpu.py marcas log saida-bruta
import sys, collections as C
M = [l.split() for l in open(sys.argv[1])]; M = [(float(m[0]), int(m[1]), " ".join(m[2:4]) if len(m) > 3 else "parado") for m in M if len(m) > 2]
L = open(sys.argv[2], errors="replace").read().split("\n"); bruto = open(sys.argv[3], "w")
ALT = {1920: 1080, 2560: 1440, 3200: 1800, 3840: 2160}; D = C.defaultdict(lambda: C.defaultdict(list)); cob = C.Counter(); ult = None
for (t0, n0, f), (t1, n1, _) in zip(M, M[1:]):
    if n1 > n0: ult = t1
    if ult and t1 - ult < 0.06: cob[f] += t1 - t0
    for l in L[n0:n1]:
        w = l.split()
        if f == "parado" or len(w) < 24 or w[2] != "pass": continue
        bruto.write(f + " " + l + "\n"); x, y = w[4].split("x")
        D[f][w[1]].append((int(x) * int(y), float(w[8]) / 1000, float(w[10]) / 1000, int(w[17]), int(w[19]), int(w[21]), max(0, int(w[23]))))
def reta(p):
    n = len(p); sx = sum(a for a, _ in p); sy = sum(b for _, b in p); k = n * sum(a * a for a, _ in p) - sx * sx
    b = (n * sum(a * c for a, c in p) - sx * sy) / k if k else 0; return (sy - b * sx) / n, b
print("GPU DO WINDOWSERVER, por envio (cronometro de cada passada; so ele, nao o desenho do app)")
for cena in ("vazia", "texto"):
    P = []; T = C.defaultdict(dict)
    print("\n%s\n  largura | envios | passadas | GPU ms (+ entre passadas) | telas pintadas por envio | ns por pixel pintado | GPU ocupada" % cena.upper())
    for lw in sorted(ALT):
        d = D.get("%d %s" % (lw, cena))
        if not d: continue
        tela = lw * ALT[lw]; n = len(d); ps = [p for c in d.values() for p in c]; g = sum(p[1] for p in ps); v = sum(p[2] for p in ps); px = sum(p[6] for p in ps)
        P.append((tela / 1e6, g / n)); print("  %7d | %6d | %8.1f | %8.2f (+%5.2f) | %8.2f | %8.2f | %5.0f %%" % (lw, n, len(ps) / n, g / n, v / n, px / n / tela, 1e6 * g / max(1, px), (g + v) / 10 / max(cob["%d %s" % (lw, cena)], .01)))
        for a, ms, _, des, car, lin, pp in ps:
            k = ("tela   " if a > .85 * tela else "grande " if a > .2 * tela else "pequena", "linear" if lin else "blocos", "por cima" if car else "do zero ")
            t = T[k].setdefault(lw, [0, 0., 0]); t[0] += 1 / n; t[1] += ms / n; t[2] += pp / n / tela
    if len(P) > 2:
        a, b = reta(P); v = a + b * P[0][0]; print("  GPU por envio: fixo %.2f ms + %.2f ms por Mpixel -> em 1080p, %.0f %% e pixel (erro ate %.2f ms)" % (a, b, 100 * min(1, b * P[0][0] / v), max(abs(y - a - b * x) for x, y in P)))
    print("  tipo de passada (tamanho, memoria, modo): em cada largura, ms por envio / quantas / telas pintadas")
    for k, t in sorted(T.items(), key=lambda q: -max(x[1] for x in q[1].values()))[:8]:
        print("   %s %s %s: " % k + " | ".join("%d %.2f / %.1f / %.2f" % (lw, t[lw][1], t[lw][0], t[lw][2]) for lw in sorted(t)))

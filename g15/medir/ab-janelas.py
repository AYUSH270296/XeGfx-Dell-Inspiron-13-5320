# Le a saida do ab-janelas.sh:  python3 g15/medir/ab-janelas.py out/ab-janelas-<data>.txt
import re, sys
from statistics import median
t = open(sys.argv[1]).read(); print(t.split("\n")[0]); r = []
for b in re.split(r"^== ", t, flags=re.M)[1:]:
    d = {"nome": b.split()[0]}
    for k in ("entrar", "sair"):
        v = [tuple(map(float, x)) for x in re.findall(k + r" +\| +(\d+) q/s .*?maior (\d+) ms.*?> 25 ms: (\d+).*?GPU (\d+) MHz.*?WS (\d+)%", b)]
        if v: d[k] = [sum(x[i] for x in v) / len(v) for i in range(5)]
    for k in ("minimizar", "restaurar", "maximizar", "reduzir"):
        m = re.search(k + r" +\| quadros em 0,6 s: +(\d+) .*?maior buraco ms: +(\d+)", b); w = re.search(k + r".*\n +WindowServer (\d+)%", b)
        if m and w: d[k] = [int(m[1]) / .6, float(m[2]), None, None, float(w[1])]
    m = re.search(r"quadros perdidos: (\d+)", b); d["perdidos"] = int(m[1]) if m else -1; r.append(d)
print("%-10s %-28s %-28s %-22s" % ("", "quadros/s  deslig. -> lig.", "maior buraco ms", "WindowServer %"))
for k in ("entrar", "sair", "minimizar", "restaurar", "maximizar", "reduzir"):
    c = []
    for i in (0, 1, 4):
        x = {n: [d[k][i] for d in r if d["nome"] == n and k in d] for n in ("desligadas", "ligadas")}
        c.append("%5.1f -> %5.1f" % (median(x["desligadas"]), median(x["ligadas"])) if x["desligadas"] and x["ligadas"] else "-")
    print("%-10s %-28s %-28s %-22s" % (k, *c))
print("quadros perdidos por rodada:", " ".join("%s %d" % (d["nome"][0].upper(), d["perdidos"]) for d in r))
for n in ("desligadas", "ligadas"):
    s = [sum(d[k][2] for k in ("entrar", "sair") if k in d) * 2 for d in r if d["nome"] == n]; print("pulos (> 25 ms) na tela cheia, por rodada, %-10s: %s" % (n, " ".join("%.0f" % x for x in s)))

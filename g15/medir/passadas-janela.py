# Le o bruto de passadas-janela.sh: pixels pintados por quadro, por tipo de alvo, contra a area que mudou de verdade.
import re, sys, collections as C
F, at = C.OrderedDict(), None
for l in open(sys.argv[1], errors="replace"):
    w = l.split()
    if not w: continue
    if w[0] == "fase": at = F.setdefault(w[1], dict(q=int(w[3]), s=float(w[5]), p=[], r="")); continue
    if w[0] == "resumo": F[w[1]]["r"] = l.split(None, 2)[2].strip() if len(w) > 2 else ""; continue
    if at and w[0] == "cb" and len(w) >= 26 and w[2] == "pass":
        a, b = map(int, w[4].split("x"))
        at["p"].append(dict(cb=w[1], n=int(w[3]), w=a, h=b, us=float(w[8]), gap=float(w[10]), fs=[x for x in w[12:16] if x != "00000000"],
                            d=int(w[17]), load=int(w[19]), lin=int(w[21]), px=max(int(w[23]), 0), kpx=int(w[30]) if len(w) > 30 else 0))
for f, v in F.items():
    q, p = max(v["q"], 1), v["p"]
    print("\n== %s: %d quadros em %.0f s, %.1f envios e %.1f passadas por quadro" % (f, v["q"], v["s"], len({x["cb"] for x in p}) / q, len(p) / q))
    print("   " + v["r"][:260])
    print("   por quadro: %.2f Mpx pintados, %.2f Mpx copiados, %.2f ms em passadas, %.2f ms entre elas" %
          (sum(x["px"] for x in p) / q / 1e6, sum(x["kpx"] for x in p) / q / 1e3, sum(x["us"] for x in p) / q / 1e3, sum(x["gap"] for x in p) / q / 1e3))
    g = [x for x in p if x["fs"][:1] == ["76617ad6"]]                  # GPUPass do CoreDisplay, sem cor nem escala: copia pura
    print("   copia final para a tela (GPUPass): %.2f por quadro, %.2f ms por quadro" % (len(g) / q, sum(x["us"] for x in g) / q / 1e3))
    k = C.defaultdict(lambda: [0, 0, 0.0, 0])
    for x in p:
        m = k["%dx%d" % (x["w"], x["h"]), "carrega" if x["load"] else "limpa", "linear" if x["lin"] else "blocos", " ".join(x["fs"][:4])]
        m[0] += 1; m[1] += x["px"]; m[2] += x["us"]; m[3] += x["d"]
    for t, m in sorted(k.items(), key=lambda y: -y[1][2])[:9]:
        print("   %5.2f ms/quadro  %4.2f passadas/quadro  %5.2f Mpx cada  %5.2f ns/px  %4.1f desenhos  %-10s %-7s %-6s %s" %
              (m[2] / q / 1e3, m[0] / q, m[1] / m[0] / 1e6, m[2] * 1e3 / max(m[1], 1), m[3] / m[0], *t))

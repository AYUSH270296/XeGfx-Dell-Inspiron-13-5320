// A mesma animacao de janela em 1080p, 1440p, 1800p e 4K reduzido (xeintelfbhidpi=1): o que cresce com os pixels e a GPU desenhando ou a
// memoria; o que nao muda e custo fixo (CPU, envio, espera). Troca o modo sozinho (na taxa de TAXA=, ou a maior), na ida e na volta; se morrer, o macOS repoe o modo.
//   swiftc -O g15/medir/pixels.swift -o out/pixels && out/pixels [voltas=3]        (com o relogio da GPU fixo: sudo bash g15/medir/ab-pixels.sh)
// O tempo de GPU vem do ab-pixels.sh (cronometro por passada): debug.xegfx_busy adianta com a GPU parada e congela ate alcancar, nao serve em
// trechos curtos. IDA=1: so do menor para o maior. FASE=arquivo: escreve la "<largura> <cena>" durante cada animacao e "parado" fora dela.
import AppKit
import QuartzCore
func sc(_ n: String) -> Int64 { var v: Int64 = 0; var s = 8; return sysctlbyname(n, &v, &s, nil, 0) == 0 ? (s == 4 ? v & 0xffffffff : v) : 0 }
func st(_ n: String) -> [Substring] { var s = 0; guard sysctlbyname(n, nil, &s, nil, 0) == 0, s > 0 else { return [] }; var b = [UInt8](repeating: 0, count: s + 64); s = b.count
  return sysctlbyname(n, &b, &s, nil, 0) == 0 ? String(decoding: b.prefix(s).prefix { $0 != 0 }, as: UTF8.self).split(separator: " ").map { $0 } : [] }
func depois(_ n: String, _ k: String) -> Double { let p = st(n); guard let i = p.firstIndex(where: { $0 == k }), i + 1 < p.count else { return 0 }; return Double(p[i + 1]) ?? 0 }
let env = ProcessInfo.processInfo.environment
func fase(_ s: String) { if let p = env["FASE"] { try? s.write(toFile: p, atomically: false, encoding: .utf8) } }
func cpuProc() -> Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e6 }
func roda(_ c: String, _ a: [String]) -> String { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: c); p.arguments = a; p.standardOutput = o; p.standardError = FileHandle.nullDevice
  guard (try? p.run()) != nil else { return "" }; let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
let ws = roda("/usr/bin/pgrep", ["-x", "WindowServer"])
func wsMs() -> Double { roda("/bin/ps", ["-o", "cputime=", "-p", ws]).split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) } * 1000 }   // de 10 em 10 ms
nonisolated(unsafe) var q: [(Double, Int64)] = [], clk: [Double] = []; let lk = NSLock()
let th = Thread { var u = sc("debug.xeaccel_iop_ok"), i = 0
  while true { let v = sc("debug.xeaccel_iop_ok"); if v != u { let a = (CACurrentMediaTime(), v - u); lk.withLock { q.append(a) }; u = v }
    i += 1; if i % 100 == 0 { let f = depois("debug.xegfx_freq", "act"); lk.withLock { clk.append(f) } }; usleep(300) } }
th.qualityOfService = .userInteractive; th.start()
let voltas = CommandLine.arguments.count > 1 ? max(1, Int(CommandLine.arguments[1]) ?? 3) : 3
let app = NSApplication.shared; app.setActivationPolicy(.regular)
func espera(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
final class Liso: NSView { override var isOpaque: Bool { true }; override func draw(_ r: NSRect) { NSColor.windowBackgroundColor.setFill(); r.fill() } }
final class Ritmo: NSObject { let w: NSWindow, de: NSRect, ate: NSRect, n: Int; var i = 0, l: CADisplayLink?, t: [Double] = []
  init(_ w: NSWindow, _ ate: NSRect, _ n: Int) { self.w = w; de = w.frame; self.ate = ate; self.n = n }
  @objc func passo(_ l: CADisplayLink) { i += 1; let k = CGFloat(i) / CGFloat(n), f = { (a: CGFloat, b: CGFloat) in (a + (b - a) * k).rounded() }; t.append(CACurrentMediaTime())
    w.setFrame(NSRect(x: f(de.minX, ate.minX), y: f(de.minY, ate.minY), width: f(de.width, ate.width), height: f(de.height, ate.height)), display: true); if i >= n { t.append(CACurrentMediaTime()); l.invalidate(); self.l = nil } }
  func roda() { l = w.displayLink(target: self, selector: #selector(passo(_:))); l?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120); l?.add(to: .main, forMode: .common); while l != nil { espera(0.005) } } }
struct M { var passos = 0.0, s = 0.0, quadros = 0.0, ws = 0.0, app = 0.0, maior = 0.0, clk: [Double] = [] 
  static func + (a: M, b: M) -> M { M(passos: a.passos + b.passos, s: a.s + b.s, quadros: a.quadros + b.quadros, ws: a.ws + b.ws, app: a.app + b.app, maior: max(a.maior, b.maior), clk: a.clk + b.clk) } }
let d = CGMainDisplayID(), antes = CGDisplayCopyDisplayMode(d)!
let todos = (CGDisplayCopyAllDisplayModes(d, [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary) as? [CGDisplayMode]) ?? []
// TAXA=60 ou 120 escolhe a taxa; sem ela, a maior (a 60 Hz o ritmo bate no teto: la vale olhar a folga, nao os passos/s)
// base: o maior modo 1x (1080p no painel), mesmo que a tela esteja agora em HiDPI; no fim volta ao modo de antes
let nat = todos.filter { $0.pixelWidth == $0.width }.map { $0.width }.max() ?? antes.width
let iguais = todos.filter { $0.width == nat && $0.pixelWidth == nat }, taxa = Double(env["TAXA"] ?? "")
if let t = taxa, !iguais.contains(where: { $0.refreshRate.rounded() == t }) { print("a tela nao tem \(Int(t)) Hz"); exit(1) }
let base = iguais.filter { taxa == nil || $0.refreshRate.rounded() == taxa }.max { $0.refreshRate < $1.refreshRate } ?? antes
// so tamanhos com linha multipla de 512 bytes: a tela em blocos vale em todos eles
let grandes = todos.filter { $0.pixelWidth == 2 * $0.width && $0.pixelWidth > base.pixelWidth && $0.pixelWidth * 4 % 512 == 0 && $0.refreshRate.rounded() == base.refreshRate.rounded() }
var modos = [base]; for m in grandes.sorted(by: { $0.pixelWidth < $1.pixelWidth }) where modos.last!.pixelWidth != m.pixelWidth { modos.append(m) }
if modos.count == 1 { print("SEM OS MODOS MAIORES neste boot (falta xeintelfbhidpi=1): so 1080p, serve de ensaio") }
func usa(_ m: CGDisplayMode) -> Bool { var c: CGDisplayConfigRef?; CGBeginDisplayConfiguration(&c); CGConfigureDisplayWithDisplayMode(c, d, m, nil); return CGCompleteDisplayConfiguration(c, .forAppOnly) == .success }
print("WindowServer \(ws), \(Int(base.refreshRate.rounded())) Hz, tamanhos: " + modos.map { "\($0.pixelWidth)x\($0.pixelHeight)" }.joined(separator: " ") + ", \(voltas) voltas"); fflush(stdout)
func cenaMede(_ cena: String, _ larg: Int) -> M { let v = NSScreen.main!.visibleFrame, peq = NSRect(x: v.minX + v.width * 0.18, y: v.minY + v.height * 0.2, width: v.width * 0.47, height: v.height * 0.6)
  let w = NSWindow(contentRect: peq, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.title = "Teste de pixels (fecha sozinho)"
  if cena == "texto" { let t = NSTextView(frame: w.contentLayoutRect); t.string = String(repeating: "Texto de teste para a janela do G15. ", count: 250); t.autoresizingMask = [.width, .height]; w.contentView = t } else { w.contentView = Liso() }
  w.setFrame(peq, display: true); w.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true); espera(0.6)
  Ritmo(w, v, 20).roda(); w.setFrame(peq, display: true); espera(0.5); var r = M()   // a 1a, fora da conta, prepara shaders e memoria
  for _ in 0..<voltas { lk.withLock { q.removeAll(); clk.removeAll() }; let c = wsMs(), a = cpuProc(), x = Ritmo(w, v, 60); fase("\(larg) \(cena)"); x.roda(); let a1 = cpuProc(); fase("parado"); espera(0.06); let c1 = wsMs()
    let ini = x.t.first!, fim = x.t.last! + 0.05, s = lk.withLock { q }.filter { $0.0 >= ini && $0.0 <= fim }
    r = r + M(passos: Double(x.t.count - 2), s: x.t[x.t.count - 2] - ini, quadros: Double(s.reduce(0) { $0 + $1.1 }), ws: c1 - c, app: a1 - a, maior: zip(s.dropFirst(), s).map { ($0.0 - $1.0) * 1000 }.max() ?? 0, clk: lk.withLock { clk }.filter { $0 > 0 })
    w.setFrame(peq, display: true); espera(0.35) }
  w.close(); espera(0.2); return r }
var tab: [String: [Int: M]] = ["vazia": [:], "texto": [:]], falhas0 = sc("debug.xeaccel_iop_fail"), perd0 = sc("debug.xeaccel_iop_xe_async_lost")
func f(_ v: Double, _ n: Int = 5, _ c: Int = 1) -> String { let s = String(format: "%.\(c)f", v); return String(repeating: " ", count: max(0, n - s.count)) + s }
let ordem = env["IDA"] != nil ? modos : modos.count == 1 ? [base, base] : modos + modos.reversed()
fase("parado")
for m in ordem { let agora = CGDisplayCopyDisplayMode(d)!
  if agora.pixelWidth != m.pixelWidth || agora.refreshRate.rounded() != m.refreshRate.rounded() { guard usa(m) else { print("nao trocou para \(m.pixelWidth)x\(m.pixelHeight)"); continue }; espera(2.5) }
  guard let n = CGDisplayCopyDisplayMode(d), n.pixelWidth == m.pixelWidth, n.refreshRate.rounded() == m.refreshRate.rounded() else { print("o modo \(m.pixelWidth) nao ficou"); continue }
  let o0 = sc("debug.xeaccel_iop_ok"), b0 = sc("debug.xeaccel_iop_xe_tile_ok"); espera(1)
  let qpar = sc("debug.xeaccel_iop_ok") - o0
  for c in ["vazia", "texto"] { let r = cenaMede(c, m.pixelWidth); tab[c]![m.pixelWidth] = (tab[c]![m.pixelWidth] ?? M()) + r }
  print("  \(m.pixelWidth)x\(m.pixelHeight): feito; parado antes \(qpar) quadros/s; quadros em blocos \(sc("debug.xeaccel_iop_xe_tile_ok") - b0) de \(sc("debug.xeaccel_iop_ok") - o0)"); fflush(stdout) }
_ = usa(antes); espera(1)
func reta(_ p: [(Double, Double)]) -> (Double, Double) { let n = Double(p.count), sx = p.reduce(0) { $0 + $1.0 }, sy = p.reduce(0) { $0 + $1.1 }, xx = p.reduce(0) { $0 + $1.0 * $1.0 }, xy = p.reduce(0) { $0 + $1.0 * $1.1 }, k = n * xx - sx * sx
  if k == 0 { return (sy / n, 0) }; let b = (n * xy - sx * sy) / k; return ((sy - b * sx) / n, b) }
let nomes: [(String, (M) -> Double)] = [("tempo por passo do app", { $0.s * 1000 / $0.passos }), ("CPU do WindowServer por quadro", { $0.ws / $0.quadros }), ("CPU do app por passo", { $0.app / $0.passos })]
for c in ["vazia", "texto"] { print("\n\(c.uppercased())\n  tamanho      Mpix | passos/s quadros/s maior buraco | ms por passo | CPU do WindowServer ms por quadro | CPU do app ms por passo | relogio MHz")
  for m in modos { guard let r = tab[c]![m.pixelWidth], r.passos > 0, r.quadros > 0 else { continue }
    print("  \(m.pixelWidth)x\(m.pixelHeight)  \(f(Double(m.pixelWidth * m.pixelHeight) / 1e6, 5, 2)) | \(f(r.passos / r.s, 6)) \(f(r.quadros / r.s, 8)) \(f(r.maior, 9, 0)) ms | \(f(nomes[0].1(r), 8)) | \(f(nomes[1].1(r), 10, 2)) | \(f(nomes[2].1(r), 10, 2)) | \(f(r.clk.reduce(0, +) / Double(max(1, r.clk.count)), 6, 0))") }
  guard modos.count > 1 else { continue }
  for (n, g) in nomes { let p = modos.compactMap { m in tab[c]![m.pixelWidth].flatMap { $0.passos > 0 && $0.quadros > 0 ? (Double(m.pixelWidth * m.pixelHeight) / 1e6, g($0)) : nil } }; guard p.count > 2 else { continue }
    let (a, b) = reta(p), x = p[0].0, v = a + b * x, erro = p.map { abs($0.1 - (a + b * $0.0)) }.max()!
    print("  \(n): fixo \(f(a, 0, 2)) ms + \(f(b, 0, 2)) ms por Mpixel -> em 1080p, \(f(100 * max(0, min(1, a / v)), 0, 0)) % fixo e \(f(100 * max(0, min(1, b * x / v)), 0, 0)) % pixels (a reta erra ate \(f(erro, 0, 2)) ms)") } }
print("\nfalhas \(sc("debug.xeaccel_iop_fail") - falhas0), perdidos \(sc("debug.xeaccel_iop_xe_async_lost") - perd0), modo agora \(CGDisplayCopyDisplayMode(d)!.pixelWidth)x\(CGDisplayCopyDisplayMode(d)!.pixelHeight) a \(Int(CGDisplayCopyDisplayMode(d)!.refreshRate.rounded())) Hz"); exit(0)

// visions <paralelo=8> <minutos=10> <intel|nvidia|cpu>: um "vision" do teste antigo (WEX/XeGuC): paginas inteiras de texto lidas sem parar pelo
// Vision, <paralelo> ao mesmo tempo. Confere cada leitura com o texto desenhado e com a 1a leitura da mesma pagina: pagina que muda = conta errada.
// Os modelos so ficam na UHD com NVMTL_PROCESS_ENV=1 NVMTL_ML_ON_INTEL=1. Quem abre varios e vigia a GPU: visions.sh.
//   swiftc -O g15/medir/visions.swift -o out/visions
import Foundation
import Vision
import CoreML
import CoreGraphics
import CoreText
import Metal

let args = CommandLine.arguments
let par = args.count > 1 ? Int(args[1]) ?? 8 : 8
let minutes = args.count > 2 ? Double(args[2]) ?? 10 : 10
let want = args.count > 3 ? args[3].lowercased() : "intel"

func log(_ s: String) {
  let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
  print("\(f.string(from: Date())) \(s)"); fflush(stdout)
}

let words = ["GPU", "walker", "semaphore", "context", "Vision", "document", "recognition", "Tahoe",
             "UHD", "Raptor", "Lake", "macOS", "kernel", "submission", "firmware", "doorbell", "queue",
             "pipeline", "texture", "compute", "render", "stamp", "engine", "reset", "OpenCore"]

nonisolated(unsafe) var verdade: [Int: String] = [:]
func makeImage(w: Int, h: Int, seed: Int) -> CGImage {
  let cs = CGColorSpaceCreateDeviceRGB()
  let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
  var rng = UInt64(seed &* 2654435761 &+ 12345)
  func rnd(_ n: Int) -> Int { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Int((rng >> 33) % UInt64(n)) }
  let fontSize = CGFloat(max(14, h / 90))
  let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
  var y = CGFloat(h) - fontSize * 2
  var nl = 0
  while y > fontSize { nl += 1
    var line = ""
    for _ in 0..<(6 + rnd(8)) { line += words[rnd(words.count)] + (rnd(5) == 0 ? ", " : " ") }
    if rnd(6) == 0 { line = "\(rnd(999)). " + line }
    verdade[seed, default: ""] += line + " "
    let attr = NSAttributedString(string: line, attributes: [
      NSAttributedString.Key(kCTFontAttributeName as String): font,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: 1)])
    let ctl = CTLineCreateWithAttributedString(attr)
    ctx.textPosition = CGPoint(x: fontSize * 2, y: y); CTLineDraw(ctl, ctx)
    y -= fontSize * (rnd(4) == 0 ? 2.6 : 1.5)
  }
  return ctx.makeImage()!
}

func gpuRestarts() -> Set<String> {
  let d = "/Library/Logs/DiagnosticReports"
  let all = (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []
  return Set(all.filter { $0.contains("gpuRestart") })
}

// GPU escolhida
var chosen: MTLDevice? = nil
if want != "auto" && want != "cpu" {
  for d in MTLCopyAllDevices() {
    let n = d.name.lowercased()
    if (want == "intel" && (n.contains("intel") || n.contains("uhd"))) || (want == "nvidia" && (n.contains("nvidia") || n.contains("rtx") || n.contains("geforce"))) { chosen = d }
  }
  guard chosen != nil else { log("GPU '\(want)' nao encontrada: \(MTLCopyAllDevices().map { $0.name })"); exit(2) }
}

func request() -> RecognizeDocumentsRequest {
  var r = RecognizeDocumentsRequest()
  if want == "cpu" { for (stage, devs) in r.supportedComputeStageDevices {
    if let c = devs.first(where: { if case .cpu = $0 { return true }; return false }) { r.setComputeDevice(c, for: stage) } }; return r }
  if let dev = chosen {
    for (stage, devs) in r.supportedComputeStageDevices {
      if let g = devs.first(where: { if case .gpu(let m) = $0 { return m.metalDevice.registryID == dev.registryID }; return false }) {
        r.setComputeDevice(g, for: stage)
      }
    }
  }
  return r
}

let probe = request()
log("GPU: \(chosen?.name ?? "auto") | paralelo \(par) | \(Int(minutes)) min")
for (stage, devs) in probe.supportedComputeStageDevices {
  log("  estagio \(stage): \(devs.map { "\($0)" }.joined(separator: ", "))")
}

let sizes = [(3000, 4000), (2480, 3508), (1700, 2200), (1240, 1754)]
log("gerando imagens...")
var images: [CGImage] = []
for i in 0..<8 { let s = sizes[i % sizes.count]; images.append(makeImage(w: s.0, h: s.1, seed: i)) }


func pal(_ t: String) -> [String: Int] { var d: [String: Int] = [:]
  for w in t.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) { d[String(w), default: 0] += 1 }; return d }

let lk = NSLock(); nonisolated(unsafe) var feitos = 0, erros = 0, mudou = 0, soma = 0.0, pior = 0.0
nonisolated(unsafe) var base: [Int: Int] = [:], menor: [Int: Int] = [:], maior: [Int: Int] = [:]
let ini = Date(), ate = ini.addingTimeInterval(minutes * 60), sem = DispatchSemaphore(value: 0)
let certas = (0..<8).map { pal(verdade[$0] ?? "") }, totais = certas.map { $0.values.reduce(0, +) }
Task {
  await withTaskGroup(of: Void.self) { g in
    for w in 0..<par { g.addTask {
      var i = w
      while Date() < ate {
        let t0 = Date(), n = i % images.count
        do {
          let r = try await request().perform(on: images[n]), s = Date().timeIntervalSince(t0)
          let o = pal(r.map { $0.document.text.transcript }.joined(separator: "\n")), ok = certas[n].reduce(0) { $0 + min($1.value, o[$1.key] ?? 0) }
          lk.withLock { feitos += 1; soma += s; pior = max(pior, s); if base[n] == nil { base[n] = ok } else if base[n] != ok { mudou += 1; log("pagina \(n) mudou: \(ok) palavras, antes \(base[n]!), de \(totais[n])") }
            menor[n] = min(menor[n] ?? ok, ok); maior[n] = max(maior[n] ?? ok, ok) }
        } catch { lk.withLock { erros += 1 }; log("ERRO pagina \(n): \(error)") }
        i += 1
      } } } }
  sem.signal()
}
sem.wait()
let pg = (0..<8).compactMap { menor[$0] == nil ? nil : "\($0)=\(menor[$0]!)" + (menor[$0]! == maior[$0]! ? "" : "-\(maior[$0]!)") + "/\(totais[$0])" }.joined(separator: " ")
print("FIM pedidos \(feitos) erros \(erros) mudaram \(mudou) medio \(String(format: "%.1f", soma / Double(max(feitos, 1))))s pior \(String(format: "%.1f", pior))s em \(Int(Date().timeIntervalSince(ini)))s | paginas \(pg)")

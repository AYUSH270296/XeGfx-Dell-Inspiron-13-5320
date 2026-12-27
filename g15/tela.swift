// Escolhe o tamanho da tela interna pelo que e DESENHADO, com a taxa de agora. Os Ajustes so mostram um "1920 x 1080", e com
// xeintelfbhidpi=1 ele e o 4K reduzido: o 1080p normal (1 para 1 com o painel) fica sem opcao la. Sem sudo.
//   swiftc -O g15/tela.swift -o out/tela && out/tela [1080 | 1440 | 1800 | 4k]        (sem nada: diz como esta)
// TESTE=1: so vale enquanto o programa roda (3 s), depois volta.
// out/tela taxa 120 <arquivo>: o tamanho de agora nessa taxa, so enquanto o arquivo existir (no maximo 10 min); se o programa morrer, o macOS devolve.
import CoreGraphics
import Foundation
let d = CGMainDisplayID()
func txt(_ m: CGDisplayMode) -> String { "desenha em \(m.pixelWidth)x\(m.pixelHeight), aparece como \(m.width)x\(m.height), \(Int(m.refreshRate.rounded())) Hz" }
guard let c = CGDisplayCopyDisplayMode(d) else { print("sem tela"); exit(1) }
guard CommandLine.arguments.count > 1 else { print("agora: " + txt(c)); exit(0) }
func usa(_ m: CGDisplayMode, _ o: CGConfigureOption) -> CGError { var k: CGDisplayConfigRef?; CGBeginDisplayConfiguration(&k)
  let e = CGConfigureDisplayWithDisplayMode(k, d, m, nil); if e != .success { CGCancelDisplayConfiguration(k); return e }; return CGCompleteDisplayConfiguration(k, o) }
let todos = (CGDisplayCopyAllDisplayModes(d, [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary) as? [CGDisplayMode]) ?? []
if CommandLine.arguments[1] == "taxa" {
  guard CommandLine.arguments.count == 4, let hz = Double(CommandLine.arguments[2]), FileManager.default.fileExists(atPath: CommandLine.arguments[3]) else { print("use: taxa <Hz> <arquivo que existe>"); exit(1) }
  guard let m = todos.first(where: { $0.width == c.width && $0.height == c.height && $0.pixelWidth == c.pixelWidth && $0.refreshRate.rounded() == hz }) else { print("sem \(Int(hz)) Hz neste tamanho"); exit(1) }
  let e = usa(m, .forAppOnly); sleep(1); guard e == .success, let n = CGDisplayCopyDisplayMode(d), n.refreshRate.rounded() == hz else { print("nao trocou (erro \(e.rawValue))"); exit(1) }
  print("agora: " + txt(n)); fflush(stdout)
  let fim = Date().addingTimeInterval(600); while FileManager.default.fileExists(atPath: CommandLine.arguments[3]) && Date() < fim { usleep(200_000) }
  print("volta: erro \(usa(c, .forAppOnly).rawValue)"); exit(0)
}
let quer: [String: (Int, Int)] = ["1080": (1920, 1920), "1440": (1280, 2560), "1800": (1600, 3200), "4k": (1920, 3840)]
guard let q = quer[CommandLine.arguments[1].lowercased()] else { print("use 1080, 1440, 1800 ou 4k"); exit(1) }
guard let m = todos.first(where: { $0.width == q.0 && $0.pixelWidth == q.1 && $0.refreshRate.rounded() == c.refreshRate.rounded() }) else {
  print("esse tamanho nao existe neste boot" + (q.1 > q.0 ? " (precisa de xeintelfbhidpi=1)" : "")); exit(1) }
let teste = ProcessInfo.processInfo.environment["TESTE"] != nil
let e = usa(m, teste ? .forAppOnly : .permanently); sleep(1)
guard e == .success, let n = CGDisplayCopyDisplayMode(d), n.pixelWidth == q.1 else { print("nao trocou (erro \(e.rawValue))"); exit(1) }
print("agora: " + txt(n)); if teste { sleep(2); print("volta: erro \(usa(c, .forAppOnly).rawValue)") }

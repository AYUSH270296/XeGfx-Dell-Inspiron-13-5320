// fase-pausa <voltas> [anda=1.2] [para=1.8]: um quadrado anda por `anda` segundos (um passo por vblank do CADisplayLink) e para por `para` segundos.
// Imprime, em ns do relogio do log do WindowServer, o comeco e o fim de cada trecho andando e quantos passos deu. Usado por fase-pausa.sh.
import AppKit
import QuartzCore
setvbuf(stdout, nil, _IOLBF, 0)
let a = CommandLine.arguments, voltas = a.count > 1 ? Int(a[1])! : 5, anda = a.count > 2 ? Double(a[2])! : 1.2, para = a.count > 3 ? Double(a[3])! : 1.8
var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
func ns() -> UInt64 { mach_absolute_time() * UInt64(tb.numer) / UInt64(tb.denom) }
final class V: NSView {
    let q = CALayer(); var link: CADisplayLink?; var passos = 0, volta = 0, t0: UInt64 = 0
    override init(frame f: NSRect) { super.init(frame: f); wantsLayer = true; layer!.backgroundColor = NSColor.darkGray.cgColor
        q.frame = CGRect(x: 0, y: 120, width: 80, height: 80); q.backgroundColor = NSColor.orange.cgColor; layer!.addSublayer(q) }
    required init?(coder: NSCoder) { fatalError() }
    @objc func passo(_ l: CADisplayLink) { passos += 1; CATransaction.begin(); CATransaction.setDisableActions(true)
        q.position.x = 40 + CGFloat((passos * 4) % Int(bounds.width - 80)); CATransaction.commit() }
    func comeca() { guard volta < voltas else { NSApp.terminate(nil); return }
        volta += 1; passos = 0; t0 = ns(); link = displayLink(target: self, selector: #selector(passo(_:))); link!.add(to: .main, forMode: .common)
        DispatchQueue.main.asyncAfter(deadline: .now() + anda) { self.link!.invalidate(); print("anda \(self.t0) \(ns()) \(self.passos)")
            DispatchQueue.main.asyncAfter(deadline: .now() + para) { self.comeca() } } }
}
let app = NSApplication.shared; app.setActivationPolicy(.regular)
let w = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 700, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
w.title = "Teste da pausa: nao mexa no mouse"; let v = V(frame: w.contentView!.bounds); w.contentView = v; w.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
DispatchQueue.main.asyncAfter(deadline: .now() + para) { v.comeca() }
app.run()

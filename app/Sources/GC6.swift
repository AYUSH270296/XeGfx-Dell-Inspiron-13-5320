import Foundation
import IOKit

// MARK: GC6 of a laptop's NVIDIA GPU (boot argument nvrmgc6=1): what the driver says, what is missing, and the change in an EFI.
// No window here, so the tests can use it.

let gc6Var = "nvrm-gc6-starts"

/// What NVRM publishes on the GPU as NVRMGC6Status, only with nvrmgc6 in the boot arguments.
struct GC6Status: Equatable {
    var wanted = false, state = "", cut = "", cutWhy = "", cutNow = false, heldOff = false, why = ""
    var entries = 0, exits = 0, failures = 0, cuts = 0, cutBusy = 0, backMs = 0
    /// Whatever else the driver says, such as the power resource it found: only for the report.
    var more = ""
    init(_ d: [String: Any]) {
        func b(_ k: String) -> Bool { (d[k] as? NSNumber)?.boolValue ?? false }
        func n(_ k: String) -> Int { (d[k] as? NSNumber)?.intValue ?? 0 }
        func s(_ k: String) -> String { d[k] as? String ?? "" }
        wanted = b("Wanted"); state = s("State"); cut = s("Cut"); cutWhy = s("CutWhy"); cutNow = b("CutNow"); heldOff = b("HeldOff"); why = s("Why")
        entries = n("Entries"); exits = n("Exits"); failures = n("Failures"); cuts = n("Cuts"); cutBusy = n("CutBusy"); backMs = n("BackMs")
        let known: Set = ["Wanted", "State", "Cut", "CutWhy", "CutNow", "HeldOff", "Why", "Entries", "Exits", "Failures", "Cuts", "CutBusy", "BackMs"]
        more = d.keys.filter { !known.contains($0) }.sorted().map { "\($0) \(d[$0]!)" }.joined(separator: ", ") }
}
/// Named properties of the NVIDIA GPU, as they are in the registry: nothing here touches the device, which may be asleep.
func nvidiaProps(_ keys: [String]) -> [String: Any]? {
    var it: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPCIDevice"), &it) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(it) }
    while case let d = IOIteratorNext(it), d != 0 {
        defer { IOObjectRelease(d) }
        func p(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(d, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
        guard le(p("vendor-id")) == 0x10de, le(p("class-code")) >> 16 == 3 else { continue }
        return Dictionary(uniqueKeysWithValues: keys.compactMap { k in p(k).map { (k, $0) } }) }
    return nil
}
func readGC6() -> GC6Status? { (nvidiaProps(["NVRMGC6Status"])?["NVRMGC6Status"] as? [String: Any]).map { GC6Status($0) } }
/// The starts nobody confirmed yet, as the driver counts them. The confirming is done by g15/guarda.sh.
func gc6Starts() -> UInt8 { nvramByte(gc6Var) }
let gc6RetryScript = "/usr/sbin/nvram \(gc6Var)=%00 2>&1 && /usr/sbin/nvram -s 2>&1"
/// Another driver that already switches this GPU's power (NVRM then leaves it to that one).
func gc6Owner() -> String? {
    let e = IOServiceGetMatchingService(kIOMainPortDefault, ["IOPropertyMatch": ["NVRMGpuPowerProvider": true]] as CFDictionary); guard e != 0 else { return nil }
    defer { IOObjectRelease(e) }
    var n = [CChar](repeating: 0, count: 128); return IOObjectGetClass(e, &n) == KERN_SUCCESS ? String(cString: n) : "?"
}

// MARK: boot arguments

func gc6On(_ args: [String]) -> Bool { args.contains { $0.hasPrefix("nvrmgc6=") && $0 != "nvrmgc6=0" } }
private let rmPower = "DynamicPowerManagement"
/// Older ways of asking for the same, or for another power-off (nvrtd3). NVRM leaves nvrtd3 out when nvrmgc6 is there.
func gc6Old(_ args: [String]) -> [String] { args.filter { $0.hasPrefix("nvrmdynpm=") || $0.hasPrefix("nvrtd3=") && $0 != "nvrtd3=0" || $0.hasPrefix("nvregdwords=") && $0.contains(rmPower) } }
/// Without them. What else nvregdwords says stays.
func gc6Clean(_ args: [String]) -> [String] {
    let old = gc6Old(args)
    return args.compactMap { a in
        guard old.contains(a) else { return a }
        guard a.hasPrefix("nvregdwords=") else { return nil }
        let rest = a.dropFirst("nvregdwords=".count).split(separator: ";").filter { !$0.hasPrefix(rmPower) }
        return rest.isEmpty ? nil : "nvregdwords=" + rest.joined(separator: ";") } }

// MARK: what is missing, and the state in words

struct GC6Facts: Equatable { var status: GC6Status?, args: [String] = [], laptop = true, nvrm = true, guarded = true, starts: UInt8 = 0 }
/// In the order it is put right. `key`: only the change in the EFI is left.
enum GC6Need: Equatable { case noGPU, kexts, oldDriver, nvidiaOff, restart, key }
func gc6Needs(_ f: GC6Facts) -> [GC6Need] {
    guard f.laptop else { return [.noGPU] }
    var o: [GC6Need] = []
    if !f.nvrm { o.append(.kexts) }
    if !f.guarded { o.append(.oldDriver) }   // nobody would confirm a start, and the next one would come up without it
    if f.args.contains("-nvoff") { o.append(.nvidiaOff) }
    if !gc6On(f.args) { o.append(.key) } else if f.status == nil && o.isEmpty { o.append(.restart) }
    return o
}
/// In GC6, or lost in it, the NVIDIA driver keeps its last readings: they say nothing about now, so none is shown. nil: the readings are good.
func gc6Rest(_ flag: Bool?, _ state: String?) -> (asleep: Bool, note: Loc)? {
    if state == "lost" { return (false, Loc("Não voltou do GC6: reinicie o Mac.", "Did not come back from GC6: restart the Mac.")) }
    return flag == true || state == "gc6" ? (true, Loc("Dormindo.", "Asleep.")) : nil
}
/// After a removal: what the app cannot take out by itself.
func gc6Left(_ args: [String]) -> Loc { gc6On(args) ? Loc(" O nvrmgc6=1 continua na EFI: tire-o.", " nvrmgc6=1 is still in the EFI: take it out.") : Loc("") }
/// Turning it on makes sense only when what has to act on it is there.
func gc6CanTurnOn(_ n: [GC6Need]) -> Bool { !n.contains { [.noGPU, .kexts, .oldDriver].contains($0) } }

struct GC6Line: Equatable { var status: Status, title: Loc, detail: [Loc] = [], retry = false
    static func == (a: GC6Line, b: GC6Line) -> Bool { a.status == b.status && a.title.e == b.title.e && a.detail.map(\.e) == b.detail.map(\.e) && a.retry == b.retry } }
func gc6Line(_ f: GC6Facts) -> GC6Line {
    let on = gc6On(f.args)
    guard let s = f.status, s.wanted || s.heldOff || on else {
        return on ? GC6Line(status: .warning, title: Loc("GC6 pedido, mas o driver da NVIDIA não responde", "GC6 is asked for, but the NVIDIA driver does not answer"))
            : GC6Line(status: .info, title: Loc("GC6 desligado", "GC6 is off")) }
    if s.heldOff {
        return GC6Line(status: .warning, title: Loc("GC6 desligado pela proteção de partida", "GC6 is off, by the start guard"),
            detail: [f.starts == 0 ? Loc("A próxima partida tenta de novo.", "The next start tries it again.")
                : Loc("A última partida com ele acabou antes de ser confirmada: o Mac travou ou desligou de repente. Por isso esta veio sem ele.", "The last start with it ended before it was confirmed: the Mac hung or went off at once. So this one came up without it.")],
            retry: f.starts != 0) }
    var l: GC6Line
    switch s.state {
    case "gc6": l = GC6Line(status: .ok, title: s.cutNow ? Loc("NVIDIA desligada, em GC6", "NVIDIA GPU powered off, in GC6") : Loc("NVIDIA em GC6", "NVIDIA GPU in GC6"))
    case "active": l = GC6Line(status: .ok, title: Loc("GC6 ligado: a NVIDIA está acordada", "GC6 is on: the NVIDIA GPU is awake"))
    case "starting": l = GC6Line(status: .info, title: Loc("GC6 ligado: preparando", "GC6 is on: getting ready"))
    case "lost": l = GC6Line(status: .failure, title: Loc("A NVIDIA não voltou do GC6. Reinicie o Mac.", "The NVIDIA GPU did not come back from GC6. Restart the Mac."))
    default: l = GC6Line(status: .warning, title: Loc("GC6 pedido, mas não está em uso", "GC6 is asked for, but not in use")) }
    if s.state == "off" {}   // refused: only the reason matters
    else if ["no", "unavailable"].contains(s.cut) && s.state != "starting" { l.detail.append(noCutText(s.cutWhy)) }
    else if s.cut == "yes" && !s.cutWhy.isEmpty { l.detail.append(Loc("Último corte de energia não feito: \(s.cutWhy)", "Last power cut not done: \(s.cutWhy)")) }
    if s.entries + s.failures > 0 {
        l.detail.append(Loc("Entrou \(s.entries), voltou \(s.exits), falhou \(s.failures), com \(s.cuts) cortes.", "In \(s.entries), back \(s.exits), failed \(s.failures), with \(s.cuts) power cuts.")
            + (s.backMs > 0 ? Loc(" Última volta: \(s.backMs) ms.", " Last way back: \(s.backMs) ms.") : Loc(""))) }
    if s.cutBusy > 0 { l.detail.append(Loc("Corte adiado \(s.cutBusy) vezes: algo estava em uso.", "Power cut put off \(s.cutBusy) times: something was in use.")) }
    if !s.why.isEmpty && s.why != s.cutWhy { l.detail.append(Loc(s.why)) }
    if s.state != "lost" && f.starts != 0 { l.detail.append(Loc("Partida ainda não confirmada: falta a placa dormir e voltar uma vez. Se o Mac travar antes disso, a próxima vem sem o GC6.", "This start is not confirmed yet: the GPU has to sleep and come back once. If the Mac hangs before that, the next one comes up without GC6.")) }
    return l
}
func noCutText(_ why: String) -> Loc {
    Loc("Sem corte de energia: a placa dorme em GC6, ainda alimentada, e economiza menos.", "No power cut: the GPU sleeps in GC6, still powered, and saves less.") + (why.isEmpty ? Loc("") : Loc(" Motivo: \(why)", " Reason: \(why)")) }
/// For the report, always in English.
func gc6Report(_ f: GC6Facts, owner: String?) -> [String] {
    guard f.laptop || f.status != nil || gc6On(f.args) else { return [] }
    let l = gc6Line(f)
    var o = ["  [\(l.status.rawValue)] \(l.title.e)"] + l.detail.map { "  " + $0.e }
    if let s = f.status { o.append("  state \(s.state) | wanted \(s.wanted) | cut \(s.cut), now \(s.cutNow), \(s.cuts) done, \(s.cutBusy) put off | in \(s.entries) back \(s.exits) failed \(s.failures) | \(s.backMs) ms | held off \(s.heldOff)" + (s.more.isEmpty ? "" : " | " + s.more)) }
    o.append("  kext with GC6 \(f.nvrm) | start guard \(f.guarded) | \(gc6Var) \(f.starts)" + (gc6Old(f.args).isEmpty ? "" : " | older arguments: " + gc6Old(f.args).joined(separator: " ")) + (owner.map { " | power switched by \($0)" } ?? ""))
    return o
}
private func fileHas(_ path: String, _ s: String) -> Bool { (try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe))?.range(of: Data(s.utf8)) != nil }
func readGC6Facts() -> GC6Facts {
    GC6Facts(status: readGC6(), args: currentArgs(), laptop: nvidiaProps([]) != nil && !services("AppleSmartBattery").isEmpty,
             nvrm: fileHas("/Library/Extensions/NVRM.kext/Contents/MacOS/NVRM", "NVRMGC6Status"),
             guarded: fileHas(driverHome + "/guarda.sh", gc6Var) && FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/g15.xegfx.plist"), starts: gc6Starts()) }

// MARK: the change in an EFI: only the boot argument

struct GC6Plan: Equatable { var on: Bool, config: Data, changes: [Loc] = [], warnings: [Loc] = []
    static func == (a: GC6Plan, b: GC6Plan) -> Bool { a.on == b.on && a.config == b.config } }
/// On: nvrmgc6=1, without the older arguments for the same. Off: without nvrmgc6.
func gc6Plan(_ data: Data, on: Bool) throws -> GC6Plan {
    let (root, nvram, vars) = try openConfig(data), now = argList(vars)
    var log: [Loc] = [], warn: [Loc] = []
    putArgs(on ? gc6Clean(now.filter { !$0.hasPrefix("nvrmgc6=") || $0 == "nvrmgc6=1" } + (now.contains("nvrmgc6=1") ? [] : ["nvrmgc6=1"])) : now.filter { !$0.hasPrefix("nvrmgc6=") }, nvram, vars, &log)
    if on && now.contains("-nvoff") { warn.append(Loc("O driver da NVIDIA está desligado nesta EFI (-nvoff): sem ele não há GC6.", "The NVIDIA driver is off in this EFI (-nvoff): without it there is no GC6.")) }
    return GC6Plan(on: on, config: log.isEmpty ? data : try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0), changes: log, warnings: warn)
}

private struct GC6Record: Codable { var app = appVersion, date: String, written: String, original: String }
/// The change has a backup and a record of its own, apart from those of the test EFI, so that each can be undone alone.
extension EFIFolder {
    private var backup6: URL { oc.appendingPathComponent("config.before-nvidia-gc6.plist") }
    private var record6: URL { oc.appendingPathComponent("nvidia-gc6.json") }
    /// This EFI asks for GC6, whoever wrote that.
    var gc6: Bool { gc6On(bootArgs) }
    /// The config.plist of before, when nobody edited the file since.
    private func kept6(_ now: Data) -> Data? {
        guard let r = try? JSONDecoder().decode(GC6Record.self, from: Data(contentsOf: record6)), let old = try? Data(contentsOf: backup6), sha(now) == r.written, sha(old) == r.original else { return nil }
        return old }
    func planGC6(on: Bool) throws -> GC6Plan {
        let now = try Data(contentsOf: config); var p = try gc6Plan(now, on: on)
        // byte for byte as it was, older arguments included, unless GC6 was there before the app
        if !on, let old = kept6(now), case let was = argList(try openConfig(old).vars), !gc6On(was) {
            let left = argList(try openConfig(p.config).vars), back = was.filter { !left.contains($0) }
            if !back.isEmpty { p.changes.append(Loc("boot-args: repor ", "boot-args: put back ") + Loc(back.joined(separator: " "))) }
            p.config = old }
        return p }

    /// `expected`: the plan the person saw. If the EFI changed in between, nothing is written.
    func applyGC6(_ expected: GC6Plan) throws {
        let f = FileManager.default, now = try Data(contentsOf: config), p = try planGC6(on: expected.on), old = kept6(now)
        guard p == expected else { throw EFIError("A EFI mudou depois da prévia. Confira de novo.", "The EFI changed after the preview. Check it again.") }
        guard !p.changes.isEmpty else { return }
        let bad = EFIError("O que foi gravado não confere.", "What was written does not match."), before = [backup6, record6].map { ($0, try? Data(contentsOf: $0)) }
        func put(_ d: Data?, _ u: URL) throws {
            guard let d else { if f.fileExists(atPath: u.path) { try f.removeItem(at: u) }; return }
            try d.write(to: u); guard try Data(contentsOf: u) == d else { throw bad } }
        do {
            if old == nil { try put(now, backup6) }
            if p.on { try put(try JSONEncoder().encode(GC6Record(date: ISO8601DateFormatter().string(from: Date()), written: sha(p.config), original: sha(now))), record6) }
            try p.config.write(to: config, options: .atomic); guard try Data(contentsOf: config) == p.config else { throw bad }
            if !p.on { try put(nil, record6); if old != nil { try put(nil, backup6) } }   // edited since: the copy of just before stays
        } catch { try? now.write(to: config); before.forEach { try? put($1, $0) }; throw error }
        sync()
    }
    /// For the rescue stick: the EFI without what the app added, in whichever order it was added.
    func withoutOurs() throws {
        for _ in 0..<3 {   // the last of the three changes first, whole: then the one below it is the last
            if argsLast { try undoArgs() }
            if changed { try? undo() }
            if gc6, let now = try? Data(contentsOf: config), kept6(now) != nil { try applyGC6(try planGC6(on: false)) } }
        // edited since: only the arguments go
        if gc6 { try applyGC6(try planGC6(on: false)) }
        if argsChanged { try undoArgs() }
        if changed { try undo() } }
}

/// --gc6: the state on this Mac. --gc6 plan|on|off <folder>: the change in an EFI on a stick or in a folder.
func gc6Command(_ a: [String]) -> Int32 {
    guard a.count >= 2, ["plan", "on", "off"].contains(a[0]) else { gc6Report(readGC6Facts(), owner: gc6Owner()).forEach { print($0) }; return 0 }
    do {
        let f = try EFIFolder(URL(fileURLWithPath: a[1])), p = try f.planGC6(on: a[0] != "off")
        p.changes.forEach { print("-", $0.e) }; p.warnings.forEach { print("!", $0.e) }
        if a[0] != "plan" { try f.applyGC6(p); print("done") }
        return 0
    } catch { print("error:", (error as? EFIError)?.text.e ?? error.localizedDescription); return 1 }
}

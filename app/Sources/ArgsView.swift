import SwiftUI

/// The boot arguments by use, each with what it does. They are read from the EFI the person chose, or from this start while none is
/// chosen, and written only to a USB stick or a copy.
struct ArgsView: View {
    let machine: Machine
    @ObservedObject private var lang = BarPrefs.shared
    @State private var use = ArgUse.sleep
    @State private var folder: EFIFolder?
    @State private var base = currentArgs()      // what is there
    @State private var list = currentArgs()      // what the person wants
    @State private var typed: [String: String] = [:]
    @State private var plan: ArgsPlan?
    @State private var note = Loc("")
    @State private var failed = false
    @State private var ask = false
    @State private var askBack = false
    private let inUse = currentArgs()

    private func items(_ u: ArgUse) -> [ArgInfo] { u == .beta ? argInfos.filter(\.beta) : argInfos.filter { $0.use == u } }
    private func count(_ u: ArgUse) -> Int { items(u).filter { argShown($0, list, machine) != nil }.count }
    private var gone: [String] { base.filter { !list.contains($0) } }
    private var new: [String] { list.filter { !base.contains($0) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: folder == nil ? "desktopcomputer" : "externaldrive").foregroundStyle(.secondary)
                Text(folder.map { $0.oc.path } ?? L("Mostrando os desta partida. Para aplicar, escolha o pendrive ou uma cópia da EFI.", "Showing this start's. To apply, choose the USB stick or a copy of the EFI."))
                    .font(.callout).lineLimit(2).truncationMode(.middle).foregroundStyle(folder == nil ? .secondary : .primary)
                Spacer()
                Button(L("Escolher a EFI…", "Choose the EFI…"), action: choose)
            }.padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) { ForEach(ArgUse.allCases, id: \.self, content: tab); Spacer() }.padding(10).frame(width: 168)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(use.title.shown).font(.title3.bold())
                            grey(use.about.shown) }
                        ForEach(items(use)) { i in row(i) }
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                }.id(use)
            }
            Divider()
            footer.padding(.horizontal, 20).padding(.vertical, 12)
        }
        .confirmationDialog(L("Mudar os boot-args da EFI em \(folder?.oc.path ?? "")?", "Change the boot arguments of the EFI in \(folder?.oc.path ?? "")?"), isPresented: $ask) { Button(L("Aplicar", "Apply"), action: apply) } message: { Text(summary) }
        .confirmationDialog(L("Desfazer o que esta aba mudou na EFI?", "Undo what this tab changed in the EFI?"), isPresented: $askBack) { Button(L("Desfazer", "Undo"), action: undo) }
        .onAppear {
            let a = CommandLine.arguments
            if folder == nil, let i = a.firstIndex(of: "--efi-folder"), i + 1 < a.count { choose(URL(fileURLWithPath: a[i + 1])) } }
    }

    private func tab(_ u: ArgUse) -> some View {
        Button { use = u } label: {
            HStack { Text(u.title.shown); Spacer(); if count(u) > 0 { Text("\(count(u))").font(.caption.monospacedDigit()).foregroundStyle(u == use ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary)) } }
                .padding(.horizontal, 10).padding(.vertical, 6).contentShape(Rectangle())
                .foregroundStyle(u == use ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).background(u == use ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain).accessibilityAddTraits(u == use ? .isSelected : [])
    }

    private func row(_ i: ArgInfo) -> some View {
        let v = argShown(i, list, machine), no = argUnfit(i, machine)
        return GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Toggle(isOn: Binding(get: { v != nil }, set: { turn(i, $0) })) { Text(i.title.shown).bold() }.disabled(v == nil && (no != nil || !ready(i)))
                    if i.beta { Text("BETA").font(.caption2.bold()).padding(.horizontal, 5).padding(.vertical, 1).background(.orange.opacity(0.25), in: Capsule()) }
                    Spacer()
                    if argShown(i, inUse, machine) != nil { Text(L("em uso agora", "in use now")).font(.caption).foregroundStyle(.green) }
                }
                Group {
                    grey(i.what.shown)
                    if let no { Text(L("Não serve aqui: ", "Not for this Mac: ") + no.shown).font(.callout).foregroundStyle(.secondary).italic() }
                    else if let c = i.care { Label(c.shown, systemImage: Status.warning.icon).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                    if no == nil || v != nil { value(i, v) }
                    Text(argText(i, v)).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                }.padding(.leading, 20)
            }.padding(4).frame(maxWidth: .infinity, alignment: .leading)
        }.opacity(no != nil && v == nil ? 0.6 : 1)
    }
    private func argText(_ i: ArgInfo, _ v: String?) -> String { i.name.map { $0 + (v ?? i.picks.first?.value ?? "…") } ?? i.args.joined(separator: " ") }

    @ViewBuilder private func value(_ i: ArgInfo, _ v: String?) -> some View {
        if i.picks.count > 1 || v.map({ x in !i.picks.isEmpty && !i.picks.contains { $0.value == x } }) == true {
            Picker("", selection: Binding(get: { v ?? "" }, set: { set(i, $0) })) {
                if let v, !i.picks.contains(where: { $0.value == v }) { Text(L("Outro valor: ", "Another value: ") + v).tag(v) }
                ForEach(i.picks, id: \.value) { Text($0.text.shown).tag($0.value) }
            }.pickerStyle(.radioGroup).labelsHidden().disabled(v == nil)
        } else if let t = i.typed {
            HStack {
                TextField(t.hint.shown, text: Binding(get: { typed[i.id] ?? v ?? "" }, set: { typed[i.id] = $0; if v != nil && argTypedGood(i, $0) { set(i, $0) } })).frame(width: 190)
                if let x = typed[i.id], !x.isEmpty, !argTypedGood(i, x) { Text(L("Valor inválido.", "Not a valid value.")).font(.callout).foregroundStyle(.red) }
                else if v == nil && !ready(i) { grey(L("Digite o valor para poder ligar.", "Type the value to turn it on.")) }
            }
        }
    }
    private func ready(_ i: ArgInfo) -> Bool { i.typed == nil || argTypedGood(i, typed[i.id] ?? "") }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if gone.isEmpty && new.isEmpty { if note.shown.isEmpty { grey(L("Nada mudou.", "Nothing changed.")) } } else { Text(summary).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            ForEach(Array((plan?.warnings ?? argWarnings(list)).enumerated()), id: \.offset) { _, w in Label(w.shown, systemImage: Status.warning.icon).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            if !note.shown.isEmpty { Label(note.shown, systemImage: (failed ? Status.failure : .ok).icon).font(.callout).foregroundStyle((failed ? Status.failure : .ok).color).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button(L("Copiar a linha", "Copy the line")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(list.joined(separator: " "), forType: .string); note = Loc("Copiado: a linha boot-args inteira.", "Copied: the whole boot-args line."); failed = false }
                Button(L("Voltar às atuais", "Back to the present ones")) { list = base; typed = [:]; refresh() }.disabled(gone.isEmpty && new.isEmpty)
                Spacer()
                if folder?.argsChanged == true { Button(L("Desfazer na EFI…", "Undo in the EFI…")) { askBack = true } }
                Button(L("Aplicar nesta EFI…", "Apply to this EFI…")) { ask = true }.disabled(folder == nil || plan?.changes.isEmpty != false)
            }
        }
    }
    private var summary: String { [gone.isEmpty ? "" : L("Tirar: ", "Remove: ") + gone.joined(separator: " "), new.isEmpty ? "" : L("Pôr: ", "Add: ") + new.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: "\n") }
    private func grey(_ s: String) -> some View { Text(s).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }

    private func turn(_ i: ArgInfo, _ on: Bool) { if !on, i.typed != nil { typed[i.id] = argValue(i, list) }; set(i, on ? (i.typed != nil ? typed[i.id] ?? "" : i.picks.first?.value ?? "") : nil) }
    private func set(_ i: ArgInfo, _ v: String?) { list = argSet(i, v, list); note = Loc(""); refresh() }
    private func refresh() {
        guard let f = folder else { plan = nil; return }
        do { plan = try f.planArgs(list) } catch { plan = nil; fail(error) } }
    private func open(_ f: EFIFolder) { folder = f; base = f.bootArgs; list = base; typed = [:]; refresh() }
    private func choose() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.directoryURL = URL(fileURLWithPath: "/Volumes")
        p.message = L("Escolha o pendrive, ou a pasta EFI dele", "Choose the USB stick, or its EFI folder")
        guard p.runModal() == .OK, let u = p.url else { return }
        choose(u) }
    private func choose(_ u: URL) { note = Loc(""); do { open(try EFIFolder(u)) } catch { fail(error) } }
    private func apply() {
        guard let f = folder, let p = plan else { return }
        do { try f.applyArgs(p); open(f); failed = false
            note = Loc("Aplicado. Vale depois de reiniciar por esta EFI. O config.plist de antes ficou ao lado.", "Applied. It takes effect after a restart from this EFI. The earlier config.plist is beside it.") } catch { fail(error) } }
    private func undo() {
        guard let f = folder else { return }
        do { try f.undoArgs(); open(f); failed = false; note = Loc("Desfeito nesta EFI.", "Undone in this EFI.") } catch { fail(error) } }
    private func fail(_ e: Error) { note = (e as? EFIError)?.text ?? Loc(e.localizedDescription); failed = true }
}

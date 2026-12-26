import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum SettingsWindow {
    private static var window: NSWindow?
    private static let state = SettingsState()
    private static let closer = Closer()
    static var isOpen: Bool { window?.isVisible ?? false }

    private final class Closer: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) { VoiceTrainer.shared.stop(); BarModel.shared.returnIfPinned() }
    }

    static func show(addingCommand: Bool = false, tab: Int? = nil) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Lily"
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 720, height: 460)
            w.contentView = NSHostingView(rootView: SettingsView(state: state))
            w.center()
            w.delegate = closer
            window = w
        }
        state.load()
        restyle()
        if let tab { state.tab = tab }
        if addingCommand { state.add() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        BarModel.shared.hide()
    }

    static func restyle() {
        guard let window else { return }
        let look = Look(BarModel.shared.settings), k = max(look.scale, 1)
        look.dress(window)
        let least = NSSize(width: 740 * k, height: 460 * k), now = window.contentLayoutRect.size
        window.contentMinSize = least
        if now.width < least.width || now.height < least.height { window.setContentSize(NSSize(width: max(now.width, least.width), height: max(now.height, least.height))) }
    }

    /// Steps aside while clicks are being chosen on the screen, then returns with the draft unchanged.
    static func stepAside() { window?.orderOut(nil) }
    static func bringBack() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct Pair: Identifiable, Equatable {
    let id = UUID()
    var key: String
    var value: String
    /// What it is saved under, or nothing while it is new.
    var saved: String?
}

struct DraftStep: Identifiable, Equatable {
    let id = UUID()
    var kind: StepKind
    var value: String
    var clicks: ClickPlan? = nil
}

@MainActor
final class SettingsState: ObservableObject {
    @Published var tab = 0
    @Published var commands: [StoredCommand] = []
    @Published var file: String?
    @Published var editing = false
    @Published var name = ""
    @Published var phrases = ""
    @Published var app = ""
    @Published var steps: [DraftStep] = []
    @Published var note = ""

    @Published var nicknames: [Pair] = []
    @Published var websites: [Pair] = []
    @Published var searches: [Pair] = []
    @Published var words: [Pair] = []
    @Published var defaultSearch = "google"
    @Published var hotkey = ""
    @Published var opensAtLogin = false
    @Published var assistantName = "Lily"
    @Published var otherNames = ""
    @Published var listensForName = true
    @Published var look = Settings.standard
    @Published var widgets: [WidgetItem] = []
    @Published var snippets: [Pair] = []
    @Published var focusApps = ""
    @Published var protectedApps = ""
    @Published var blanks = ""
    @Published var shortcuts: [KeyBind] = []
    @Published var warnings: [String: String] = [:]
    @Published var routines: [Routine] = []
    @Published var startupCommand = ""
    @Published var startupUnattended = false
    /// The commands ticked for a pack, while one is being made.
    @Published var packing: Set<String>?
    @Published var problems: [String] = []
    @Published var appNames: [String] = []

    private var store: Store { BarModel.shared.store }

    func load() {
        BarModel.shared.refresh()
        let s = store.settings
        commands = store.commands.sorted { $0.command.name.lowercased() < $1.command.name.lowercased() }
        problems = store.problems
        appNames = BarModel.shared.interpreter.apps.map(\.name).sorted { $0.lowercased() < $1.lowercased() }
        func pairs(_ d: [String: String]) -> [Pair] { d.sorted { $0.key < $1.key }.map { Pair(key: $0.key, value: $0.value, saved: $0.key) } }
        nicknames = pairs(s.nicknames); websites = pairs(s.websites); searches = pairs(s.searches); words = pairs(s.words)
        defaultSearch = s.defaultSearch
        hotkey = s.hotkey
        assistantName = s.assistantName
        otherNames = s.otherNames
        listensForName = s.listensForName
        look = s
        widgets = s.widgets
        snippets = s.snippets.map { Pair(key: $0.keyword, value: $0.text, saved: $0.keyword) }
        focusApps = s.focusApps.joined(separator: ", ")
        protectedApps = s.protectedApps.joined(separator: ", ")
        shortcuts = s.shortcuts; warnings = [:]; routines = s.routines
        startupCommand = s.startupCommand; startupUnattended = s.startupUnattended
        packing = nil
        opensAtLogin = LoginItem.isOn
        note = ""
        // Its file may have been deleted somewhere else, in Finder or by a spoken command.
        if let file, !commands.contains(where: { $0.file == file }) { editing = false; self.file = nil }
        if !editing, let first = commands.first { select(first) }
    }

    func select(_ c: StoredCommand) {
        file = c.file
        editing = true
        name = c.command.name
        phrases = c.command.phrases.joined(separator: "\n")
        blanks = (c.command.blanks ?? []).joined(separator: ", ")
        app = c.command.app ?? ""
        steps = c.command.steps.map { DraftStep(kind: $0.kind, value: $0.value, clicks: $0.clicks) }
        note = ""
    }

    func add() {
        tab = 0
        file = nil
        editing = true
        name = ""
        phrases = ""
        app = ""
        steps = [DraftStep(kind: .openApp, value: "")]
        blanks = ""
        note = ""
    }

    func save() {
        let title = name.trimmingCharacters(in: .whitespaces)
        let list = phrases.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let kept = steps.filter { $0.kind == .click ? $0.clicks != nil : !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !title.isEmpty else { note = "Give the command a name first."; return }
        guard !kept.isEmpty else { note = "Add at least one step and fill it in."; return }
        let names = blanks.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let command = Command(name: title, phrases: list.isEmpty ? [title.lowercased()] : list,
                              steps: kept.map { Step(kind: $0.kind, value: $0.kind == .click ? "" : $0.value, clicks: $0.kind == .click ? $0.clicks : nil) }, blanks: names.isEmpty ? nil : names, app: app.trimmingCharacters(in: .whitespaces).isEmpty ? nil : app.trimmingCharacters(in: .whitespaces))
        do {
            let saved = try store.save(command, file: file)
            ScriptApproval.mark(saved, imported: false)
            for s in kept where s.kind == .shell { ScriptApproval.approveOwn(s.value) }
            for s in kept where s.kind == .click { if let c = s.clicks { ScriptApproval.approve(c) } }
            load()
            if let c = commands.first(where: { $0.file == saved }) { select(c) }
            note = "Saved. Try \u{201C}\(command.phrases[0])\u{201D}."
        } catch { note = "Couldn't save: \(error.localizedDescription)" }
    }

    func delete() {
        guard let file else { editing = false; load(); return }
        BarModel.shared.refresh()
        guard let c = store.commands.first(where: { $0.file == file }) else { load(); note = "It was already gone."; return }
        let before = store.settings
        switch BarModel.shared.delete(c) {
        case nil: break
        case .failed(let why)?: note = why
        default:
            // Only what the deletion touched is read again, so unsaved work in the other tabs stays.
            let s = store.settings
            editing = false
            self.file = nil
            commands.removeAll { $0.file == file }
            let gone = Set(before.shortcuts.map(\.id) + before.routines.map(\.id)).subtracting(s.shortcuts.map(\.id) + s.routines.map(\.id))
            shortcuts.removeAll { gone.contains($0.id) }
            routines.removeAll { gone.contains($0.id) }
            startupCommand = s.startupCommand
            look = s
            if let first = commands.first { select(first) }
            note = "Deleted \u{201C}\(c.command.name)\u{201D}. Its file is in the Trash."
        }
    }

    // Taking something out counts at once, as it does for widgets. Before, it came back unless Save was pressed as well.

    func removePair(_ list: ReferenceWritableKeyPath<SettingsState, [Pair]>, _ key: WritableKeyPath<Settings, [String: String]>, _ id: UUID) {
        guard let i = self[keyPath: list].firstIndex(where: { $0.id == id }) else { return }
        let gone = self[keyPath: list].remove(at: i)
        guard let saved = gone.saved else { return }
        changeLook { s in
            s[keyPath: key][saved] = nil
            // "Search" still needs somewhere to go.
            if key == \.searches, s.defaultSearch == saved { s.defaultSearch = s.searches["google"] != nil ? "google" : s.searches.keys.sorted().first ?? "google" }
        }
        defaultSearch = store.settings.defaultSearch
        if note.isEmpty { note = "Removed \u{201C}\(saved)\u{201D}." }
    }

    func removeSnippet(_ id: UUID) {
        guard let i = snippets.firstIndex(where: { $0.id == id }) else { return }
        let gone = snippets.remove(at: i)
        guard let saved = gone.saved else { return }
        changeLook { s in if let n = s.snippets.firstIndex(where: { $0.keyword == saved }) { s.snippets.remove(at: n) } }
        if note.isEmpty { note = "Removed \u{201C}\(saved)\u{201D}." }
    }

    func removeShortcut(_ id: String) {
        shortcuts.removeAll { $0.id == id }
        guard store.settings.shortcuts.contains(where: { $0.id == id }) else { return }
        changeLook { $0.shortcuts.removeAll { $0.id == id } }
        if note.isEmpty { note = "Shortcut removed." }
    }

    func removeRoutine(_ id: String) {
        routines.removeAll { $0.id == id }
        guard store.settings.routines.contains(where: { $0.id == id }) else { return }
        changeLook { $0.routines.removeAll { $0.id == id } }
        if note.isEmpty { note = "Routine removed." }
    }

    func importFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var found: [Command] = [], times: [Routine] = [], bad: [String] = []
        for url in panel.urls {
            do {
                let data = try Data(contentsOf: url)
                if let pack = try? JSONDecoder().decode(Pack.self, from: data) { found += pack.commands; times += pack.routines ?? [] }
                else { found.append(try JSONDecoder().decode(Command.self, from: data)) }
            } catch { bad.append("\(url.lastPathComponent): \(Store.explain(error))") }
        }
        guard found.isEmpty || add(found, times) else { return }
        let added = found.count
        note = "Added \(added)." + (bad.isEmpty ? "" : " Skipped " + bad.joined(separator: "; "))
    }

    /// Shows what everything does and adds it. Nothing in it runs, and its schedules are off.
    private func add(_ found: [Command], _ times: [Routine]) -> Bool {
        let list = found.map { "\u{2022} " + Pack.summary($0) } + times.map { "\u{2022} Schedule, switched off: \($0.command) at \($0.time)" }
        guard ThemedQuestion.ask("Add \(found.count == 1 ? "this command" : "these \(found.count) commands")?", "Scripts and clicks in them still ask before their first run.\n\n" + list.joined(separator: "\n\n"), button: "Add") else { return false }
        do {
            for c in found { ScriptApproval.mark(try store.save(c, file: nil), imported: true) }
            if !times.isEmpty {
                var s = store.settings
                s.routines += times.map { var r = $0; r.id = UUID().uuidString; r.on = false; r.unattended = false; return r }
                if let problem = BarModel.shared.apply(s) { note = problem }
            }
        } catch { load(); note = "Couldn't save: \(error.localizedDescription)"; return false }
        load()
        return true
    }

    func savePack() {
        let chosen = commands.filter { packing?.contains($0.file) ?? false }
        guard !chosen.isEmpty else { note = "Tick the commands to share first."; return }
        let i = BarModel.shared.interpreter, files = Set(chosen.map(\.file))
        let times = store.settings.routines.filter { r in i.customMatch(i.prepare(r.command)).map { files.contains($0.0.file) } ?? false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Lily commands.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Store.encode(Pack(commands: chosen.map(\.command), routines: times.isEmpty ? nil : times)).write(to: url, options: .atomic)
            packing = nil
            note = "Saved \(chosen.count) in \(url.lastPathComponent)."
        } catch { note = "Couldn't save: \(error.localizedDescription)" }
    }

    func isPowerful(_ words: String) -> Bool { !words.isEmpty && (BarModel.shared.interpreter.parse(words) ?? []).contains(where: \.isPowerful) }

    func saveAutomation() {
        let keys = shortcuts.filter { !$0.label.isEmpty && !($0.app ?? $0.command ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        let times = routines.filter { !$0.command.trimmingCharacters(in: .whitespaces).isEmpty }
        let left = shortcuts.count - keys.count + routines.count - times.count, all = (shortcuts, routines)
        changeLook { s in
            s.shortcuts = keys; s.routines = times
            s.startupCommand = startupCommand.trimmingCharacters(in: .whitespaces); s.startupUnattended = startupUnattended
        }
        (shortcuts, routines) = all
        guard note.isEmpty else { return }
        let i = BarModel.shared.interpreter
        let odd = (times.map(\.command) + keys.compactMap(\.command) + [store.settings.startupCommand]).filter { !$0.isEmpty && i.parse($0) == nil }
        let taken = BarModel.shared.registerShortcuts()
        note = (["Saved."] + (left > 0 ? ["Unfinished ones were left out."] : []) + (odd.isEmpty ? [] : ["I don't know the command \u{201C}\(odd[0])\u{201D}."]) + (taken.isEmpty ? [] : [taken + "."])).joined(separator: " ")
    }

    func showFolder() { NSWorkspace.shared.open(store.commandsFolder) }

    func saveSettings() {
        func dict(_ p: [Pair]) -> [String: String] {
            Dictionary(p.map { ($0.key.trimmingCharacters(in: .whitespaces).lowercased(), $0.value.trimmingCharacters(in: .whitespaces)) }
                .filter { !$0.0.isEmpty && !$0.1.isEmpty }, uniquingKeysWith: { $1 })
        }
        let found = dict(searches)
        var s = store.settings
        s.nicknames = dict(nicknames)
        s.websites = dict(websites)
        s.searches = found
        s.words = dict(words)
        s.defaultSearch = found[defaultSearch] == nil ? (found.keys.sorted().first ?? "google") : defaultSearch
        s.hotkey = hotkey
        s.focusApps = focusApps.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        s.protectedApps = protectedApps.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        s.assistantName = assistantName.trimmingCharacters(in: .whitespaces)
        s.otherNames = otherNames.trimmingCharacters(in: .whitespaces)
        s.listensForName = listensForName
        if let problem = BarModel.shared.apply(s) { note = problem; return }
        defaultSearch = s.defaultSearch
        func kept(_ p: inout [Pair]) { for i in p.indices { let k = p[i].key.trimmingCharacters(in: .whitespaces).lowercased(); p[i].saved = k.isEmpty || p[i].value.trimmingCharacters(in: .whitespaces).isEmpty ? nil : k } }
        kept(&nicknames); kept(&websites); kept(&searches); kept(&words)
        look = s
        BarModel.shared.registerShortcuts()
        note = Hotkey.shared.register(hotkey, f4: s.opensWithF4, talk: s.talkShortcut) ? "Saved." : "Saved, but another app already uses \(Hotkey.label(hotkey)). Pick a different one."
    }

    /// Looks are applied as you choose them.
    func changeLook(_ change: (inout Settings) -> Void) {
        var s = store.settings
        change(&s)
        note = BarModel.shared.apply(s) ?? ""
        look = store.settings
    }

    // Adding, moving and removing widgets counts at once. Text waits for Save, so half a script never runs.

    func add(_ kind: WidgetKind) {
        widgets.append(WidgetItem(kind, id: UUID().uuidString))
        changeLook { $0.widgets.append(widgets[widgets.count - 1]) }
    }

    func remove(_ w: WidgetItem) {
        // What was written in a note may have changed since this window opened, and is gone for good.
        let text = (store.settings.widgets.first { $0.id == w.id } ?? w).value.trimmingCharacters(in: .whitespacesAndNewlines)
        if w.kind == .notes, !text.isEmpty { guard ThemedQuestion.ask("Remove this note?", "Its text can't be brought back:\n\n\(text.prefix(300))", button: "Remove") else { return } }
        if w.kind == .custom, !text.isEmpty { guard ThemedQuestion.ask("Remove your own widget?", "Its script can't be brought back:\n\n\(text.prefix(300))", button: "Remove") else { return } }
        widgets.removeAll { $0.id == w.id }
        changeLook { $0.widgets.removeAll { $0.id == w.id } }
    }

    func setSide(_ w: WidgetItem, right: Bool) {
        func set(_ list: inout [WidgetItem]) { if let i = list.firstIndex(where: { $0.id == w.id }) { list[i].right = right } }
        set(&widgets)
        changeLook { set(&$0.widgets) }
    }

    /// Swaps a widget with the one above it in the same column.
    func moveUp(_ w: WidgetItem) {
        func up(_ list: inout [WidgetItem]) {
            guard let i = list.firstIndex(where: { $0.id == w.id }), let j = list[..<i].lastIndex(where: { $0.right == list[i].right }) else { return }
            list.swapAt(i, j)
        }
        up(&widgets)
        changeLook { up(&$0.widgets) }
    }

    func saveSnippets() {
        let kept = snippets.map { Snippet(keyword: $0.key.trimmingCharacters(in: .whitespaces), text: $0.value) }.filter { !$0.keyword.isEmpty && !$0.text.isEmpty }
        changeLook { $0.snippets = kept }
        for i in snippets.indices { let k = snippets[i].key.trimmingCharacters(in: .whitespaces); snippets[i].saved = k.isEmpty || snippets[i].value.isEmpty ? nil : k }
        if note.isEmpty { note = kept.count == snippets.count ? "Saved." : "Saved. Ones without a keyword or text were left out." }
    }

    func saveWidgets() {
        for w in widgets where w.kind == .custom && !w.value.isEmpty { ScriptApproval.approveOwn(w.value) }
        // Ones added or removed in the interface meanwhile stay added or removed.
        let now = store.settings.widgets
        let edited = widgets.filter { w in now.contains { $0.id == w.id } } + now.filter { n in !widgets.contains { $0.id == n.id } }
        widgets = edited
        // Notes may have been written in the interface meanwhile, and aren't edited here.
        changeLook { s in
            s.widgets = edited.map { w in w.kind == .notes ? s.widgets.first { $0.id == w.id } ?? w : w }
        }
        if note.isEmpty { note = "Saved." }
    }

    func setLogin(_ on: Bool) {
        note = LoginItem.set(on) ?? ""
        opensAtLogin = LoginItem.isOn
    }
}

struct SettingsView: View {
    @ObservedObject var state: SettingsState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var look: Look { Look(state.look) }
    private var theme: Theme { look.theme }
    private var k: Double { look.scale }

    private func heading(_ t: String) -> some View { Text(t).font(look.font(14, .semibold)).foregroundStyle(theme.accentTextColor) }
    private func hint(_ t: String) -> some View { Text(t).font(look.font(11)).foregroundStyle(theme.quietColor).fixedSize(horizontal: false, vertical: true) }
    private var note: some View { Text(state.note).foregroundStyle(theme.quietColor).lineLimit(3) }
    private var line: some View { Rectangle().fill(theme.accentColor.opacity(0.35)) }

    var body: some View {
        VStack(spacing: 8) {
            ThemedTabs(title: "Section", options: [(0, "Commands"), (1, "Names"), (5, "Snippets"), (2, "Look"), (4, "Widgets"), (6, "Automatic"), (7, "Voice"), (3, "General")], selection: $state.tab)
            Group {
                switch state.tab {
                case 1: wordsTab
                case 2: looksTab
                case 3: generalTab
                case 4: widgetsTab
                case 5: snippetsTab
                case 7: VoiceTab(model: .shared, trainer: .shared)
                case 6: AutomateTab(state: state, recorder: .shared, scheduler: .shared)
                default: commandsTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(16).flowerBehind(look).themed(look)
    }

    // MARK: Commands

    private var commandsTab: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(state.commands) { c in
                            let ticked = state.packing?.contains(c.file), on = ticked == nil && c.file == state.file
                            Button {
                                if ticked == nil { state.select(c) } else if ticked == true { state.packing?.remove(c.file) } else { state.packing?.insert(c.file) }
                            } label: {
                                HStack(spacing: 8) {
                                    if let ticked { Image(systemName: ticked ? "checkmark.square.fill" : "square").foregroundStyle(theme.accentTextColor) }
                                    Text(c.command.name).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(on ? theme.onAccentColor : theme.textColor)
                                    .padding(.horizontal, 10).padding(.vertical, 6).background(look.shape.fill(on ? theme.accentColor : .clear)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(4)
                }
                .background(look.shape.fill(theme.fieldColor.opacity(0.6))).overlay(look.shape.strokeBorder(theme.accentColor.opacity(0.25)))
                if state.packing != nil {
                    hint("Tick the commands to put in one file. Their routines go along.")
                    HStack {
                        Button("Save pack\u{2026}") { state.savePack() }.buttonStyle(ThemedButton(main: true))
                        Button("Cancel") { state.packing = nil }
                    }
                } else {
                    HStack {
                        Button("New") { state.add() }
                        Button("Import\u{2026}") { state.importFiles() }
                        Button("Export\u{2026}") { state.packing = [] }
                    }
                    Button("Show files") { state.showFolder() }.help("Each command is a file here.")
                }
            }
            .frame(width: 230 * k).padding(.trailing, 14)
            line.frame(width: 1)
            editor.padding(.leading, 14)
        }
        .padding(12)
    }

    @ViewBuilder private var editor: some View {
        if state.editing {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        heading("Name")
                        TextField("Morning setup", text: $state.name)
                        heading("Keywords: what you type or say, one per line")
                        TextEditor(text: $state.phrases).font(look.font(13)).scrollContentBackground(.hidden).padding(4).frame(height: 70 * k).fieldBox()
                        hint("Write {query} where extra words go, for example \u{201C}wiki {query}\u{201D}, then use {query} in a step. Write a name such as {person} in a step to be asked for it first.")
                        heading("Only in this app (leave empty for every app)")
                        TextField("Safari", text: $state.app)
                        heading("What happens, in order")
                        ForEach($state.steps) { $step in stepRow($step) }
                        if state.steps.contains(where: { $0.kind == .shell }) {
                            heading("What to ask for before a script")
                            TextField("person, subject", text: $state.blanks)
                            hint("Scripts never get your words in their text. They read {query} as \"$QUERY\" and a blank called person as \"$FILL_PERSON\".")
                        }
                        Button("Add step") { state.steps.append(DraftStep(kind: .openApp, value: "")) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
                }
                HStack {
                    Button("Save") { state.save() }.buttonStyle(ThemedButton(main: true)).keyboardShortcut("s")
                    Button("Delete") { state.delete() }
                    note
                }
            }
        } else {
            Text("Press New to add your first command.").foregroundStyle(theme.quietColor).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func stepRow(_ step: Binding<DraftStep>) -> some View {
        let id = step.wrappedValue.id, kind = step.wrappedValue.kind
        return HStack(alignment: .firstTextBaseline) {
            ThemedPicker(title: "Step", options: StepKind.allCases.map { ($0, $0.label) }, selection: step.kind, width: 160)
            if kind == .click {
                Text(step.wrappedValue.clicks?.summary ?? "No places chosen yet").foregroundStyle(theme.quietColor)
                Spacer()
                Button("Choose on screen\u{2026}") {
                    SettingsWindow.stepAside()
                    ClickPicker.show(step.wrappedValue.clicks) { plan in
                        if let i = state.steps.firstIndex(where: { $0.id == id }) { state.steps[i].clicks = plan }
                    }
                }
            } else {
                TextField(placeholder(kind), text: step.value, axis: .vertical).lineLimit(1...8)
                    .font(kind == .shell ? look.font(13, .regular, .monospaced) : look.font(13))
            }
            if kind == .openApp || kind == .closeApp {
                Menu { ForEach(state.appNames, id: \.self) { n in Button(n) { step.wrappedValue.value = n } } } label: { MenuFace(text: "Choose") }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
            Button { move(id, -1) } label: { Image(systemName: "arrow.up") }.help("Move up")
            Button { state.steps.removeAll { $0.id == id } } label: { Image(systemName: "minus") }.help("Remove step")
        }
    }

    private func move(_ id: UUID, _ by: Int) {
        guard let i = state.steps.firstIndex(where: { $0.id == id }), state.steps.indices.contains(i + by) else { return }
        state.steps.swapAt(i, i + by)
    }

    private func placeholder(_ kind: StepKind) -> String {
        switch kind {
        case .openApp, .closeApp: return "Notes"
        case .openURL: return "https://example.com/search?q={query}"
        case .openPath: return "~/Documents/notes.txt"
        case .webSearch, .showVideos: return "{query}"
        case .shortcut: return "Name of the Shortcut"
        case .shell: return "echo \"Hello $QUERY\""
        case .say: return "All set"
        case .copy: return "Text to copy"
        case .wait: return "2"
        case .lily: return "volume 30 and left half"
        case .click: return ""
        case .clickText: return "Save"
        }
    }

    // MARK: Names and searches

    private var wordsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    pairs("Words heard wrong", "What I hear, and what you mean by it. The same word twice only makes me listen for it", $state.words, (\.words, \.words), "motion", "Notion")
                    pairs("App nicknames", "\u{201C}open chrome\u{201D} opens Google Chrome", $state.nicknames, (\.nicknames, \.nicknames), "chrome", "Google Chrome")
                    pairs("Websites", "\u{201C}open youtube\u{201D} opens the site", $state.websites, (\.websites, \.websites), "youtube", "https://www.youtube.com")
                    pairs("Places to search", "\u{201C}youtube lofi\u{201D} or \u{201C}search youtube for lofi\u{201D}", $state.searches, (\.searches, \.searches),
                          "youtube", "https://www.youtube.com/results?search_query={query}")
                }
                .padding(.trailing, 8)
            }
            HStack {
                Button("Save") { state.saveSettings() }.buttonStyle(ThemedButton(main: true)).keyboardShortcut("s")
                note
            }
        }
        .padding(12)
    }

    private func pairs(_ title: String, _ hint: String, _ list: Binding<[Pair]>, _ paths: (ReferenceWritableKeyPath<SettingsState, [Pair]>, WritableKeyPath<Settings, [String: String]>), _ key: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            heading(title)
            self.hint(hint)
            ForEach(list) { $p in
                let id = p.id
                HStack {
                    TextField(key, text: $p.key).frame(width: 150)
                    TextField(value, text: $p.value)
                    Button { state.removePair(paths.0, paths.1, id) } label: { Image(systemName: "minus") }.help("Remove")
                }
            }
            Button("Add") { list.wrappedValue.append(Pair(key: "", value: "")) }
        }
    }

    // MARK: Look

    private func set<T>(_ key: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { state.look[keyPath: key] }, set: { v in state.changeLook { $0[keyPath: key] = v } })
    }

    private var looksTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                preview
                heading("Seasons")
                themes(Theme.seasons)
                Toggle("Change with the seasons", isOn: set(\.followsSeasons))
                if state.look.followsSeasons {
                    hint("It is \(theme.season?.rawValue ?? "") now. Light themes stay light and dark ones stay dark. Picking a theme turns this off.")
                    Toggle("I live in the southern hemisphere", isOn: set(\.southern))
                }
                heading("Colors")
                themes(Theme.plain + [Theme.named("custom", custom: state.look.customColor)])
                ColorPicker("Your own color", selection: Binding(get: { Color(hex: state.look.customColor) }, set: { picked in
                    guard let c = NSColor(picked).usingColorSpace(.sRGB) else { return }
                    let hex = Theme.hex(c.redComponent, c.greenComponent, c.blueComponent)
                    if hex != state.look.customColor { state.changeLook { $0.customColor = hex; $0.theme = "custom"; $0.followsSeasons = false } }
                }), supportsOpacity: false)
                heading("Flower")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104 * k), spacing: 8)], spacing: 8) {
                    ForEach(["match"] + Flower.allCases.map(\.rawValue), id: \.self) { id in
                        let on = state.look.flower == id
                        Button { state.changeLook { $0.flower = id } } label: {
                            VStack(spacing: 6) {
                                FlowerPicture(flower: Flower(rawValue: id) ?? theme.flower, theme: theme).frame(width: 46, height: 46)
                                Text(Flower(rawValue: id)?.label ?? "Match theme").font(look.font(11, on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity).padding(8).background(look.shape.fill(theme.buttonColor))
                            .overlay(look.shape.strokeBorder(theme.accentColor.opacity(on ? 1 : 0.2), lineWidth: on ? 2 : 1)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                heading("Drifting down the screen")
                ThemedTabs(title: "What drifts", options: [("match", "Match theme")] + Drift.allCases.map { ($0.rawValue, $0.label) }, selection: set(\.drift))
                if state.look.drift() != .none { ThemedSlider(title: "How much drifts", low: "A little", high: "A lot", range: 0.25...2, step: 0.25, value: set(\.driftAmount)) }
                heading("Lily's windows")
                ThemedSlider(title: "How solid windows are", low: "See-through", high: "Solid", range: Theme.clearest...1, step: 0.02, value: set(\.windowOpacity))
                row("Text size") { ThemedTabs(title: "Text size", options: TextSize.allCases.map { ($0, $0.rawValue.capitalized) }, selection: set(\.textSize)) }
                row("Corners") { ThemedTabs(title: "Corners", options: [(false, "Sharp"), (true, "Rounded")], selection: set(\.roundedCorners)) }
                Toggle("Show a faint flower in the background", isOn: set(\.backgroundFlower))
                heading("The interface")
                row("Panels") { ThemedSlider(title: "Panels", low: "See-through", high: "Solid", range: 0.15...0.95, step: 0.05, value: set(\.panelOpacity)) }
                row("Behind it") { ThemedSlider(title: "Screen behind", low: "See-through", high: "Tinted", range: 0...0.6, step: 0.05, value: set(\.backdrop)) }
                Toggle("Keep moving when I'm using other apps", isOn: set(\.movesWhilePinned))
                Toggle("While pinned, keep clicks on empty space from reaching other apps", isOn: set(\.pinnedBlocksClicks))
                Toggle("Keep the bar on my desktop when I'm not using it", isOn: set(\.staysOnDesktop))
                HStack {
                    Button("Reset look") { state.changeLook { $0.resetLook() } }.help("Puts colors, flowers and windows back. Everything else stays.")
                    note
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }
    }

    private func row(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 10) { Text(title).frame(width: 80 * k, alignment: .leading); content() }
    }

    private func themes(_ list: [Theme]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150 * k), spacing: 10)], spacing: 10) {
            ForEach(list) { t in
                let on = theme.id == t.id
                Button { state.changeLook { $0.theme = t.id; $0.followsSeasons = false } } label: {
                    HStack {
                        if t.season == nil { Circle().fill(t.accentColor).frame(width: 18, height: 18) }
                        else { FlowerPicture(flower: t.flower, theme: t).frame(width: 24, height: 24) }
                        Text(t.name).foregroundStyle(t.textColor).lineLimit(1)
                        Spacer(minLength: 0)
                        if on { Image(systemName: "checkmark").foregroundStyle(t.accentTextColor) }
                    }
                    .padding(.horizontal, 12).frame(height: 42).background(look.shape.fill(t.surfaceColor))
                    .overlay(look.shape.strokeBorder(on ? theme.accentColor : t.accentColor.opacity(0.35), lineWidth: on ? 2 : 1)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    /// The chosen look at a small size, moving as it will on the screen.
    private var preview: some View {
        let s = state.look
        return ZStack {
            LinearGradient(colors: [Color(white: 0.62), Color(white: 0.36)], startPoint: .topLeading, endPoint: .bottomTrailing)
            theme.surfaceColor.opacity(s.backdrop)
            if s.drift() != .none { PetalView(drift: s.drift(), flower: s.flower(), theme: theme, amount: s.driftAmount * 0.7, lively: false, paused: false, still: reduceMotion).allowsHitTesting(false) }
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    heading(theme.name)
                    Text("Text looks like this")
                    Text("Quieter text like this").font(look.font(11)).foregroundStyle(theme.quietColor)
                    HStack {
                        Text("Button").padding(.horizontal, 12).padding(.vertical, 5).foregroundStyle(theme.onAccentColor).background(look.shape.fill(theme.accentColor))
                        Text("Button").padding(.horizontal, 12).padding(.vertical, 5).background(look.shape.fill(theme.buttonColor)).overlay(look.shape.strokeBorder(theme.accentColor.opacity(0.35)))
                    }
                }
                .padding(16).background(look.shape.fill(theme.surfaceColor.opacity(s.windowOpacity)))
                .overlay { if s.roundedCorners { look.shape.strokeBorder(theme.accentColor.opacity(0.6)) } else { Brackets().stroke(theme.secondColor, lineWidth: 2) } }
                Spacer()
                RingsView(theme: theme, flower: s.flower(), lively: false, paused: false, still: reduceMotion).frame(width: 160, height: 160)
                    .background(Circle().fill(theme.surfaceColor.opacity(0.6)))
            }
            .padding(.horizontal, 24)
        }
        .frame(height: 180).clipShape(look.shape).overlay(look.shape.strokeBorder(theme.accentColor.opacity(0.35)))
        .accessibilityElement(children: .ignore).accessibilityLabel("Preview of \(theme.name) with \(s.flower().label)")
    }

    // MARK: Snippets

    private var snippetsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            hint("Type or say a keyword, or \u{201C}snippets\u{201D}, to copy its text. Snippets are saved as plain text, so don't keep passwords here.")
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach($state.snippets) { $s in
                        let id = s.id
                        HStack(alignment: .firstTextBaseline) {
                            TextField("my address", text: $s.key).frame(width: 170)
                            TextField("The text to copy", text: $s.value, axis: .vertical).lineLimit(1...8)
                            Button { state.removeSnippet(id) } label: { Image(systemName: "minus") }.help("Remove")
                        }
                    }
                    Button("Add snippet") { state.snippets.append(Pair(key: "", value: "")) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
            }
            HStack {
                Button("Save") { state.saveSnippets() }.buttonStyle(ThemedButton(main: true)).keyboardShortcut("s")
                note
            }
        }
        .padding(12)
    }

    // MARK: Widgets

    private var widgetsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach([false, true], id: \.self) { right in
                        VStack(alignment: .leading, spacing: 8) {
                            heading(right ? "Right side, above the assistant" : "Left side")
                            let list = state.widgets.filter { $0.right == right }
                            if list.isEmpty { Text("Nothing here yet").foregroundStyle(theme.quietColor) }
                            ForEach(list) { widgetRow($0) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
            }
            HStack {
                Menu {
                    ForEach(WidgetKind.allCases.filter { k in k.canRepeat || !state.widgets.contains { $0.kind == k } }, id: \.self) { k in
                        Button(k.label) { state.add(k) }
                    }
                }
                label: { MenuFace(text: "Add widget") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                Button("Save") { state.saveWidgets() }.buttonStyle(ThemedButton(main: true)).keyboardShortcut("s")
                note
            }
        }
        .padding(12)
    }

    private func widgetRow(_ w: WidgetItem) -> some View {
        func text(_ key: WritableKeyPath<WidgetItem, String>) -> Binding<String> {
            Binding(get: { state.widgets.first { $0.id == w.id }?[keyPath: key] ?? "" },
                    set: { v in if let i = state.widgets.firstIndex(where: { $0.id == w.id }) { state.widgets[i][keyPath: key] = v } })
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: w.kind.symbol).frame(width: 22)
                Text(w.kind.label).lineLimit(1).frame(width: 130 * k, alignment: .leading)
                Text(w.kind.about).foregroundStyle(theme.quietColor).lineLimit(1)
                Spacer()
                ThemedPicker(title: "Side", options: [(false, "Left"), (true, "Right")], selection: Binding(get: { w.right }, set: { state.setSide(w, right: $0) }), width: 80)
                Button { state.moveUp(w) } label: { Image(systemName: "arrow.up") }.help("Move up")
                Button { state.remove(w) } label: { Image(systemName: "minus") }.help(w.kind == .notes ? "Remove, with its text" : "Remove")
            }
            if w.kind == .weather { TextField("City", text: text(\.value)).frame(width: 260).padding(.leading, 30) }
            if w.kind == .custom {
                HStack {
                    TextField("Title", text: text(\.title)).frame(width: 200)
                    Text("Runs every")
                    TextField("Seconds", value: Binding(get: { state.widgets.first { $0.id == w.id }?.interval ?? 60 }, set: { v in
                        if let i = state.widgets.firstIndex(where: { $0.id == w.id }) { state.widgets[i].interval = min(max(v, 5), 86400) }
                    }), format: .number).frame(width: 60)
                    Text("seconds")
                }
                .padding(.leading, 30)
                TextField("Script, such as: uptime", text: text(\.value), axis: .vertical).lineLimit(1...8)
                    .font(look.font(13, .regular, .monospaced)).padding(.leading, 30)
            }
        }
    }

    // MARK: General

    private var generalTab: some View {
        ScrollView { VStack(alignment: .leading, spacing: 14) {
            Toggle("Open Lily when my Mac starts", isOn: Binding(get: { state.opensAtLogin }, set: { state.setLogin($0) }))
            HStack {
                Text("Name it answers to")
                TextField("Lily", text: $state.assistantName).frame(width: 180)
                Text("also")
                TextField("Another name", text: $state.otherNames).frame(width: 180).help("More names, separated by commas")
            }
            Toggle("Use the microphone", isOn: Binding(get: { state.look.micOn }, set: { v in state.changeLook { $0.micOn = v } }))
            MicPicker(mics: .shared, choice: set(\.microphone)).disabled(!state.look.micOn)
            Toggle("Listen for its name all the time", isOn: $state.listensForName).disabled(!state.look.micOn)
            Button("Teach it how you say its name\u{2026}") { state.tab = 7 }
            hint("Speech is turned into text on this Mac while it waits. macOS shows the orange microphone dot the whole time.")
            HStack {
                Text("Shortcut to show the bar")
                ThemedPicker(title: "Shortcut to show the bar", options: Hotkey.choices.map { ($0.id, $0.label) }, selection: $state.hotkey, width: 210)
            }
            Toggle("F4 by itself shows it too", isOn: Binding(get: { state.look.opensWithF4 }, set: { v in state.changeLook { $0.opensWithF4 = v } }))
            Toggle("Option + Shift + Space starts listening. Hold it down to talk for as long as you like", isOn: set(\.talkShortcut))
            HStack {
                Text("Never click or type in")
                TextField("1Password, Passwords", text: $state.protectedApps).frame(width: 300).help("Apps that commands must not touch, separated by commas")
            }
            Toggle("Count how long each app is in front, on this Mac only", isOn: set(\.tracksTime))
            Toggle("Clipboard history: the last 200 texts you copy, in memory only", isOn: Binding(get: { state.look.clipboardOn }, set: { v in state.changeLook { $0.clipboardOn = v } }))
            HStack(spacing: 16) {
                Toggle("Command history: the last 200, kept on this Mac", isOn: set(\.keepsHistory))
                Button("Clear") { BarModel.shared.clearHistory(); state.note = "History cleared." }
            }
            Toggle("Play a soft sound when Lily hears its name", isOn: set(\.sounds))
            Toggle("When I say something unclear, let Apple Intelligence on this Mac guess what I mean", isOn: set(\.guesses)).disabled(!Brain.isReady)
            Toggle("\u{201C}Play\u{201D} means my library in Apple Music, not Spotify", isOn: set(\.usesAppleMusic))
            Toggle("After a spoken command, listen a few seconds for the next one without the name", isOn: set(\.followsUp))
            Toggle("When I call it by name, show a small bar instead of the whole interface", isOn: set(\.smallWhenCalled))
            Toggle("Speak replies out loud", isOn: set(\.speaksReplies))
            if state.look.speaksReplies {
                HStack {
                    ThemedPicker(title: "Voice", options: Speaker.voices, selection: set(\.voice), width: 230)
                    ThemedSlider(title: "Speed", low: "Slow", high: "Fast", range: 0.3...0.7, step: 0.05, value: set(\.voiceSpeed))
                    Button("Try it") { Speaker.shared.say("Hello, this is how I sound.", always: true) }
                }
            }
            HStack {
                Text("Hide while focusing")
                TextField("Messages, Mail", text: $state.focusApps).frame(width: 300)
                Menu { ForEach(state.appNames, id: \.self) { n in Button(n) { state.focusApps += (state.focusApps.isEmpty ? "" : ", ") + n } } } label: { MenuFace(text: "Add") }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
            HStack {
                Text("\u{201C}Search\u{201D} uses")
                ThemedPicker(title: "Search uses", options: state.searches.map(\.key).filter { !$0.isEmpty }.map { ($0, Interpreter.placeName($0)) }, selection: $state.defaultSearch, width: 160)
            }
            HStack {
                Button("Save") { state.saveSettings() }.buttonStyle(ThemedButton(main: true))
                note
            }
            if !state.problems.isEmpty {
                heading("These files have a problem and were skipped:")
                ForEach(state.problems, id: \.self) { Text($0).foregroundStyle(theme.errorColor).textSelection(.enabled) }
            }
            HStack {
                Button("Quit Lily") { NSApp.terminate(nil) }
                Button("Earlier versions") { BarModel.shared.runHere(.tool(.versions)) }.help("Opens Lily's releases on GitHub")
                hint("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20) }
    }
}

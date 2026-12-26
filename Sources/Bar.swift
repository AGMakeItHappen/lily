import AppKit
import SwiftUI

@MainActor
final class BarModel: ObservableObject {
    static let shared = BarModel()

    @Published var text = "" { didSet { if text != oldValue { textChanged() } } }
    @Published private(set) var suggestions: [Suggestion] = []
    @Published var selected = 0
    /// The list holds results to pick from, such as files, rather than matches for the text.
    @Published private(set) var showingFiles = false
    @Published private(set) var message = ""
    @Published private(set) var messageIsError = false
    @Published private(set) var listening = false { didSet { if listening, !oldValue, active, !following { focusBar() } } }
    /// Listening on after a spoken command, without the name.
    @Published private(set) var following = false
    @Published private(set) var busy = false
    @Published private(set) var focusRequest = 0
    @Published private(set) var settings = Settings.standard
    /// In use, covering the screen. Otherwise it is resting on the desktop or hidden.
    @Published var active = false { didSet { if active != oldValue { watchStats(); stayAwake() } } }
    /// Whether any of it can be seen: not covered, and the screen is on and unlocked.
    @Published var visible = true { didSet { if visible != oldValue { stayAwake() } } }
    private var awake: NSObjectProtocol?
    /// Room to leave for the menu bar and the Dock.
    @Published var insets = EdgeInsets()
    @Published private(set) var stats = SystemStats()
    private var statsTimer: Timer?
    @Published private(set) var panel: CenterPanel?
    /// The blank being asked for before a command runs.
    @Published private(set) var asking: Asking?
    struct Asking { var command: StoredCommand; var query: String; var names: [String]; var values: [String: String] = [:]
        var name: String { names[values.count] }
        var label: String { let n = name.replacingOccurrences(of: "_", with: " "); return n.prefix(1).uppercased() + n.dropFirst() }
    }
    private var past = CommandHistory()
    private var pastFile: URL { store.root.appendingPathComponent("history.json") }
    /// How far back the up arrow has gone.
    private var pastPlace: Int?
    private var background = false
    /// How you say its names, once it was taught.
    @Published private(set) var voice = VoiceProfile()
    private var voiceFile: URL { store.root.appendingPathComponent("voice.json") }
    /// Words it asked where to look for, and the choices, until something else is done.
    private var unsure: (words: String, choices: [Suggestion])?
    @Published var choosingWidgets = false
    /// Whether the interface has the keyboard. Pinned, it can be showing without it.
    @Published var focused = false
    /// Whether the command box itself does, rather than a widget.
    var barFocused = false
    /// Where the panels are, from the top left of the window.
    var panelFrames: [CGRect] = [] { didSet { if panelFrames != oldValue { panelsMoved() } } }
    var panelsMoved: () -> Void = {}
    /// Set by actions after which even a pinned interface shouldn't come back, such as a screenshot.
    var staysAway = false
    @Published var sum = ""
    /// Whether it is waiting for its name to be said.
    @Published private(set) var waiting = false

    let store: Store
    private(set) var interpreter: Interpreter
    let listener = Listener()
    var hide: () -> Void = {}
    var reveal: () -> Void = {}
    var settingsChanged: () -> Void = {}
    private var cameFromName = false
    /// Whether the last command was said rather than typed.
    private var spoke = false

    var theme: Theme { settings.theme() }

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = support.appendingPathComponent("Lily", isDirectory: true)
        store = Store(root: folder)
        interpreter = Interpreter(apps: [], running: [], commands: [], settings: .standard)
        do { try store.prepare() } catch { show("Couldn't create the commands folder: \(error.localizedDescription)", error: true) }
        Mics.shared.changed = { [weak self] in self?.micChanged() }
        listener.onText = { [weak self] in self?.text = $0 }
        listener.onFinish = { [weak self] in self?.heard($0) }
        listener.onError = { [weak self] why in
            guard let self else { return }
            let wasWaiting = self.waiting
            // Silence is no problem when nothing had to be said.
            if self.listening, self.following || self.answersOverlay || self.dictating { self.heard(""); return }
            self.listening = false
            self.waiting = false
            if VoicePill.isShowing { VoicePill.reply(why, problem: true) }
            self.show(why, error: true)
            if !wasWaiting { self.waitForName() }
        }
        listener.onName = { [weak self] in
            guard let self else { return }
            // The question it asked last may be what this answers.
            let kept = self.active ? self.unsure : nil
            // What lies over the screen has to stay visible while a number is said.
            if !self.answersOverlay {
                if self.settings.smallWhenCalled, !self.active { self.text = ""; VoicePill.show() } else { self.reveal() }
            }
            self.unsure = kept
            self.waiting = false
            self.listening = true
            self.chime(good: true)
            self.cameFromName = true
            self.show("Listening\u{2026}", error: false)
        }
        if let d = try? Data(contentsOf: voiceFile) { voice = (try? JSONDecoder().decode(VoiceProfile.self, from: d)) ?? voice }
        if let d = try? Data(contentsOf: pastFile) { past = (try? JSONDecoder().decode(CommandHistory.self, from: d)) ?? past }
        refresh()
    }

    /// Picks up new apps and any command files that were added or edited.
    func refresh() {
        store.reload()
        settings = store.settings
        interpreter = Interpreter(apps: AppCatalog.installed(), running: AppCatalog.running(),
                                  commands: store.commands, settings: store.settings, front: { Thread.isMainThread ? MainActor.assumeIsolated { GuardedInput.frontApp()?.localizedName ?? "" } : "" })
        if !showingFiles { suggestions = interpreter.suggestions(text) }
        if let p = store.problems.first { show("Problem in \(p)", error: true) }
    }

    func appear() {
        asking = nil
        unsure = nil
        pastPlace = nil
        message = ""
        text = ""
        selected = 0
        showingFiles = false
        refresh()
        focusBar()
    }

    /// Puts the keyboard in the command box.
    func focusBar() { focusRequest += 1 }

    private func textChanged() {
        showingFiles = false
        if let n = pastPlace, !past.items.indices.contains(n) || past.items[n] != text { pastPlace = nil }
        suggestions = asking == nil ? interpreter.suggestions(text) : []
        selected = 0
        if !text.isEmpty, asking == nil { message = "" }
    }

    /// macOS slows down apps that aren't in front. Not this one while it is showing, though the Mac and its screen may still sleep.
    private func stayAwake() {
        let wanted = active && visible && (settings.movesWhilePinned || !settings.pinned)
        if wanted, awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Showing the interface") }
        else if !wanted, let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
    }

    private func watchStats() {
        statsTimer?.invalidate()
        statsTimer = nil
        guard active else { return }
        stats = SystemStats.read()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stats = SystemStats.read() }
        }
    }

    func move(_ by: Int) {
        guard !suggestions.isEmpty else { return }
        selected = (selected + by + suggestions.count) % suggestions.count
        if Preview.isOpen, let path = selectedFile { Preview.shared.show(path) }
    }

    // MARK: History

    /// The up and down arrows in an empty bar go through what was typed before. False if they are for the list.
    func recall(_ by: Int) -> Bool {
        guard asking == nil, !showingFiles, pastPlace != nil || by > 0 && text.isEmpty else { return false }
        let n = (pastPlace ?? -1) + by
        if n < 0 { pastPlace = nil; text = ""; return true }
        guard past.items.indices.contains(n) else { return true }
        pastPlace = n
        text = past.items[n]
        return true
    }

    private func remember(_ words: String, _ s: Suggestion) {
        guard settings.keepsHistory, !words.isEmpty, CommandHistory.keeps(s.actions), CommandHistory.keeps(interpreter.parse(words) ?? []) else { return }
        past.add(words)
        savePast()
    }
    private func savePast() { try? Store.encode(past).write(to: pastFile, options: .atomic) }
    func clearHistory() { past.clear(); pastPlace = nil; try? FileManager.default.removeItem(at: pastFile) }

    func historyList() -> Outcome {
        if !settings.keepsHistory { return .failed("Command history is off. Turn it on in Customize > General") }
        if past.items.isEmpty { return .done("No commands yet") }
        return .list("Return runs one again", past.items.prefix(9).map { t in
            var s = interpreter.suggestions(t).first ?? interpreter.describe([.manage])
            s.detail = s.title == t ? "" : s.title
            s.title = t; s.symbol = "clock.arrow.circlepath"; s.key = "past:" + t
            return s
        } + [interpreter.describe([.tool(.clearHistory)])])
    }

    // MARK: Previews

    private var selectedFile: String? {
        guard showingFiles, suggestions.indices.contains(selected), suggestions[selected].actions.count == 1, case .openPath(let p) = suggestions[selected].actions[0], p.hasPrefix("/") else { return nil }
        return p
    }
    /// Space on a found file. False if there is nothing to preview.
    func preview() -> Bool {
        guard text.isEmpty, let path = selectedFile else { return false }
        if Preview.isOpen { Preview.close() } else { Preview.shared.show(path) }
        return true
    }

    func submit() {
        if listening { listener.finish(); return }
        spoke = staying
        if asking != nil { answer(text); return }
        guard !text.isEmpty || showingFiles, suggestions.indices.contains(selected) else { return }
        run(suggestions[selected])
    }

    /// Runs one thing from the home screen without putting the interface away.
    func runHere(_ action: Action) { run(interpreter.describe([action]), stay: true) }

    func run(_ s: Suggestion, stay: Bool = false) {
        Timers.shared.quiet()
        guard !busy else { return }
        if case .tool(.ability(.tryOut(let t)))? = s.actions.first { text = t; show("Change it if you like, then press Return", error: false); focusBar(); return }
        var s = s
        if case .tool(.ability(.again(let n)))? = s.actions.first, let last { s = last; s.actions = Array(repeating: last.actions, count: n).flatMap { $0 } }
        else if !background, s.actions.contains(where: { if case .tool(.ability(.again)) = $0 { return false }; if case .tool(.ability(.guide)) = $0 { return false }; return true }) { last = s }
        // A command that needs words can't run without them, so put its phrase in the box to finish.
        if case .runCommand(let c, let q)? = s.actions.first, q.isEmpty, !c.command.phrases.isEmpty,
           c.command.phrases.allSatisfy({ $0.contains("{query}") }) {
            text = c.command.phrases[0].components(separatedBy: "{query}")[0]
            show("Type the rest, then press Return", error: false)
            return
        }
        if !background { remember(text, s) }
        unsure = nil
        // Not on this Mac, but perhaps somewhere else.
        if case .notFound? = s.actions.first, s.actions.count == 1, let name = interpreter.missingThing(text) {
            text = ""
            busy = true
            show("Looking for \(name)\u{2026}", error: false)
            Task {
                // No app is called that, but a file may be.
                let files = name.count > 2 ? await Runner.findFiles(name) : []
                busy = false
                if files.isEmpty { ask(name, "Nothing called \u{201C}\(name)\u{201D} is on this Mac. Where should I look for it?", interpreter.places(for: name)) } else { finish([.files(files)], stay: stay) }
            }
            return
        }
        if case .runCommand(let c, let q)? = s.actions.first, !c.command.asks.isEmpty {
            if !active { reveal() }
            asking = Asking(command: c, query: q, names: c.command.asks)
            askNext()
            return
        }
        Preview.close()
        busy = true
        show("Working\u{2026}", error: false)
        Task {
            var results = await Runner.run(s.actions, interpreter: interpreter)
            busy = false
            if !background, !results.contains(where: { if case .failed = $0 { return true }; return false }), let line = lesson.ran(s.actions) { results.append(.done(line)) }
            finish(results, stay: stay)
        }
    }

    // MARK: Blanks

    private func askNext() {
        guard let a = asking else { return }
        text = ""
        suggestions = []
        show("\(a.command.command.name) needs this first (\(a.values.count + 1) of \(a.names.count)). Return continues, Escape cancels", error: false)
        focusBar()
    }

    private func answer(_ words: String) {
        let t = words.trimmingCharacters(in: .whitespaces)
        guard var a = asking, !t.isEmpty else { return }
        a.values[a.name] = t
        if a.values.count < a.names.count { asking = a; askNext(); return }
        asking = nil
        text = ""
        run(interpreter.describe([.runFilled(a.command, query: a.query, values: a.values)]))
    }

    var lesson = Lesson()

    /// For "again".
    private var last: Suggestion?

    // MARK: Running by itself

    var isOccupied: Bool { busy || listening || asking != nil || VoiceTrainer.shared.active }

    /// Runs a command from a shortcut or a schedule. Returns why it couldn't.
    func runInBackground(_ words: String, unattended: Bool, allowed: Bool = true) -> String? {
        guard !isOccupied else { return "Something else was running" }
        refresh()
        guard let actions = interpreter.parse(words) else { return "It isn't a command any more" }
        if unattended {
            if !allowed, actions.contains(where: \.isPowerful) { return "It isn't allowed to run by itself" }
            if case .runCommand(let c, _)? = actions.first, !c.command.asks.isEmpty { return "It needs answers first" }
        }
        let typed = text
        background = true
        Runner.unattended = unattended
        busy = true
        Task {
            let results = await Runner.run(actions, interpreter: interpreter)
            Runner.unattended = false
            busy = false
            let bad = results.compactMap { r -> String? in if case .failed(let t) = r { return t }; return nil }
            if unattended, !bad.isEmpty { Scheduler.shared.miss(words, Date(), bad.joined(separator: ". ")) }
            // Someone typing in the bar keeps what they typed.
            if active, !typed.isEmpty || !text.isEmpty { if !bad.isEmpty { show(bad.joined(separator: ". "), error: true) } } else { finish(results, stay: active) }
            background = false
        }
        return nil
    }

    func useShortcut(_ n: Int) {
        guard settings.shortcuts.indices.contains(n) else { return }
        let b = settings.shortcuts[n]
        var words = b.command ?? ""
        if let app = b.app {
            guard let found = interpreter.apps.first(where: { $0.name == app }) ?? interpreter.matches(app, in: interpreter.apps).first?.0 else { reveal(); show("No app called \(app)", error: true); return }
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: found.path), configuration: NSWorkspace.OpenConfiguration())
            return
        }
        words = words.trimmingCharacters(in: .whitespaces)
        if case .runCommand(let c, let q)? = interpreter.parse(words)?.first, !c.command.asks.isEmpty || q.isEmpty && !c.command.phrases.isEmpty && c.command.phrases.allSatisfy({ $0.contains("{query}") }) {
            if !active { reveal() }
            run(interpreter.describe([.runCommand(c, query: q)]))
        } else if let why = runInBackground(words, unattended: false) { reveal(); show("\(words): \(why)", error: true) }
    }

    /// Returns a message about any that another app has taken.
    @discardableResult
    func registerShortcuts() -> String {
        _ = Hotkey.shared.register(settings.hotkey, f4: settings.opensWithF4, talk: settings.talkShortcut)
        let refused = Hotkey.shared.bind(settings.shortcuts)
        return refused.isEmpty ? "" : "Another app already uses \(refused.map(\.label).joined(separator: " and "))"
    }

    func runStartup() {
        let words = settings.startupCommand
        guard !words.isEmpty else { return }
        if let why = runInBackground(words, unattended: true, allowed: settings.startupUnattended) { show("Startup command not run. \(why)", error: true) }
    }

    private func finish(_ results: [Outcome], stay: Bool) {
        var good: [String] = [], bad: [String] = []
        var files: [String]?
        var list: (String, [Suggestion])?
        for r in results {
            switch r {
            case .done(let t): if !t.isEmpty { good.append(t) }
            case .failed(let t): bad.append(t)
            case .files(let f): files = f
            case .list(let title, let l): list = (title, l)
            }
        }
        text = ""
        message = ""
        let away = staysAway
        if !bad.isEmpty, spoke { chime(good: false) }
        Speaker.shared.say((bad.isEmpty ? good : bad).joined(separator: ". "))
        staysAway = false
        let goesOn = staysAwayListening
        staysAwayListening = false
        defer { if !away || goesOn || staying { followUp() } }
        if !active, !settings.pinned, VoicePill.isShowing, list == nil, files == nil { VoicePill.reply((bad.isEmpty ? good : bad).joined(separator: ". "), problem: !bad.isEmpty); return }
        VoicePill.hide()
        if !active {
            // It was put away while working, for clicks for example. A problem is worth coming back for, and pinned it always does.
            if bad.isEmpty, list == nil, files == nil, away || !settings.pinned || ClickPicker.isOpen || SettingsWindow.isOpen { return }
            reveal()
        }
        if stay {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refresh() }
        }
        if let files {
            showingFiles = true
            suggestions = files.map(Tools.file)
            selected = 0
            show(files.isEmpty ? "No files found with that name" : "Return opens one. Tab shows more to do with it", error: files.isEmpty)
        } else if let (title, items) = list, bad.isEmpty {
            pick(title, items)
        } else if !bad.isEmpty {
            show(bad.joined(separator: ". "), error: true)
        } else if good.isEmpty {
            message = ""
            if panel == nil, !stay { putAway() }
        } else {
            show(good.joined(separator: ", "), error: false)
            if panel != nil || stay { return }
            let shown = message
            // Long enough to read it.
            DispatchQueue.main.asyncAfter(deadline: .now() + min(max(Double(shown.count) / 14, 1.6), 9)) { [weak self] in
                guard let self, self.message == shown, self.text.isEmpty, !self.busy, !self.listening, self.panel == nil else { return }
                self.message = ""
                self.putAway()
            }
        }
    }

    private func pick(_ title: String, _ items: [Suggestion]) {
        showingFiles = true
        suggestions = items
        selected = 0
        show(title, error: false)
    }

    /// Shows what else can be done with an entry. False if there is nothing.
    @discardableResult
    func more(_ s: Suggestion?) -> Bool {
        guard !busy, let s, case let items = Tools.more(s), !items.isEmpty else { return false }
        text = ""
        pick(s.title, items)
        return true
    }
    func moreForSelected() -> Bool { suggestions.indices.contains(selected) && (showingFiles || !text.isEmpty) && more(suggestions[selected]) }

    /// Goes away once a command is done, unless pinned.
    private func putAway() { if !settings.pinned { hide() } }

    func show(_ t: String, error: Bool) { message = t; messageIsError = error }

    /// Lists the places to look and remembers what for, so that "on Spotify" is enough of an answer.
    private func ask(_ words: String, _ title: String, _ choices: [Suggestion]) {
        pick(title, Array(choices.prefix(7)))
        unsure = (words, Array(choices.prefix(7)))
        guessed = false
    }
    /// Whether the first choice is what Lily thinks was meant.
    private var guessed = false

    /// The answer needs no name.
    private func answerOn() {
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            for _ in 0..<60 where Speaker.shared.isSpeaking { try? await Task.sleep(nanoseconds: 250_000_000) }
            guard unsure != nil, settings.followsUp, !busy, !listening else { return }
            following = true
            listenOn()
            if !listening { following = false }
        }
    }

    // MARK: Learning the voice

    /// Whether to offer learning it: once, and only where it is of use.
    var offersVoice: Bool { !settings.voiceAsked && settings.welcomed && settings.micOn && settings.listensForName && !settings.names.isEmpty && !voice.covers(settings.names) && !listening && asking == nil }

    func teachVoice() {
        change { $0.voiceAsked = true }
        SettingsWindow.show(tab: 7)
        VoiceTrainer.shared.start(settings.names.map { $0.trimmingCharacters(in: .whitespaces) })
    }

    func learn(_ name: String, _ takes: [VoiceProfile.Take]) {
        voice.names.removeAll { Interpreter.squash($0.name) == Interpreter.squash(name) }
        voice.names.append(.init(name: name, takes: takes))
        do { try Store.encode(voice).write(to: voiceFile, options: .atomic) } catch { show("Couldn't save your voice: \(error.localizedDescription)", error: true) }
    }

    func forgetVoice() {
        guard ThemedQuestion.ask("Forget your voice?", "It goes back to listening for the name by its spelling alone. This can't be undone, but you can teach it again.", button: "Forget") else { return }
        voice = VoiceProfile()
        try? FileManager.default.removeItem(at: voiceFile)
        waitForName()
    }

    // MARK: Learning a command

    func learn(_ t: Teaching) -> Outcome {
        let key = Interpreter.squash(t.phrase)
        let old = store.commands.first { c in c.command.app == t.app && (c.command.phrases + [c.command.name]).contains { Interpreter.squash($0) == key } }
        if let old {
            guard Runner.confirm("Change what \u{201C}\(t.phrase)\u{201D} does?", "You already have a command for that, called \(old.command.name). It will do this instead: \(t.meaning).", button: "Change") else { return .done("Kept \(old.command.name)") }
        }
        var c = t.command
        if let old { c.name = old.command.name; c.phrases = old.command.phrases }
        do { _ = try store.save(c, file: old?.file) } catch { return .failed("Couldn't save it: \(error.localizedDescription)") }
        refresh()
        return .done("Learned \u{201C}\(Teaching.plain(t.phrase))\u{201D}\(t.app.map { " for \($0)" } ?? ""): \(t.meaning)")
    }

    // MARK: Deleting a command

    /// Asks, then moves the command to the Trash and takes out the shortcuts and routines that ran it. Nil means it was kept.
    func delete(_ c: StoredCommand) -> Outcome? {
        func runs(_ words: String) -> Bool { !words.isEmpty && interpreter.customMatch(interpreter.prepare(words))?.0.file == c.file }
        let keys = Set(settings.shortcuts.filter { runs($0.command ?? "") }.map(\.id)), times = Set(settings.routines.filter { runs($0.command) }.map(\.id)), first = runs(settings.startupCommand)
        let also = (keys.isEmpty ? [] : ["its keyboard shortcut"]) + (times.isEmpty ? [] : ["its routine"]) + (first ? ["running it when Lily opens"] : [])
        guard Runner.confirm("Delete \u{201C}\(c.command.name)\u{201D}?", "Its file goes to the Trash." + (also.isEmpty ? "" : " This also removes \(also.joined(separator: " and "))."), button: "Delete") else { return nil }
        do { try store.delete(c.file) } catch { return .failed("Couldn't delete it: \(error.localizedDescription)") }
        ScriptApproval.mark(c.file, imported: false)
        if also.isEmpty { refresh() } else {
            change { s in
                s.shortcuts.removeAll { keys.contains($0.id) }
                s.routines.removeAll { times.contains($0.id) }
                if first { s.startupCommand = "" }
            }
        }
        return .done("Deleted \(c.command.name). Its file is in the Trash")
    }

    // MARK: Voice

    func toggleListening() {
        if listening { listener.finish(); return }
        guard !busy, !VoiceTrainer.shared.active else { return }
        guard settings.micOn else { show("The microphone is off. Press Mic off to turn it on", error: false); return }
        wake()
        Speaker.shared.stop()
        listener.cancel()
        Mics.shared.use(settings.microphone, quietly: true)
        waiting = false
        guard Mics.shared.current != nil else { return } // The interface already says why.
        cameFromName = false
        text = ""
        listening = true
        show("Listening\u{2026}", error: false)
        Task { await listener.start(hints: hints) }
    }

    /// Whether answering these words takes more than a line: a choice, a warning or something to fill in.
    private func needsInterface(_ words: String) -> Bool {
        guard let actions = interpreter.parse(words) else { return true }
        return actions.contains { a in
            switch a {
            case .notFound, .tool(.terminal): return true
            case .runCommand(let c, let q): return !c.command.asks.isEmpty || q.isEmpty && !c.command.phrases.isEmpty && c.command.phrases.allSatisfy { $0.contains("{query}") }
            default: return false
            }
        }
    }

    /// Goes on listening although the interface stays away.
    var staysAwayListening = false

    // MARK: Dictating

    @Published private(set) var dictating = false
    private var pauses = 0
    /// Such as "es-ES". Nil is the language of the commands.
    private var dictatesIn: String?

    /// Types every sentence into the app in front until told to stop, or until nothing was said twice.
    func startDictating(in language: String? = nil) -> Outcome {
        guard settings.micOn else { return .failed("The microphone is off. Say or press Mic on first") }
        guard Clicker.isAllowed else { return Clicker.askForPermission() }
        dictating = true
        dictatesIn = language
        spoke = true
        pauses = 0
        staysAway = true
        if active { hide() }
        Task { try? await Task.sleep(nanoseconds: 500_000_000); dictateOn() }
        return .done("")
    }

    func stopDictating() {
        guard dictating else { return }
        dictating = false
        VoicePill.reply("Stopped dictating", problem: false)
    }

    private func dictateOn() {
        guard dictating, !listening, Mics.shared.current != nil else { return }
        listener.cancel()
        waiting = false
        cameFromName = true
        text = ""
        listening = true
        VoicePill.show()
        Task { await listener.start(hints: dictatesIn == nil ? hints : [], language: dictatesIn, dictates: true) }
    }

    private func dictated(_ words: String) {
        text = ""
        let own = interpreter.prepare(words)
        if words.isEmpty { pauses += 1; if pauses >= 2 { stopDictating(); return } } else { pauses = 0 }
        let order = Dictation.parse(own)
        if order == .stop { stopDictating(); return }
        Task {
            var problem: String?
            switch order {
            case .stop, .nothing: break
            case .scratch: if case .failed(let why) = await Typist.scratch() { problem = why }
            case .text(var t):
                if settings.polishes, Brain.isReady, dictatesIn == nil, t.split(separator: " ").count > 3,
                   let new = try? await Brain.ask(t.trimmingCharacters(in: .whitespaces), Dictation.polishing, longest: 400, seconds: 6), Dictation.isSame(t, new) { t = new + " " }
                if case .failed(let why) = await Typist.type(t) { problem = why }
            }
            staysAway = false
            if let problem { dictating = false; VoicePill.reply(problem, problem: true); waitForName(); return }
            dictateOn()
        }
    }

    /// Listens for the next command for a few seconds, once this one is out of the way.
    func followUp() {
        if !settings.micOn || !settings.listensForName { staying = false }
        guard spoke, settings.followsUp || staying, settings.micOn, settings.listensForName, !background else { return }
        Task {
            try? await Task.sleep(nanoseconds: active && !settings.pinned ? 2_000_000_000 : 400_000_000)
            for _ in 0..<60 where busy || Speaker.shared.isSpeaking { try? await Task.sleep(nanoseconds: 250_000_000) }
            guard spoke, !busy, !listening, asking == nil, !answersOverlay, panel == nil, !ClickPicker.isOpen, !showingFiles, text.isEmpty else { return }
            following = true
            listenOn()
            if !listening { following = false } else if !active { VoicePill.show() }
        }
    }

    private var answersOverlay: Bool { NumberOverlay.isOpen || TargetChooser.isOpen }

    /// Quiet and short, so that the microphone doesn't take it for speech.
    func chime(good: Bool) {
        guard settings.sounds, let s = NSSound(named: good ? "Pop" : "Bottle") else { return }
        s.volume = 0.4
        s.play()
    }

    /// Listens for an answer without the name being said again, if the microphone is in use anyway.
    func listenOn() {
        guard settings.micOn, settings.listensForName, spoke, !listening, !VoiceTrainer.shared.active, Mics.shared.current != nil else { return }
        listener.cancel()
        waiting = false
        cameFromName = true
        listening = true
        Task { await listener.start(hints: hints) }
    }

    private var hints: [String] {
        settings.names + settings.words.values.sorted() + store.commands.flatMap { $0.command.phrases.map { $0.replacingOccurrences(of: "{query}", with: "") } }
            + Array(settings.nicknames.keys) + interpreter.apps.map(\.name)
    }

    /// Listens on through silences, and through talk that isn't meant for it, until told to stop.
    @Published private(set) var staying = false
    private var lastUseful = Date()

    func stay() -> Outcome {
        guard settings.micOn, settings.listensForName else { return .failed("Turn on the microphone and listening for my name first") }
        staying = true
        spoke = true
        lastUseful = Date()
        return .done("I'm listening. Say \u{201C}that's all\u{201D} when you're done")
    }

    private func stopStaying() {
        staying = false
        text = ""
        VoicePill.reply("Say my name when you need me", problem: false)
        if active { putAway() }
    }

    func stopListening() {
        // The interface going away is no reason to stop, only being told to is.
        defer { if staying { followUp() } }
        if listening { listener.cancel(); listening = false }
        if following { following = false; VoicePill.hide() }
        waitForName()
    }

    /// Until when the microphone rests.
    @Published private(set) var restsUntil: Date?
    private var resting = 0

    func rest(for seconds: Double) -> Outcome {
        guard settings.micOn else { return .done("The microphone is already off") }
        let until = Date().addingTimeInterval(seconds)
        restsUntil = until
        staying = false
        resting += 1
        let mine = resting
        spoke = false
        listener.cancel()
        waiting = false
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + seconds) { MainActor.assumeIsolated { if self.resting == mine { self.wake() } } }
        return .done("I'm not listening until \(until.formatted(date: .omitted, time: .shortened)). Press the microphone to talk to me sooner")
    }

    func wake() {
        guard restsUntil != nil else { return }
        restsUntil = nil
        resting += 1
        waitForName()
    }

    /// Starts or stops waiting for the assistant's name, to match the settings.
    func waitForName() {
        if listening || dictating || VoiceTrainer.shared.active { return }
        listener.cancel()
        Mics.shared.use(settings.microphone, quietly: true)
        if Speaker.shared.isSpeaking || restsUntil != nil { waiting = false; return }
        // Without its microphone it waits for that to come back, and the interface says so.
        waiting = settings.micOn && settings.listensForName && !settings.names.isEmpty && Mics.shared.current != nil
        if waiting { Task { if waiting { await listener.start(hints: hints, waitingFor: settings.names, voice: voice) } } }
    }

    /// The chosen microphone went away, came back, or is now another one.
    private func micChanged() {
        if listening { listener.micChanged() }
        else if waiting, Mics.shared.current != nil { listener.micChanged() }
        else { waitForName() }
    }

    /// Stops waiting for the name for a moment. waitForName goes on.
    func pauseName() { if !listening { listener.cancel(); waiting = false } }

    /// Saves new settings and puts them to use. Returns a message if saving failed.
    @discardableResult
    func apply(_ s: Settings) -> String? {
        let old = settings
        do { try store.saveSettings(s) } catch { return "Couldn't save: \(error.localizedDescription)" }
        refresh()
        if !s.micOn, listening { listener.cancel(); listening = false; message = "" }
        Clipboard.shared.update(on: s.clipboardOn)
        if s.tracksTime != old.tracksTime { TimeKeeper.shared.update() }
        if s.opensWithF4 != old.opensWithF4 || s.talkShortcut != old.talkShortcut || s.shortcuts != old.shortcuts { registerShortcuts() }
        if !s.widgets.contains(where: { $0.kind == .spotify }) { SpotifyCenter.shared.free(.widget) }
        if !s.keepsHistory, old.keepsHistory { clearHistory() }
        if s.microphone != old.microphone { Mics.shared.use(s.microphone) }
        if s.names != old.names || s.micOn != old.micOn || s.listensForName != old.listensForName { waitForName() }
        stayAwake()
        settingsChanged()
        SettingsWindow.restyle()
        return nil
    }

    func change(_ change: (inout Settings) -> Void) {
        var s = settings
        change(&s)
        if let problem = apply(s) { show(problem, error: true) }
    }

    func setMic(_ on: Bool) { wake(); change { $0.micOn = on } }
    func setPinned(_ on: Bool) { change { $0.pinned = on }; panelsMoved() }

    /// A pinned interface steps aside for this app's windows, and comes back when they close.
    func returnIfPinned() {
        DispatchQueue.main.async { if self.settings.pinned, !self.active, !ClickPicker.isOpen, !SettingsWindow.isOpen { self.reveal() } }
    }

    // MARK: Widgets

    func toggleWidget(_ kind: WidgetKind) {
        if !kind.canRepeat, settings.widgets.contains(where: { $0.kind == kind }) {
            change { $0.widgets.removeAll { $0.kind == kind } }
            return
        }
        let left = settings.widgets.filter { !$0.right }.count
        // The right column is shorter, because the assistant is below it.
        let right = left > settings.widgets.count - left + 1
        change { $0.widgets.append(WidgetItem(kind, right: right, id: UUID().uuidString)) }
        if kind == .custom { choosingWidgets = false; SettingsWindow.show(tab: 4) }
    }

    /// Notes are saved as they are typed, so this skips looking for new apps and commands.
    func setWidgetValue(_ id: String, _ value: String) {
        var s = settings
        guard let i = s.widgets.firstIndex(where: { $0.id == id }) else { return }
        s.widgets[i].value = value
        do { try store.saveSettings(s); settings = s } catch { show("Couldn't save: \(error.localizedDescription)", error: true) }
    }

    // MARK: Focus

    @Published private(set) var focusEnd: Date?
    private var focusTimer: Timer?
    private var focusHides: [String] = []
    private var focusWatch: NSObjectProtocol?

    /// Hides the chosen apps now, and again whenever one comes forward. They are never quit.
    func startFocus(_ seconds: Double, without named: [String] = []) {
        endFocus()
        focusHides = named.isEmpty ? settings.focusApps : named
        focusEnd = Date().addingTimeInterval(seconds)
        AppCatalog.runningApps.forEach(hideIfDistracting)
        focusWatch = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.hideIfDistracting(app) }
        }
        focusTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.endFocus()
                if !self.active { self.reveal() }
                self.show("Your focus session is over", error: false)
                NSSound(named: "Glass")?.play()
            }
        }
    }

    @discardableResult
    func endFocus() -> Bool {
        focusTimer?.invalidate()
        focusTimer = nil
        if let focusWatch { NSWorkspace.shared.notificationCenter.removeObserver(focusWatch) }
        focusWatch = nil
        defer { focusEnd = nil }
        return focusEnd != nil
    }

    private func hideIfDistracting(_ app: NSRunningApplication) {
        guard app != .current, app.bundleIdentifier != "com.apple.finder", let name = app.localizedName else { return }
        let entry = [AppEntry(name: name, path: app.bundleURL?.path ?? "")]
        if focusHides.contains(where: { !interpreter.matches($0, in: entry, atLeast: 75).isEmpty }) { app.hide() }
    }

    // MARK: The middle of the interface

    func open(_ new: CenterPanel) {
        choosingWidgets = false
        if case .spotify = panel, case .spotify = new {} else { closePanel() }
        panel = new
        if !active { reveal() }
    }
    func showVideos(_ topic: String) { open(.videos(topic)) }
    func closePanel() {
        SignInNotes.shared.shown["videos"] = nil
        SignInNotes.shared.shown["spotify"] = nil
        if case .spotify = panel { SpotifyCenter.shared.free(.panel) }
        panel = nil
    }

    /// Called as the interface goes away. Music and a running command go on.
    func putPanelsAway() {
        unsure = nil
        Preview.close()
        asking = nil
        choosingWidgets = false
        if case .terminal = panel { if !TerminalRun.shared.running { panel = nil } } else if panel?.keepsGoing != true, SignInNotes.shared.shown["videos"] == nil { panel = nil } // The browser taking over must not lose the note.
        SpotifyCenter.shared.interfaceHidden()
    }

    /// Escape closes what is on top first, then the interface.
    func escape() {
        Speaker.shared.stop()
        if Preview.isOpen { Preview.close() }
        else if asking != nil { asking = nil; text = ""; message = "" }
        else if choosingWidgets { choosingWidgets = false }
        else if let p = panel, !p.keepsGoing { closePanel() }
        else { staying = false; hide() }
    }

    func heard(_ said: String) {
        // Correcting a correction would make it impossible to change one.
        var isWordJob = false
        if case .tool(.ability(.words))? = interpreter.parse(said)?.first { isWordJob = true }
        let words = isWordJob ? said : Vocabulary.fix(said, settings.words)
        listening = false
        spoke = true
        if dictating { dictated(words); return }
        let followed = following
        following = false
        defer {
            waitForName()
            // While something moves, "stop" must be heard at any moment.
            if Pointer.shared.isMoving || staying { followUp() }
        }
        if staying, Ability.endsStaying(words) { stopStaying(); return }
        if followed, let u = unsure {
            // Only an answer counts now. Anything else leaves the choices where they are.
            let place = interpreter.placeAnswer(words), n = Interpreter.numberAnswer(words)
            if words.isEmpty || place == nil && n.map({ u.choices.indices.contains($0 - 1) }) != true && !(guessed && Ability.isYes(words) != nil) { return }
        } else if followed {
            // Nobody asked for this one by name, so only a clear instruction counts and the rest is forgotten.
            let actions = interpreter.parse(words)
            let opensSearch = actions?.contains { if case .tool(.ability(.ask)) = $0 { return true }; return false } ?? false
            if staying, Date().timeIntervalSince(lastUseful) > 600 { stopStaying(); return }
            if actions != nil, !opensSearch { lastUseful = Date() }
            guard actions != nil, !opensSearch, staying || !Ability.isGoodbye(words), !answersOverlay else { text = ""; message = ""; if !staying { VoicePill.hide() }; if active { putAway() }; return }
        }
        if answersOverlay {
            if words.isEmpty { return }
            if NumberOverlay.isOpen {
                // Anything else said by name is an ordinary command.
                if let why = NumberOverlay.heard(words) { if interpreter.parse(words) == nil { NumberOverlay.state.note = why; return }; NumberOverlay.close() } else { return }
            } else if case .pick(let n, _)? = OverlayAnswer.parse(words) { TargetChooser.pick(n); return }
            else if OverlayAnswer.parse(words) == .close { TargetChooser.finish(nil); return }
            else { return }
        }
        guard !words.isEmpty else { if VoicePill.isShowing { VoicePill.hide() }; show("I didn't hear anything", error: true); return }
        if asking != nil { answer(words); return }
        if let u = unsure {
            if guessed, let yes = Ability.isYes(words) { guessed = false; if yes { run(u.choices[0]) } else { unsure = nil; text = ""; message = ""; suggestions = [] }; return }
            if let place = interpreter.placeAnswer(words), let a = interpreter.search(u.words, in: place) { run(interpreter.describe([a])); return }
            if let n = Interpreter.numberAnswer(words), u.choices.indices.contains(n - 1) { run(u.choices[n - 1]); return }
        }
        unsure = nil
        if !active, needsInterface(words) { reveal() }
        text = words
        // Overheard chatter shouldn't open searches by itself, and a search may belong in another place than Google, so an
        // unclear sentence asks. The name of an app, said after pressing the button, is clear enough.
        if interpreter.parse(words) == nil {
            var clear = false
            if let named = interpreter.bareName(words) { run(interpreter.describe(named)); return }
            if !cameFromName, case .openApp? = suggestions.first?.actions.first { clear = true }
            if !clear {
                let spoken = interpreter.prepare(words), places = suggestions
                let title = "I don't know how to do \u{201C}\(spoken)\u{201D}. Where should I look? Pick one, or say \u{201C}YouTube\u{201D}"
                guard Brain.isReady, settings.guesses else { ask(spoken, title, places); answerOn(); return }
                busy = true
                show("Let me think\u{2026}", error: false)
                Task {
                    let guess = await Brain.command(for: spoken).flatMap { interpreter.parse($0) }.flatMap { Brain.isSafe($0) ? interpreter.describe($0) : nil }
                    busy = false
                    if let guess { ask(spoken, "Did you mean \u{201C}\(guess.title)\u{201D}? Say \u{201C}yes\u{201D}, or where to look for \u{201C}\(spoken)\u{201D}", [guess] + places) } else { ask(spoken, title, places) }
                    guessed = guess != nil
                    answerOn()
                }
                return
            }
        }
        // Misheard words could do real harm in a terminal.
        if let c = suggestions.first?.actions.compactMap({ a -> String? in if case .tool(.terminal(let c)) = a { return c }; return nil }).first {
            show("I heard this command: \(c)\nClick it to run it, or press Return", error: false)
            return
        }
        if let first = suggestions.first { run(first) }
    }
}

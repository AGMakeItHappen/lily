import AppKit
import Carbon.HIToolbox
import ServiceManagement

// Talking to macOS: finding apps, opening and closing them, running scripts, the global shortcut.

enum AppCatalog {
    static func installed() -> [AppEntry] {
        let home = NSHomeDirectory()
        let roots = ["/Applications", "/System/Cryptexes/App/System/Applications", "/System/Applications",
                     home + "/Applications"]
        var found: [AppEntry] = [AppEntry(name: "Finder", path: "/System/Library/CoreServices/Finder.app")]
        var seen: Set<String> = ["finder", Interpreter.squash("Lily")]
        for root in roots { scan(root, depth: 0, into: &found, seen: &seen) }
        return found
    }

    private static func scan(_ folder: String, depth: Int, into found: inout [AppEntry], seen: inout Set<String>) {
        let items = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted()
        for item in items where !item.hasPrefix(".") {
            let path = folder + "/" + item
            if item.hasSuffix(".app") {
                let name = String(item.dropLast(4))
                if seen.insert(Interpreter.squash(name)).inserted { found.append(AppEntry(name: name, path: path)) }
            } else if depth < 2 {
                var isFolder: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue {
                    scan(path, depth: depth + 1, into: &found, seen: &seen)
                }
            }
        }
    }

    static var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }
    }

    static func running() -> [AppEntry] {
        runningApps.map { AppEntry(name: $0.localizedName ?? "App", path: $0.bundleURL?.path ?? "") }
    }
}

/// What a finished action wants to show.
enum Outcome {
    case done(String)
    case failed(String)
    case files([String])
    /// Things to pick from, with a line above them.
    case list(String, [Suggestion])
}

@MainActor
enum Runner {
    /// Set while a schedule runs something. Nobody is there to answer, so every question counts as a no.
    static var unattended = false
    /// Opens a page in the browser. Replaced in tests, which must not open anything on the screen.
    static var openLink: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    private static var depth = 0

    static func run(_ actions: [Action], interpreter: Interpreter) async -> [Outcome] {
        var results: [Outcome] = []
        var back: [TakeBack.Step] = []
        for a in actions {
            let undo = TakeBack.before(a), r = await run(a, interpreter: interpreter)
            if case .failed = r {} else if let undo { back.append(undo) }
            results.append(r)
        }
        TakeBack.remember(back)
        return results
    }

    static func run(_ action: Action, interpreter: Interpreter) async -> Outcome {
        switch action {
        case .system(let command): return await MacControl.run(command)
        case .tool(let tool): return await Tools.run(tool)
        case .openApp(let app): return await open(app)
        case .closeApp(let app): return close(app, force: false)
        case .forceQuit(let app):
            guard confirm("Force quit \(app.name)?", "Anything you haven't saved in it will be lost.", button: "Force Quit")
            else { return .done("Left \(app.name) open") }
            return close(app, force: true)
        case .closeAll:
            let targets = AppCatalog.runningApps.filter { $0.bundleIdentifier != "com.apple.finder" }
            if targets.isEmpty { return .done("Nothing is open") }
            let names = targets.compactMap(\.localizedName).joined(separator: ", ")
            guard confirm("Close all \(targets.count) apps?", names, button: "Close All") else { return .done("Left everything open") }
            targets.forEach { $0.terminate() }
            return .done("Closing \(targets.count) apps")
        case .openURL(let url):
            return openLink(url) ? .done("Opened \(url.host ?? url.absoluteString)")
                                                : .failed("Couldn't open \(url.absoluteString)")
        case .openPath(let path): return openPath(path)
        case .findFiles(let q): return .files(await findFiles(q))
        case .showVideos(let topic): BarModel.shared.showVideos(topic); return .done("")
        case .runCommand(let stored, let query): return await run(stored, query: query, values: [:], interpreter: interpreter)
        case .runFilled(let stored, let query, let values): return await run(stored, query: query, values: values, interpreter: interpreter)
        case .click(let plan): return await Clicker.run(plan)
        case .clickText(let words, let kind): return await ScreenReader.click(words, kind)
        case .clickPicker: ClickPicker.show(); return .done("")
        case .quitSelf: NSApp.terminate(nil); return .done("")
        case .manage: SettingsWindow.show(); return .done("")
        case .newCommand: SettingsWindow.show(addingCommand: true); return .done("")
        case .notFound(let name): return .failed("Nothing called \u{201C}\(name)\u{201D} was found")
        }
    }

    // MARK: Apps and files

    private static func open(_ app: AppEntry) async -> Outcome {
        do {
            _ = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path),
                                                             configuration: NSWorkspace.OpenConfiguration())
            return .done("Opened \(app.name)")
        } catch { return .failed("\(app.name) didn't open: \(error.localizedDescription)") }
    }

    private static func close(_ app: AppEntry, force: Bool) -> Outcome {
        let targets = AppCatalog.runningApps.filter {
            (!app.path.isEmpty && $0.bundleURL?.path == app.path) || $0.localizedName == app.name
        }
        if targets.isEmpty { return .done("\(app.name) isn't open") }
        let ok = targets.map { force ? $0.forceTerminate() : $0.terminate() }.allSatisfy { $0 }
        return ok ? .done("Closing \(app.name)") : .failed("\(app.name) didn't accept the request to close")
    }

    private static func openPath(_ raw: String) -> Outcome {
        let path = (raw as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: path) else { return .failed("\(raw) doesn't exist") }
        return NSWorkspace.shared.open(URL(fileURLWithPath: path)) ? .done("Opened \((path as NSString).lastPathComponent)")
                                                                   : .failed("Couldn't open \(raw)")
    }

    static func findFiles(_ query: String) async -> [String] {
        let safe = query.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "*", with: "\\*")
        let (_, text) = await process("/usr/bin/mdfind", ["-onlyin", NSHomeDirectory(), "kMDItemFSName == \"*\(safe)*\"cd"])
        let library = NSHomeDirectory() + "/Library/"
        return Array(text.split(separator: "\n").map(String.init)
            .filter { !$0.hasPrefix(library) && !$0.contains("/node_modules/") }
            .sorted { ($0 as NSString).lastPathComponent.count < ($1 as NSString).lastPathComponent.count }
            .prefix(8))
    }

    // MARK: Custom commands

    private static func run(_ stored: StoredCommand, query: String, values: [String: String], interpreter: Interpreter) async -> Outcome {
        let command = stored.command
        guard ScriptApproval.check(stored) else { return .failed("\(command.name): not run") }
        var last = ""
        for step in command.steps {
            // Scripts get the words as $QUERY instead, so spoken or typed text can never become code.
            let value = step.kind == .shell || step.kind == .openURL || step.kind == .lily
                ? step.value : Blanks.fill(step.value, values.merging(["query": query]) { $1 })
            if step.kind == .click {
                guard let plan = step.clicks else { return .failed("\(command.name): no places to click are set") }
                guard ScriptApproval.check(plan, name: command.name) else { return .failed("\(command.name): clicks not run") }
                if case .failed(let why) = await Clicker.run(plan) { return .failed(why) }
                if Clicker.wasStopped { return .done("\(command.name) stopped") }
                continue
            }
            switch await run(step.kind, value, query: query, values: values, interpreter: interpreter) {
            case .failed(let why): return .failed("\(command.name): \(why)")
            case .done(let text): if step.kind == .shell, !text.isEmpty { last = text }
            case .files, .list: break
            }
        }
        return .done(last.isEmpty ? command.name : last)
    }

    private static func run(_ kind: StepKind, _ value: String, query: String, values: [String: String], interpreter: Interpreter) async -> Outcome {
        switch kind {
        case .openApp:
            guard let app = interpreter.matches(value, in: interpreter.apps).first?.0 else { return .failed("no app called \(value)") }
            return await open(app)
        case .closeApp:
            let app = interpreter.matches(value, in: AppCatalog.running(), atLeast: 60).first?.0
            return close(app ?? AppEntry(name: value, path: ""), force: false)
        case .openURL:
            guard let url = Interpreter.fill(value, query, values) else { return .failed("\(value) isn't a web address") }
            let full = url.scheme == nil ? URL(string: "https://" + url.absoluteString) ?? url : url
            return openLink(full) ? .done("") : .failed("couldn't open \(value)")
        case .openPath: return openPath(value)
        case .webSearch:
            guard let url = interpreter.searchURL(value) else { return .failed("couldn't search") }
            return openLink(url) ? .done("") : .failed("couldn't open the browser")
        case .showVideos: BarModel.shared.showVideos(value); return .done("")
        case .clickText: return await ScreenReader.click(value, .left)
        case .click: return .failed("no places to click are set")
        case .shortcut:
            let (code, text) = await process("/usr/bin/shortcuts", ["run", value])
            return code == 0 ? .done("") : .failed(text.isEmpty ? "the Shortcut \(value) failed" : text)
        case .shell:
            guard ScriptApproval.check(value) else { return .failed("script not run") }
            let (code, text) = await process("/bin/zsh", ["-lc", value], environment: Blanks.environment(values).merging(["QUERY": query]) { $1 })
            let short = String(text.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))
            return code == 0 ? .done(short) : .failed(short.isEmpty ? "script failed (code \(code))" : short)
        case .lily:
            // A command can call another, but not without end.
            guard depth < 5 else { return .failed("it goes round in circles") }
            let words = Blanks.fill(value, values.merging(["query": query]) { $1 })
            guard let actions = interpreter.parse(words) else { return .failed("\u{201C}\(words)\u{201D} isn't something Lily can do") }
            // Words that were said must never become part of a terminal command.
            if words != value, actions.contains(where: { if case .tool(.terminal) = $0 { return true }; return false }) { return .failed("use a Run script step to give a terminal command your words") }
            depth += 1
            defer { depth -= 1 }
            for r in await run(actions, interpreter: interpreter) { if case .failed(let why) = r { return .failed(why) } }
            return .done("")
        case .say:
            // Waiting for its name stops meanwhile, so it can't hear itself say it.
            BarModel.shared.pauseName()
            _ = await process("/usr/bin/say", ["--", value])
            BarModel.shared.waitForName()
            return .done("")
        case .copy:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            return .done("")
        case .wait:
            let seconds = min(max(Double(value) ?? 0, 0), 600)
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            return .done("")
        }
    }

    /// With `limit`, a command still running after that many seconds is stopped.
    nonisolated static func process(_ path: String, _ arguments: [String], limit: Double? = nil,
                                            environment extra: [String: String] = [:], folder: String? = nil) async -> (Int32, String) {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = arguments
                p.environment = ProcessInfo.processInfo.environment.merging(extra) { $1 }
                p.currentDirectoryURL = folder.map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser
                p.standardOutput = pipe
                p.standardError = pipe
                p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch {
                    done.resume(returning: (-1, error.localizedDescription)); return
                }
                if let limit { DispatchQueue.global().asyncAfter(deadline: .now() + limit) { if p.isRunning { p.terminate() } } }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                done.resume(returning: (p.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
        }
    }

    static func confirm(_ title: String, _ text: String, button: String) -> Bool {
        !unattended && ThemedQuestion.ask(title, text, button: button)
    }
}

/// A script someone else wrote can do anything, so each new script is shown once before it first runs.
@MainActor
enum ScriptApproval {
    private static let key = "approvedScripts"

    static func approve(_ script: String) {
        var list = UserDefaults.standard.stringArray(forKey: key) ?? []
        if !list.contains(script) { list.append(script); UserDefaults.standard.set(list, forKey: key) }
    }

    /// Saving your own script counts as allowing it, unless it does something worth a warning.
    static func approveOwn(_ script: String) { if ShellCheck.of(script) == .fine { approve(script) } }

    private static let newKey = "importedCommands"
    /// Commands from someone else ask before their first run, whatever they do.
    static func mark(_ file: String, imported: Bool) {
        var list = (UserDefaults.standard.stringArray(forKey: newKey) ?? []).filter { $0 != file }
        if imported { list.append(file) }
        UserDefaults.standard.set(list, forKey: newKey)
    }
    static func check(_ c: StoredCommand) -> Bool {
        guard c.command.isPowerful, (UserDefaults.standard.stringArray(forKey: newKey) ?? []).contains(c.file) else { return true }
        guard Runner.confirm("Run \u{201C}\(c.command.name)\u{201D}?", "It came from an import. Only allow it if you trust where it came from. You'll be asked once.\n\n\(Pack.summary(c.command))", button: "Allow") else { return false }
        mark(c.file, imported: false)
        return true
    }

    static func approve(_ clicks: ClickPlan) { approve(text(clicks)) }

    private static func text(_ clicks: ClickPlan) -> String {
        "click:" + ((try? Store.encode(clicks)).map { String(decoding: $0, as: UTF8.self) } ?? "")
    }

    static func isApproved(_ entry: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).contains(entry)
    }

    /// Clicks from someone else's command can press anything too, so they are also asked about once.
    static func check(_ clicks: ClickPlan, name: String) -> Bool {
        if isApproved(text(clicks)) { return true }
        guard Runner.confirm("Let \u{201C}\(name)\u{201D} click your screen?",
                             "It makes \(clicks.summary). Only allow it if you trust where it came from. You'll be asked once.",
                             button: "Allow") else { return false }
        approve(clicks)
        return true
    }

    static func check(_ script: String) -> Bool {
        if isApproved(script) { return true }
        var warning = ""
        if case .risky(let why) = ShellCheck.of(script) { warning = "Careful: \(why.prefix(1).lowercased() + why.dropFirst()). " }
        guard Runner.confirm("Run this script?", "\(warning)Only allow it if you trust where it came from. You'll be asked once.\n\n\(script.prefix(800))",
                             button: "Run") else { return false }
        approve(script)
        return true
    }
}

@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns a message if macOS refused.
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            if on, SMAppService.mainApp.status == .requiresApproval {
                return "Turn on Lily in System Settings > General > Login Items."
            }
            return nil
        } catch { return error.localizedDescription }
    }
}

/// System-wide keyboard shortcuts. This older Apple interface needs no Accessibility permission.
@MainActor
final class Hotkey {
    static let choices: [(id: String, label: String, key: Int, modifiers: Int)] = [
        ("", "None", 0, 0),
        ("option-space", "Option + Space", kVK_Space, optionKey),
        ("control-space", "Control + Space", kVK_Space, controlKey),
        ("command-shift-space", "Command + Shift + Space", kVK_Space, cmdKey | shiftKey),
        ("option-command-k", "Option + Command + K", kVK_ANSI_K, optionKey | cmdKey)]
    static func label(_ id: String) -> String { choices.first { $0.id == id }?.label ?? choices[0].label }

    static let shared = Hotkey()
    var pressed: ((UInt32) -> Void)?
    var released: ((UInt32) -> Void)?
    private var refs: [EventHotKeyRef] = []
    private var installed = false
    private var escapeRef: EventHotKeyRef?
    private var escapePressed: () -> Void = {}

    /// Takes over Escape everywhere until released, so running clicks can always be stopped.
    func grabEscape(_ action: @escaping () -> Void) {
        installHandler()
        releaseEscape()
        escapePressed = action
        RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: 0x434D4442, id: 3), GetApplicationEventTarget(), 0, &escapeRef)
    }

    func releaseEscape() {
        if let escapeRef { UnregisterEventHotKey(escapeRef) }
        escapeRef = nil
    }

    // MARK: Shortcuts for apps and commands, numbered from 100

    private var binds: [EventHotKeyRef] = []

    /// Returns the ones another app has taken.
    func bind(_ list: [KeyBind]) -> [KeyBind] {
        installHandler()
        binds.forEach { UnregisterEventHotKey($0) }
        binds = []
        var refused: [KeyBind] = []
        for (n, b) in list.enumerated() where !b.label.isEmpty {
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(b.key, b.modifiers, EventHotKeyID(signature: 0x434D4442, id: UInt32(100 + n)), GetApplicationEventTarget(), 0, &ref) == noErr, let ref { binds.append(ref) } else { refused.append(b) }
        }
        return refused
    }

    func isFree(_ key: Int, _ modifiers: Int) -> Bool {
        var ref: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x434D4442, id: 99), GetApplicationEventTarget(), 0, &ref) == noErr, let ref else { return false }
        UnregisterEventHotKey(ref)
        return true
    }

    /// Lets go of every shortcut until they are registered again.
    func pause() {
        (refs + binds).forEach { UnregisterEventHotKey($0) }
        refs = []; binds = []
    }

    private func received(_ number: UInt32) { if number == 3 { escapePressed() } else { pressed?(number) } }

    /// Registers the main shortcut (id 1) if one was chosen, and with `talk` Option + Shift + Space for talking (id 2). False if another app owns the main one.
    /// With `f4`, F4 by itself (id 4) does the same as the main shortcut.
    func register(_ id: String, f4: Bool, talk: Bool) -> Bool {
        installHandler()
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        let c = Hotkey.choices.first { $0.id == id } ?? Hotkey.choices[0]
        let ok = c.id.isEmpty || add(1, c.key, c.modifiers)
        if talk { _ = add(2, kVK_Space, optionKey | shiftKey) }
        if f4 {
            _ = add(4, kVK_F4, 0)
            // Without "Use F1, F2, etc. keys as standard function keys", the bare key arrives as Spotlight (177) or Launchpad (131).
            // With it, those are fn + F4 and stay macOS's own.
            if !Hotkey.plainFunctionKeys { _ = add(4, 177, 0); _ = add(4, 131, 0) }
        }
        return ok
    }

    static var plainFunctionKeys: Bool {
        CFPreferencesCopyAppValue("com.apple.keyboard.fnState" as CFString, kCFPreferencesAnyApplication) as? Bool ?? false
    }

    private func add(_ number: UInt32, _ key: Int, _ modifiers: Int) -> Bool {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x434D4442, id: number)
        let status = RegisterEventHotKey(UInt32(key), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref { refs.append(ref); return true }
        return false
    }

    private func installHandler() {
        if installed { return }
        installed = true
        let types = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let number = id.id, up = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            DispatchQueue.main.async { MainActor.assumeIsolated { if up { Hotkey.shared.released?(number) } else { Hotkey.shared.received(number) } } }
            return noErr
        }, types.count, types, nil, nil)
    }
}

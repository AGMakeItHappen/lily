import AppKit

/// Works with the words selected in the app in front.
@MainActor
enum Selection {
    static func run(_ job: SelectionJob) async -> Outcome {
        let text: String
        if job == .readClipboard {
            guard let t = NSPasteboard.general.string(forType: .string), !t.isEmpty else { return .failed("There is no text on the clipboard") }
            text = t
        } else {
            switch await selected() {
            case .success(let t): text = t
            case .failure(let why): return why.permission ? Clicker.askForPermission() : .failed(why.text)
            }
        }
        let model = BarModel.shared
        switch job {
        case .read, .readClipboard:
            model.hide()
            Speaker.shared.say(text, always: true, longest: 20000)
            return .done("")
        case .count: return .done(TextTools.count(text))
        case .translate(let l): return await Translator.run(text, to: l)
        case .define: return await Tools.run(.define(text.trimmingCharacters(in: .whitespacesAndNewlines)))
        case .search(let place):
            guard let a = model.interpreter.search(String(text.prefix(300)).split(whereSeparator: \.isWhitespace).joined(separator: " "), in: place.isEmpty ? model.settings.defaultSearch : place) else { return .failed("No search place is called \(place)") }
            return await Runner.run([a], interpreter: model.interpreter).first ?? .done("")
        case .change(let how):
            guard text.count <= 5000 else { return .failed("That is too much text to change at once") }
            let new = TextTools.change(text, how)
            // Typing over a selection replaces it, and the app's own Undo brings it back.
            if new == text { return .done("It already is") }
            return isEditable() ? await Typist.place(new) : show(new, "The new text")
        }
    }

    static func run(_ job: LineJob) async -> Outcome {
        let text: String
        switch await selected() {
        case .success(let t): text = t
        case .failure(let why): return why.permission ? Clicker.askForPermission() : .failed(why.text)
        }
        if job == .sum {
            guard let t = LineJob.total(text) else { return .failed("There are no numbers in the selection") }
            let f = NumberFormatter()
            f.numberStyle = .decimal; f.maximumFractionDigits = 6
            return .done("\(f.string(from: NSNumber(value: t.sum)) ?? "\(t.sum)"), from \(t.count) number\(t.count == 1 ? "" : "s")")
        }
        guard text.count <= 50_000 else { return .failed("That is too much text to change at once") }
        guard let new = job.change(text) else { return .failed("Select more than one line first") }
        if new == text { return .done("It already is") }
        return isEditable() ? await Typist.place(new) : show(new, "The new text")
    }

    /// Whether typing would replace what is selected. On a web page it can't, and in a terminal it could run something.
    static func isEditable() -> Bool {
        guard let app = GuardedInput.frontApp(), !["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper"].contains(app.bundleIdentifier ?? "") else { return false }
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 1)
        guard let v = GuardedInput.read(e, kAXFocusedUIElementAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return false }
        var can = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(v as! AXUIElement, kAXSelectedTextAttribute as CFString, &can) == .success && can.boolValue
    }

    static func show(_ text: String, _ title: String, _ rows: [Card.Row] = []) -> Outcome {
        if !BarModel.shared.active { BarModel.shared.reveal() }
        BarModel.shared.open(.card(Card(title: title, text: text, rows: rows)))
        return .done("")
    }

    struct Problem: Error { var text: String; var permission = false }

    static func selected() async -> Result<String, Problem> {
        guard AXIsProcessTrusted() else { return .failure(Problem(text: "", permission: true)) }
        guard let app = GuardedInput.frontApp() else { return .failure(Problem(text: "No app is in front")) }
        if GuardedInput.isProtected(app.processIdentifier) { return .failure(Problem(text: GuardedInput.refusal)) }
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 1)
        if let v = GuardedInput.read(e, kAXFocusedUIElementAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() {
            let field = v as! AXUIElement
            // A password must never be read out.
            if GuardedInput.read(field, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return .failure(Problem(text: "That is a password field")) }
            if let t = GuardedInput.read(field, kAXSelectedTextAttribute) as? String, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .success(t) }
        }
        return .failure(Problem(text: "Nothing is selected, or \(app.localizedName ?? "that app") doesn't say what is. Copy it and say \u{201C}read the clipboard\u{201D} instead"))
    }
}

/// Corrects, rewrites and sums up text with the language model of this Mac.
@MainActor
enum Writer {
    static func run(_ job: WriteJob) async -> Outcome {
        if let why = Brain.why { return .failed(why) }
        let app = GuardedInput.frontApp()?.processIdentifier
        var text = ""
        if case .draft(let t) = job { text = "Write \(t)" } else {
            switch await Selection.selected() {
            case .success(let t): text = t
            case .failure(let why):
                if why.permission { return Clicker.askForPermission() }
                // Without a selection, the page itself is meant.
                guard job == .summarize || job == .explain, case .success(let t) = await PageText.read() else { return .failed(why.text) }
                text = t
            }
        }
        var replaces = false
        if case .rewrite = job { replaces = true } else if job == .fix { replaces = true }
        // The model reads about 4000 pieces of words at once, and what it writes counts too.
        do {
            if !replaces, text.count > 8000, job == .summarize || job == .explain {
                // Every part by itself first, and then all of it from those.
                var short: [String] = []
                for part in Pages.cut(text, 7000).prefix(6) { short.append(try await Brain.ask(job.prompt(part), WriteJob.summarize.instructions, longest: 220)) }
                text = short.joined(separator: "\n")
            }
            guard text.count <= (replaces ? 5000 : 9000) else { return .failed("That is too much text at once. Select a part of it") }
            let new = try await Brain.ask(job.prompt(text), job.instructions, longest: replaces ? 1800 : 900)
            guard !new.isEmpty else { return .failed("Nothing came back") }
            if replaces {
                if new == text { return .done("It is fine as it is") }
                // Only if the same words are still selected, or it would type over something else.
                if GuardedInput.frontApp()?.processIdentifier == app, Selection.isEditable(), case .success(let now) = await Selection.selected(), now == text { return await Typist.place(new) }
            }
            let name: String
            switch job { case .summarize: name = "In short"; case .explain: name = "What it means"; case .answer: name = "Your reply"; case .draft: name = "Your draft"; default: name = "The new text" }
            if job == .summarize || job == .explain { Speaker.shared.say(new) }
            return Selection.show(new, name, [.init(symbol: "wand.and.stars", title: "Written by Apple Intelligence on this Mac", detail: "Check it before you use it")])
        } catch { return .failed(Brain.explain(error)) }
    }
}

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
            return new == text ? .done("It already is") : await Typist.type(new)
        }
    }

    private struct Problem: Error { var text: String; var permission = false }

    private static func selected() async -> Result<String, Problem> {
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

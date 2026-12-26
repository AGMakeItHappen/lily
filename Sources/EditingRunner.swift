import AppKit
import ApplicationServices

@MainActor
enum Editor {
    static func run(_ job: EditJob) async -> Outcome {
        switch job {
        case .letters(let w):
            let letters = w.uppercased().map(String.init)
            Speaker.shared.say(letters.joined(separator: ", "))
            return Selection.show(letters.joined(separator: " "), w)
        case .spell(let s): return await Typist.type(s)
        case .find(let t, let spot): return await find(t, spot, nil)
        case .replace(let a, let b): return await find(a, .select, b)
        default:
            for (k, n) in job.keys { let o = await Typist.press(k, times: n); if case .done = o { continue }; return o }
            return .done("")
        }
    }

    private static func find(_ words: String, _ spot: EditJob.Spot, _ new: String?) async -> Outcome {
        guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
        guard let app = GuardedInput.frontApp() else { return .failed("No app is in front") }
        if GuardedInput.isProtected(app.processIdentifier) { return .failed(GuardedInput.refusal) }
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 1)
        let cannot = "\(app.localizedName ?? "That app") doesn't let me find words in its text"
        guard let v = GuardedInput.read(e, kAXFocusedUIElementAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return .failed(cannot) }
        let field = v as! AXUIElement
        if GuardedInput.read(field, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return .failed("That is a password field") }
        guard let text = GuardedInput.read(field, kAXValueAttribute) as? String, text.utf16.count < 500_000 else { return .failed(cannot) }
        var cursor = CFRange(location: text.utf16.count, length: 0)
        if let r = GuardedInput.read(field, kAXSelectedTextRangeAttribute), CFGetTypeID(r) == AXValueGetTypeID() { AXValueGetValue(r as! AXValue, .cfRange, &cursor) }
        guard let found = TextFinder.range(of: words, in: text, cursor: cursor.location + cursor.length) else { return .failed("I can't find \u{201C}\(words)\u{201D} in this text") }
        let old = (text as NSString).substring(with: found)
        var target = CFRange(location: spot == .after ? NSMaxRange(found) : found.location, length: spot == .before || spot == .after ? 0 : found.length)
        guard let value = AXValueCreate(.cfRange, &target), AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, value) == .success else { return .failed(cannot) }
        if spot == .before || spot == .after || spot == .select && new == nil { BarModel.shared.hide(); BarModel.shared.staysAway = true; return .done("") }
        // Nothing is typed unless exactly that word is selected now.
        try? await Task.sleep(nanoseconds: 60_000_000)
        guard Selection.isEditable(), case .success(let now) = await Selection.selected(), now == old else { return .failed(cannot) }
        if spot == .remove { return await Typist.press(KeyChord(key: .named(51, "Delete")), times: 1) }
        return await Typist.type(TextFinder.like(old, new ?? ""))
    }
}

/// Remembers which app was in front before this one.
@MainActor
final class LastApp {
    static let shared = LastApp()
    private var seen: [NSRunningApplication] = []
    private var token: NSObjectProtocol?

    func start() {
        guard token == nil else { return }
        note(NSWorkspace.shared.frontmostApplication)
        token = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { LastApp.shared.note(app) }
        }
    }

    private func note(_ app: NSRunningApplication?) {
        guard let app, app != .current, app.activationPolicy == .regular else { return }
        seen.removeAll { $0 == app || $0.isTerminated }
        seen.append(app)
        if seen.count > 12 { seen.removeFirst() }
    }

    func back() async -> Outcome {
        let front = GuardedInput.frontApp()
        guard let app = seen.last(where: { $0 != front && !$0.isTerminated }), let url = app.bundleURL else { return .failed("I haven't seen another app in front yet") }
        let o = NSWorkspace.OpenConfiguration()
        o.activates = true
        BarModel.shared.hide()
        do { try await NSWorkspace.shared.openApplication(at: url, configuration: o) } catch { return .failed("\(app.localizedName ?? "That app") didn't open") }
        return .done("")
    }
}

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
        case .find, .replace, .insert, .recase, .span, .sentence: return await change(job)
        default:
            for (k, n) in job.keys { let o = await Typist.press(k, times: n); if case .done = o { continue }; return o }
            return .done("")
        }
    }

    private static func change(_ job: EditJob) async -> Outcome {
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
        guard let plan = TextFinder.plan(job, in: text, cursor: cursor.location + cursor.length) else {
            switch job {
            case .find(let w, _), .replace(let w, _), .insert(_, let w, _), .recase(let w, _): return .failed("I can't find \u{201C}\(w)\u{201D} in this text")
            default: return .failed("I can't find that in this text")
            }
        }
        let old = (text as NSString).substring(with: plan.range)
        var target = CFRange(location: plan.range.location, length: plan.range.length)
        guard let value = AXValueCreate(.cfRange, &target), AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, value) == .success else { return .failed(cannot) }
        guard let new = plan.new else { BarModel.shared.hide(); BarModel.shared.staysAway = true; return .done("") }
        if new == old { return .done("It already is") }
        // Nothing is typed unless exactly those words are selected now.
        try? await Task.sleep(nanoseconds: 60_000_000)
        guard Selection.isEditable(), case .success(let now) = await Selection.selected(), now == old else { return .failed(cannot) }
        if new.isEmpty { return await Typist.press(KeyChord(key: .named(51, "Delete")), times: 1) }
        return await Typist.place(new)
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

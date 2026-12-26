import AppKit
import ApplicationServices

@MainActor
enum KeepRunner {
    static func run(_ job: KeepJob) async -> Outcome {
        let model = BarModel.shared
        switch job {
        case .fact(let t):
            if KeepJob.isSecret(t) { return .failed("I keep things as plain text, so that belongs in the Passwords app") }
            let o = Lists.run(.add([t], KeepJob.list))
            if case .failed = o { return o }
            return .done("I'll remember that \(Facts.turned(t))")
        case .recall(let q):
            let found = Facts.find(q, in: Lists.items(KeepJob.list))
            guard !found.isEmpty else { return .failed("You haven't told me. Say \u{201C}remember that \u{2026}\u{201D} and I will know next time") }
            return .done(found.prefix(3).map { said($0) }.joined(separator: ". "))
        case .forget(let q):
            let found = Facts.find(q, in: Lists.items(KeepJob.list))
            guard let one = found.first else { return .failed("I don't remember anything about that") }
            guard found.count == 1 else { return .failed("That could be \(found.count) things: " + found.prefix(3).map(said).joined(separator: ", ")) }
            if case .failed(let why) = Lists.run(.remove(one, KeepJob.list)) { return .failed(why) }
            return .done("Forgot that \(Facts.turned(one))")
        case .facts:
            let all = Lists.items(KeepJob.list)
            guard !all.isEmpty else { return .done("You haven't asked me to remember anything yet") }
            guard model.active else { return .done(all.suffix(6).map(said).joined(separator: ". ")) }
            return .list("What you told me. Return forgets one", all.reversed().prefix(12).map {
                Suggestion(title: said($0), detail: "", symbol: "brain", actions: [.tool(.ability(.keep(.forget($0))))], key: "fact" + $0)
            })
        case .snippet(let name):
            if KeepJob.isSecret(name) { return .failed("I keep things as plain text, so that belongs in the Passwords app") }
            switch await Selection.selected() {
            case .failure(let why): return why.permission ? Clicker.askForPermission() : .failed(why.text)
            case .success(let t):
                guard t.count <= 20_000 else { return .failed("That is too long for a snippet") }
                let old = model.settings.snippets.firstIndex { Interpreter.squash($0.keyword) == Interpreter.squash(name) }
                if old != nil, !Runner.confirm("Replace the snippet \u{201C}\(name)\u{201D}?", "It holds something else now.", button: "Replace") { return .done("Left it as it was") }
                model.change { s in if let old { s.snippets[old].text = t } else { s.snippets.append(Snippet(keyword: name, text: t)) } }
                return .done("Saved. Say \u{201C}type my \(name)\u{201D} to use it")
            }
        case .page(let wanted):
            guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
            guard let app = GuardedInput.frontApp() else { return .failed("No app is in front") }
            if GuardedInput.isProtected(app.processIdentifier) { return .failed(GuardedInput.refusal) }
            guard let url = await PageText.address(app.processIdentifier), let host = url.host else { return .failed("\(app.localizedName ?? "That app") doesn't tell me which page is open") }
            let parts = host.split(separator: ".").filter { $0 != "www" }
            let name = wanted.isEmpty ? String(parts.first ?? "page") : wanted.lowercased()
            if let old = model.settings.websites.first(where: { Interpreter.squash($0.key) == Interpreter.squash(name) }) {
                if old.value == url.absoluteString { return .done("I already have it as \(old.key)") }
                guard Runner.confirm("Change what \u{201C}\(old.key)\u{201D} opens?", "Now it opens \(old.value)", button: "Change") else { return .done("Left it as it was") }
                model.change { $0.websites[old.key] = url.absoluteString }
            } else { model.change { $0.websites[name] = url.absoluteString } }
            return .done("Saved. Say \u{201C}open \(name)\u{201D} to go there")
        }
    }

    private static func said(_ fact: String) -> String { let t = Facts.turned(fact); return t.prefix(1).uppercased() + t.dropFirst() }
}

extension PageText {
    /// The address of the page in front, as the browser itself reports it.
    nonisolated static func address(_ pid: pid_t) async -> URL? {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                func read(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
                    var v: CFTypeRef?
                    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
                }
                let root = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(root, 0.4)
                if AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success { usleep(250_000) }
                guard let w = read(root, kAXFocusedWindowAttribute) ?? read(root, kAXMainWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() else { return done.resume(returning: nil) }
                let deadline = Date().addingTimeInterval(3)
                var queue = [w as! AXUIElement], next = 0
                while next < queue.count, next < 2500, Date() < deadline {
                    let e = queue[next]; next += 1
                    // The first one found is the page. Those further inside are advertisements and players.
                    if read(e, kAXRoleAttribute) as? String == "AXWebArea" {
                        let v = read(e, "AXURL")
                        let found = (v as? URL) ?? (v as? String).flatMap(URL.init(string:))
                        return done.resume(returning: found.flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") && $0.user == nil ? $0 : nil })
                    }
                    queue += read(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
                }
                done.resume(returning: nil)
            }
        }
    }
}

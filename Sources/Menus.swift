import AppKit
import ApplicationServices

/// Finds and chooses commands in the menu bar of the app in front.
@MainActor
enum Menus {
    static func choose(_ query: String) async -> Outcome {
        guard Clicker.isAllowed, AXIsProcessTrusted() else { return Clicker.askForPermission() }
        guard let app = GuardedInput.frontApp() else { return .failed("No app is in front") }
        if GuardedInput.isProtected(app.processIdentifier) { return .failed(GuardedInput.refusal) }
        let name = app.localizedName ?? "That app"
        let all = await read(app.processIdentifier)
        guard !all.isEmpty else { return .failed("\(name) has no menus that can be read") }
        let found = MenuMatch.find(query, in: all)
        guard let first = found.first else { return .failed("\(name) has nothing called \u{201C}\(query)\u{201D} in its menus") }
        if first.score >= MenuMatch.sure, found.count == 1 || found[1].score < first.score { return await press(first.path, app.processIdentifier) }
        return .list("In \(name)'s menus. Return chooses one", found.prefix(9).map { m in
            Suggestion(title: m.path.last ?? "", detail: m.path.dropLast().joined(separator: " > "), symbol: "filemenu.and.selection",
                       actions: [.tool(.ability(.menuPath(m.path, app.processIdentifier)))], key: m.path.joined(separator: ">"))
        })
    }

    static func press(_ path: [String], _ pid: pid_t) async -> Outcome {
        if GuardedInput.isProtected(pid) { return .failed(GuardedInput.refusal) }
        BarModel.shared.hide()
        BarModel.shared.staysAway = true
        NSRunningApplication(processIdentifier: pid)?.activate()
        try? await Task.sleep(nanoseconds: 250_000_000)
        let ok: Bool = await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                var at = bar(pid)
                for title in path { at = at.flatMap { a in children(a).first { text($0) == title } } }
                // Opening a menu waits until it closes again, which counts as no answer.
                let result = at.map { AXUIElementPerformAction($0, kAXPressAction as CFString) }
                done.resume(returning: result == .success || result == .cannotComplete)
            }
        }
        return ok ? .done("") : .failed("\u{201C}\(path.last ?? "")\u{201D} can't be chosen right now")
    }

    nonisolated private static func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    nonisolated private static func text(_ e: AXUIElement) -> String { value(e, kAXTitleAttribute) as? String ?? "" }
    /// The menu inside a title is skipped, so that children are always titles.
    nonisolated private static func children(_ e: AXUIElement) -> [AXUIElement] {
        let all = value(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
        return all.flatMap { value($0, kAXRoleAttribute) as? String == kAXMenuRole ? value($0, kAXChildrenAttribute) as? [AXUIElement] ?? [] : [$0] }
    }
    nonisolated private static func bar(_ pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.6)
        return value(app, kAXMenuBarAttribute).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
    }

    /// Every command that can be chosen now, as the titles leading to it.
    nonisolated private static func read(_ pid: pid_t) async -> [[String]] {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let top = bar(pid) else { done.resume(returning: []); return }
                var out: [[String]] = []
                let deadline = Date().addingTimeInterval(2.5)
                func walk(_ e: AXUIElement, _ path: [String]) {
                    for c in children(e) {
                        guard Date() < deadline, out.count < 3000 else { return }
                        let t = text(c)
                        if t.isEmpty { continue }
                        let inside = path.count < 4 ? children(c) : []
                        // The Apple menu can shut the Mac down, so it stays out.
                        if path.isEmpty, t == "Apple" { continue }
                        if path.isEmpty || inside.isEmpty { if path.isEmpty || value(c, kAXEnabledAttribute) as? Bool != false { out.append(path + [t]) } }
                        if !inside.isEmpty { walk(c, path + [t]) }
                    }
                }
                walk(top, [])
                done.resume(returning: out)
            }
        }
    }
}

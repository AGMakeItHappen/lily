import AppKit
import ApplicationServices

/// "That's not what I meant": puts the Mac back to how it was before the last command, for what can be put back.
@MainActor
enum TakeBack {
    typealias Step = () async -> Outcome
    private static var steps: [Step] = [], what = ""

    /// Looks at how things are before an action changes them. Nil when there is nothing to put back.
    static func before(_ a: Action) -> Step? {
        switch a {
        case .system(.changeVolume), .system(.setVolume), .system(.mute):
            guard let level = Sound.volume else { return nil }
            let quiet = Sound.isMuted
            return { let ok = Sound.setVolume(level); _ = Sound.setMuted(quiet); return ok ? .done("Volume \(Int((level * 100).rounded()))%\(quiet ? ", muted" : "")") : .failed("The volume can't be changed") }
        case .system(.hideAll), .system(.hideApp), .tool(.ability(.others(_, closing: false))):
            let shown = AppCatalog.runningApps.filter { !$0.isHidden }
            return { let back = shown.filter { !$0.isTerminated && $0.isHidden }; back.forEach { $0.unhide() }; return .done("Showing \(back.count) app\(back.count == 1 ? "" : "s") again") }
        case .closeApp, .closeAll, .forceQuit, .tool(.ability(.others(_, closing: true))):
            let open = AppCatalog.runningApps.compactMap { a in a.bundleURL.map { ($0, a.localizedName ?? "") } }
            return {
                let now = Set(AppCatalog.runningApps.compactMap(\.bundleURL)), gone = open.filter { !now.contains($0.0) }
                guard !gone.isEmpty else { return .failed("Everything is still open") }
                let quietly = NSWorkspace.OpenConfiguration(); quietly.activates = gone.count == 1
                for (u, _) in gone { _ = try? await NSWorkspace.shared.openApplication(at: u, configuration: quietly) }
                return .done("Opened \(ListRequest.join(gone.map(\.1))) again")
            }
        case .openApp(let app):
            func running() -> [NSRunningApplication] { AppCatalog.runningApps.filter { $0.bundleURL?.path == app.path } }
            guard running().isEmpty else { return nil }
            return { running().forEach { $0.terminate() }; return .done("Closing \(app.name)") }
        case .tool(.window), .tool(.ability(.place)), .tool(.ability(.layout(.restore))):
            // One window moves by itself, so the other apps needn't be asked.
            var only: NSRunningApplication?
            if case .tool(.window) = a { only = GuardedInput.frontApp() }
            let old = Windows.frames(only: only)
            guard !old.isEmpty else { return nil }
            return { let n = old.filter { w, f in Windows.frame(w).map { $0 != f && Windows.set(w, f) } ?? false }.count; return n > 0 ? .done("Put the window\(n == 1 ? "" : "s") back") : .failed("Nothing has moved") }
        case .tool(.ability(.mac(.dark))):
            let dark = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark"
            return { await MacSwitches.run(.dark(dark)) }
        case .tool(.ability(.sound(.use(_, let input)))):
            guard let old = Sound.current(input: input) else { return nil }
            return { Sound.use(old, input: input) ? .done("Switched back") : .failed("It isn't connected any more") }
        case .tool(.ability(.file(let j))):
            switch j { case .move, .rename, .trash: return { await FileRunner.run(.putBack) }; default: return nil }
        default: return nil
        }
    }

    static func remember(_ new: [Step]) { if !new.isEmpty { steps = new } }

    static func run() async -> Outcome {
        guard !steps.isEmpty else { return .failed("There is nothing I can take back") }
        let now = steps
        steps = []
        var said: [String] = [], bad: [String] = []
        // The last thing that happened goes first.
        for s in now.reversed() { switch await s() { case .done(let t): if !t.isEmpty { said.append(t) }; case .failed(let t): bad.append(t); default: break } }
        return said.isEmpty && !bad.isEmpty ? .failed(bad.joined(separator: ". ")) : .done(said.joined(separator: ". "))
    }
}

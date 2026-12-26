import AppKit

/// Keeps an eye on the battery or a download until there is something to tell.
@MainActor
final class Watcher {
    static let shared = Watcher()
    private struct Watch { var goal: Int; var rising: Bool }
    private var battery: [Watch] = [], loading: Set<String>?, timer: Timer?, ticks = 0
    private var folder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads") }
    var isWatching: Bool { !battery.isEmpty || loading != nil }

    func run(_ job: WatchJob) -> Outcome {
        switch job {
        case .battery(let goal, let said):
            guard let level = SystemStats.readBattery() else { return .failed("This Mac has no battery") }
            let now = Int((level * 100).rounded()), rising = said ?? (now < goal)
            if WatchJob.reached(goal, rising: rising, now: now) { return .done("It is at \(now)% already") }
            battery.removeAll { $0.goal == goal && $0.rising == rising }
            battery.append(Watch(goal: goal, rising: rising))
            start()
            return .done("I'll tell you when it's \(goal == 100 ? "full" : "at \(goal)%"). It's at \(now)% now")
        case .download:
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return .failed("I can't look into Downloads. Allow Lily in System Settings > Privacy & Security > Files & Folders") }
            let now = WatchJob.unfinished(names)
            guard !now.isEmpty else { return .failed("Nothing is being downloaded into your Downloads folder right now") }
            loading = now
            start()
            return .done("I'll tell you when \(now.count == 1 ? "it's" : "all \(now.count) are") finished")
        case .stop:
            guard isWatching else { return .done("I'm not watching anything") }
            battery = []; loading = nil; stop()
            return .done("I've stopped watching")
        case .list:
            let all = battery.map { "the battery to be at \($0.goal)%" } + (loading == nil ? [] : ["your download to finish"])
            return .done(all.isEmpty ? "I'm not watching anything" : "I'm waiting for " + all.joined(separator: " and "))
        }
    }

    private func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 3, repeats: true) { _ in MainActor.assumeIsolated { Watcher.shared.look() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func stop() { if !isWatching { timer?.invalidate(); timer = nil } }

    private func look() {
        ticks += 1
        if let was = loading, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) {
            if was.isDisjoint(with: names) { loading = nil; Timers.tell(was.count == 1 ? "Your download is finished" : "Your downloads are finished") }
        }
        if ticks % 10 == 0, !battery.isEmpty, let level = SystemStats.readBattery() {
            let now = Int((level * 100).rounded()), hit = battery.filter { WatchJob.reached($0.goal, rising: $0.rising, now: now) }
            if !hit.isEmpty {
                battery.removeAll { w in hit.contains { $0.goal == w.goal && $0.rising == w.rising } }
                Timers.tell(hit.contains { $0.rising } ? "The battery is at \(now)%. You can unplug it" : "The battery is at \(now)%. Time to plug it in")
            }
        }
        stop()
    }
}

extension Clipboard {
    func paste(_ job: PasteJob) async -> Outcome {
        let board = NSPasteboard.general, text: String
        var secret = false
        switch job {
        case .plain:
            guard let t = board.string(forType: .string), !t.isEmpty else { return .failed("There is no text on the clipboard") }
            text = t
            secret = ClipList.isPrivate((board.types ?? []).map(\.rawValue))
        case .look:
            guard let t = board.string(forType: .string), !t.isEmpty else { return .failed("There is no text on the clipboard") }
            if ClipList.isPrivate((board.types ?? []).map(\.rawValue)) { return .failed("What you copied is marked as private, so I don't show it") }
            return Selection.show(String(t.prefix(20_000)), "On the clipboard")
        case .append:
            guard let old = board.string(forType: .string), !old.isEmpty else { return .failed("Nothing is copied yet. Copy the first part, then say \u{201C}copy this too\u{201D}") }
            if ClipList.isPrivate((board.types ?? []).map(\.rawValue)) { return .failed("What you copied is marked as private, so I leave it alone") }
            switch await Selection.selected() {
            case .failure(let why): return why.permission ? Clicker.askForPermission() : .failed(why.text)
            case .success(let new):
                let all = old + (old.hasSuffix("\n") ? "" : "\n") + new
                board.clearContents()
                board.setString(all, forType: .string)
                return .done("Added. \(all.split(whereSeparator: \.isWhitespace).count) words are copied now")
            }
        case .several(let n):
            guard BarModel.shared.settings.clipboardOn else { return list("") }
            let all = (1...n).compactMap(recent)
            guard all.count > 1 else { return .failed("You haven't copied that many things yet") }
            text = all.reversed().joined(separator: "\n")
        case .older(let n):
            guard BarModel.shared.settings.clipboardOn else { return list("") }
            guard let t = recent(n) else { return .failed("You haven't copied that many things yet") }
            text = t
        }
        board.clearContents()
        board.setString(text, forType: .string)
        if secret { board.setString("", forType: .init("org.nspasteboard.ConcealedType")) }
        return await Typist.press(KeyChord.command("v"), times: 1)
    }
}

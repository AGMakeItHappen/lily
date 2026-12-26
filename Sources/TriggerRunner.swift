import AppKit
import IOKit.ps

/// Watches for the things automations wait for. With none set up, nothing is watched.
@MainActor
final class TriggerKeeper {
    static let shared = TriggerKeeper()
    private(set) var all: [Trigger] = []
    private var ran: [Trigger: Date] = [:]
    private var watching = false, screens = 0, onPower = true
    private var file: URL { BarModel.shared.store.root.appendingPathComponent("automations.json") }

    func load() {
        all = (try? JSONDecoder().decode([Trigger].self, from: Data(contentsOf: file))) ?? []
        if !all.isEmpty { watch() }
    }

    func run(_ job: TriggerJob) -> Outcome {
        switch job {
        case .add(let t):
            guard all.count < 30 else { return .failed("That is as many as I can keep. Delete one first") }
            guard !all.contains(t) else { return .done("I do that already") }
            guard save(all + [t]) else { return .failed("It couldn't be saved") }
            watch()
            return .done("\(t.when): \(t.command). Say \u{201C}show my automations\u{201D} to see them all")
        case .remove(let words):
            let gone = TriggerJob.about(words, all)
            guard !gone.isEmpty else { return .failed(all.isEmpty ? "There are no automations" : "No automation is about that") }
            if gone.count > 1 { guard Runner.confirm("Delete \(gone.count) automations?", gone.map { "\($0.when): \($0.command)" }.joined(separator: "\n"), button: "Delete") else { return .done("Kept them") } }
            guard save(all.filter { !gone.contains($0) }) else { return .failed("It couldn't be saved") }
            return .done(gone.count == 1 ? "Deleted: \(gone[0].when.lowercased()), \(gone[0].command)" : "Deleted \(gone.count) automations")
        case .list:
            guard !all.isEmpty else { return .done("Nothing happens by itself yet. Say \u{201C}when I open Notes, mute the sound\u{201D}") }
            return .done(all.map { "\($0.when): \($0.command)" }.joined(separator: ". "))
        }
    }

    private func save(_ new: [Trigger]) -> Bool {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let d = try? e.encode(new), (try? d.write(to: file, options: .atomic)) != nil else { return false }
        all = new
        return true
    }

    private static func charging() -> Bool { IOPSGetProvidingPowerSourceType(IOPSCopyPowerSourcesInfo()?.takeRetainedValue())?.takeUnretainedValue() as String? != kIOPMBatteryPowerKey }

    private func watch() {
        guard !watching else { return }
        watching = true
        screens = NSScreen.screens.count
        onPower = Self.charging()
        let w = NSWorkspace.shared.notificationCenter
        for (name, event) in [(NSWorkspace.didLaunchApplicationNotification, Trigger.Event.opens), (NSWorkspace.didTerminateApplicationNotification, .closes)] {
            w.addObserver(forName: name, object: nil, queue: .main) { note in
                let app = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.localizedName ?? ""
                MainActor.assumeIsolated { TriggerKeeper.shared.happened(event, app) }
            }
        }
        w.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            // The network and the screens need a moment.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { MainActor.assumeIsolated { TriggerKeeper.shared.happened(.wakes) } }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let k = TriggerKeeper.shared, n = NSScreen.screens.count
                defer { k.screens = n }
                if n > k.screens { k.happened(.display) }
            }
        }
        if let s = IOPSNotificationCreateRunLoopSource({ _ in
            MainActor.assumeIsolated {
                let k = TriggerKeeper.shared, now = TriggerKeeper.charging()
                guard now != k.onPower else { return }
                k.onPower = now
                k.happened(now ? .plugged : .unplugged)
            }
        }, nil)?.takeRetainedValue() { CFRunLoopAddSource(CFRunLoopGetMain(), s, .defaultMode) }
    }

    private func happened(_ event: Trigger.Event, _ app: String = "") {
        for t in all where t.event == event && t.app.caseInsensitiveCompare(app) == .orderedSame {
            // Two automations that set each other off would never stop.
            if let d = ran[t], Date().timeIntervalSince(d) < 10 { continue }
            ran[t] = Date()
            start(t, tries: 0)
        }
    }

    private func start(_ t: Trigger, tries: Int) {
        if BarModel.shared.isOccupied, tries < 12 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self.start(t, tries: tries + 1) } }
            return
        }
        guard all.contains(t) else { return }
        if let why = BarModel.shared.runInBackground(t.command, unattended: true, allowed: false) { Scheduler.shared.miss(t.command, Date(), why) }
    }
}

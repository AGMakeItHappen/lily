import AppKit

/// Commands that wait for a while: "go to sleep in 30 minutes". They are gone when Lily closes.
@MainActor
final class Later {
    static let shared = Later()
    struct Item { var id: Int; var command: String; var at: Date; var every: Double? = nil; var says = "" }
    private(set) var items: [Item] = []
    private var count = 0

    func add(_ command: String, _ seconds: Double) -> Outcome {
        guard items.count < 20 else { return .failed("That is as much as I can plan at once") }
        count += 1
        let i = Item(id: count, command: command, at: Date().addingTimeInterval(seconds))
        items.append(i)
        wait(i)
        return .done("I'll do that at \(i.at.formatted(date: .omitted, time: .shortened)): \(command). Say \u{201C}cancel \(command)\u{201D} to stop it")
    }

    func every(_ seconds: Double, _ command: String, says: String) -> Outcome {
        guard items.count < 20 else { return .failed("That is as much as I can plan at once") }
        // Asking for the same thing again changes how often.
        let name = says.isEmpty ? command : says
        items.removeAll { $0.every != nil && $0.command == name }
        count += 1
        let i = Item(id: count, command: name, at: Date().addingTimeInterval(seconds), every: seconds, says: says)
        items.append(i)
        again(i)
        return .done("Every \(Span.words(seconds)) while I'm open: \(name). Say \u{201C}\(says.isEmpty ? "stop repeating \(command)" : "stop reminding me")\u{201D} to end it")
    }

    private func again(_ i: Item) {
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(i.at.timeIntervalSinceNow, 1)) {
            MainActor.assumeIsolated {
                guard let n = self.items.firstIndex(where: { $0.id == i.id }), let every = i.every else { return }
                let late = Date().timeIntervalSince(i.at) > 120, away = TimeKeeper.idle > min(every, 300)
                // Nobody needs a break from being away, and the turns missed in between don't pile up.
                if !late, !away {
                    if i.says.isEmpty { _ = BarModel.shared.runInBackground(i.command, unattended: true, allowed: false) } else { Timers.nudge(i.says) }
                }
                self.items[n].at = Date().addingTimeInterval(every)
                self.again(self.items[n])
            }
        }
    }

    private func wait(_ i: Item, tries: Int = 0) {
        // By the clock, so that a Mac that slept in between doesn't start counting again.
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(i.at.timeIntervalSinceNow, tries > 0 ? 5 : 0)) {
            MainActor.assumeIsolated {
                guard self.items.contains(where: { $0.id == i.id }) else { return }
                // Something said an hour ago shouldn't happen the moment the Mac wakes up.
                let late = Date().timeIntervalSince(i.at) > 120
                if !late, BarModel.shared.isOccupied, tries < 12 { self.wait(i, tries: tries + 1); return }
                self.items.removeAll { $0.id == i.id }
                if let why = late ? "The Mac was asleep" : BarModel.shared.runInBackground(i.command, unattended: true, allowed: false) { Scheduler.shared.miss(i.command, i.at, why) }
            }
        }
    }

    func stop(_ words: String) -> Outcome {
        let key = Interpreter.squash(words)
        let gone = items.filter { $0.every != nil && (key.isEmpty || Interpreter.squash($0.command).contains(key)) }
        guard !gone.isEmpty else { return .failed(items.contains { $0.every != nil } ? "Nothing like that repeats" : "Nothing is repeating") }
        items.removeAll { i in gone.contains { $0.id == i.id } }
        return .done("Stopped: " + gone.map(\.command).joined(separator: ", "))
    }

    func cancel(_ words: String) -> Outcome {
        let key = Interpreter.squash(words)
        let gone = key.isEmpty ? items : items.filter { Interpreter.squash($0.command).contains(key) }
        guard !gone.isEmpty else { return .failed(items.isEmpty ? "Nothing is planned" : "Nothing like that is planned") }
        items.removeAll { i in gone.contains { $0.id == i.id } }
        return .done("Cancelled: " + gone.map(\.command).joined(separator: ", "))
    }

    func list() -> Outcome {
        items.isEmpty ? .done("Nothing is planned") : .done(items.sorted { $0.at < $1.at }.map { "\($0.command) \($0.every.map { "every \(Span.words($0)), next" } ?? "") at \($0.at.formatted(date: .omitted, time: .shortened))" }.joined(separator: ", "))
    }
}

import AppKit

/// Timers, alarms and the stopwatch. They are kept when Lily is closed, but nothing can ring while the Mac sleeps.
@MainActor
final class Timers: ObservableObject {
    static let shared = Timers()
    struct Item: Codable, Identifiable, Equatable {
        var id = UUID().uuidString
        var name: String
        var end: Date
        var isAlarm = false
        /// The seconds left when it was paused.
        var paused: Double?
        func left(_ now: Date = Date()) -> Double { paused ?? max(end.timeIntervalSince(now), 0) }
        var title: String { (name.isEmpty ? "" : name + " ") + (isAlarm ? "alarm" : "timer") }
    }
    @Published private(set) var items: [Item] = [] { didSet { save() } }
    private(set) var watchStart: Date?
    private var plan = 0, rings = 0
    /// Replaced in tests, which shouldn't make noise or show anything.
    var ring: (Item, Bool) -> Void = Timers.announce
    private let store = UserDefaults.standard

    func load() {
        if let d = store.data(forKey: "timers"), let old = try? JSONDecoder().decode([Item].self, from: d) { items = old }
        check()
    }
    private func save() { store.set(try? JSONEncoder().encode(items), forKey: "timers") }

    @discardableResult
    func start(_ seconds: Double, name: String) -> Item {
        let t = Item(name: name, end: Date().addingTimeInterval(seconds))
        items.append(t); sort()
        return t
    }
    func stop(_ id: String) { items.removeAll { $0.id == id }; schedule() }
    private func sort() { items.sort { $0.left() < $1.left() }; schedule() }

    /// Counts by the clock on the wall, so that time spent asleep isn't lost.
    private func schedule() {
        plan += 1
        let mine = plan
        guard let next = items.filter({ $0.paused == nil }).map(\.end).min() else { return }
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(next.timeIntervalSinceNow, 0)) { [weak self] in
            MainActor.assumeIsolated { if self?.plan == mine { self?.check() } }
        }
    }

    private func check() {
        let now = Date(), over = items.filter { $0.paused == nil && $0.end <= now }
        items.removeAll { t in over.contains { $0.id == t.id } }
        lastRung = over.last ?? lastRung
        for t in over { ring(t, now.timeIntervalSince(t.end) > 60) }
        schedule()
    }

    private static func announce(_ t: Item, late: Bool) {
        let when = t.end.formatted(date: .omitted, time: .shortened)
        let words = late ? "Your \(t.title) ended at \(when), while this Mac was asleep or Lily was closed" : t.isAlarm ? "It's \(when)\(t.name.isEmpty ? "" : ", \(t.name)")" : t.name.isEmpty ? "Time's up" : "Your \(t.name) timer is done"
        tell(words, times: late ? 1 : t.isAlarm ? 30 : 4)
    }
    /// Comes up by itself with some news.
    static func tell(_ words: String, times: Int = 2) {
        let model = BarModel.shared
        if !model.active { model.reveal() }
        model.show(words, error: false)
        Speaker.shared.say(words)
        shared.sound(times)
    }
    /// The same, but small and out of the way.
    static func nudge(_ words: String) {
        if BarModel.shared.active { BarModel.shared.show(words, error: false) } else { VoicePill.show(); VoicePill.reply(words, problem: false) }
        Speaker.shared.say(words)
        shared.sound(1)
    }
    private func sound(_ times: Int) {
        rings += 1
        let mine = rings
        ringsUntil = Date().addingTimeInterval(Double(times) * 1.6)
        for n in 0..<times {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 1.6) { [weak self] in
                MainActor.assumeIsolated { if self?.rings == mine { NSSound(named: "Glass")?.play() } }
            }
        }
    }
    /// Anything you say or type ends the ringing.
    func quiet() {
        if Date() < ringsUntil { silenced = Date() }
        ringsUntil = .distantPast
        rings += 1
    }
    private var ringsUntil = Date.distantPast, silenced = Date.distantPast, lastRung: Item?

    private func choose(_ name: String, _ verb: String, _ make: (String) -> TimerRequest) -> (Item?, Outcome) {
        if items.isEmpty { return (nil, .failed("No timer is running")) }
        if name.isEmpty {
            if items.count == 1 { return (items[0], .done("")) }
            return (nil, .list("Return chooses which one to \(verb)", items.prefix(9).map { t in
                Suggestion(title: t.title.prefix(1).uppercased() + t.title.dropFirst(), detail: Interpreter.clock(t.left()) + " left", symbol: t.isAlarm ? "alarm.fill" : "timer", actions: [.tool(.ability(.timer(make(t.name.isEmpty ? "#" + t.id : t.name))))], key: t.id)
            }))
        }
        if let t = items.first(where: { "#" + $0.id == name }) ?? items.first(where: { $0.name == name }) ?? items.first(where: { !$0.name.isEmpty && ($0.name.contains(name) || name.contains($0.name)) }) { return (t, .done("")) }
        return (nil, .failed("No timer is called \(name)"))
    }

    func run(_ r: TimerRequest) -> Outcome {
        func change(_ id: String, _ edit: (inout Item) -> Void) { if let i = items.firstIndex(where: { $0.id == id }) { edit(&items[i]) }; sort() }
        switch r {
        case .start(let s, let n):
            guard items.count < 30 else { return .failed("That is a lot of timers. Stop one first") }
            return .done("\(start(s, name: n).title.prefix(1).uppercased() + (n.isEmpty ? "timer" : n + " timer").dropFirst()) set for \(Span.words(s))")
        case .alarm(let h, let m, let n):
            guard let at = TimerRequest.next(h, m, after: Date()) else { return .failed("That isn't a time") }
            items.append(Item(name: n, end: at, isAlarm: true)); sort()
            let when = Reminder(title: "", date: at).when()
            return .done("Alarm set for \(when.prefix(1).lowercased() + when.dropFirst()). This Mac has to be awake then")
        case .left(let n):
            if items.isEmpty { return .done("No timer is running") }
            let shown = n.isEmpty ? items : choose(n, "check") { .left($0) }.0.map { [$0] } ?? []
            if shown.isEmpty { return .failed("No timer is called \(n)") }
            return .done(shown.prefix(4).map { t in "\(Span.words(t.left())) left on the \(t.title)\(t.paused == nil ? "" : ", which is paused")" }.joined(separator: ". "))
        case .add(let s, let n):
            // Without a name, the one that ends first is the one in mind.
            let (t, answer) = n.isEmpty && !items.isEmpty ? (items[0], .done("")) : choose(n, "extend") { .add(s, name: $0) }
            guard let t else { return answer }
            change(t.id) { if let p = $0.paused { $0.paused = p + s } else { $0.end.addTimeInterval(s) } }
            return .done("\(Span.words(t.left() + s)) left on the \(t.title)")
        case .pause(let n):
            let (t, answer) = choose(n, "pause") { .pause($0) }
            guard let t else { return answer }
            if t.isAlarm { return .failed("An alarm can't be paused. Say \u{201C}stop the alarm\u{201D} instead") }
            if t.paused == nil { change(t.id) { $0.paused = t.left() } }
            return .done("Paused with \(Span.words(t.left())) left")
        case .resume(let n):
            let waiting = items.filter { $0.paused != nil }
            let (t, answer) = n.isEmpty && waiting.count == 1 ? (waiting[0], .done("")) : choose(n, "continue") { .resume($0) }
            guard let t else { return answer }
            guard let p = t.paused else { return .done("It is already running") }
            change(t.id) { $0.end = Date().addingTimeInterval(p); $0.paused = nil }
            return .done("\(Span.words(p)) left on the \(t.title)")
        case .howLong: return .failed("For how long? Say \u{201C}timer 5 minutes\u{201D}, or \u{201C}10 minute pasta timer\u{201D}")
        case .snooze(let s):
            guard let old = lastRung else { return .failed("Nothing has rung yet") }
            items.append(Item(name: old.name, end: Date().addingTimeInterval(s), isAlarm: old.isAlarm)); sort()
            return .done("I'll ring again in \(Span.words(s))")
        case .stop(let n):
            // The one that was ringing is meant, and it is quiet already.
            if n.isEmpty, Date().timeIntervalSince(silenced) < 2 { return .done("Stopped") }
            let (t, answer) = choose(n, "stop") { .stop($0) }
            guard let t else { return answer }
            stop(t.id)
            return .done("Stopped the \(t.title)")
        case .stopAll:
            let n = items.count
            items = []; schedule()
            return .done(n == 0 ? "No timer was running" : "Stopped \(n == 1 ? "it" : "all \(n)")")
        case .watch(.start): watchStart = Date(); return .done("Stopwatch started")
        case .watch(let w):
            guard let from = watchStart else { return .failed("The stopwatch isn't running") }
            if w == .stop { watchStart = nil }
            return .done((w == .stop ? "Stopped at " : "") + Span.words(max(Date().timeIntervalSince(from).rounded(.down), 0)))
        }
    }
}

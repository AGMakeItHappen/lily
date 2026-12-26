import Foundation

/// How Lily speaks.
enum SpeechJob: Hashable {
    case faster, slower, normal, next, named(String), list

    static func parse(_ text: String) -> SpeechJob? {
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        if groups("(?:speak|talk|read)(?: a (?:bit|little))? (?:faster|quicker|more quickly)(?: please)?|you(?:'re| are) (?:speaking |talking )?too slow") != nil { return .faster }
        if groups("(?:speak|talk|read)(?: a (?:bit|little))? (?:slower|more slowly)(?: please)?|you(?:'re| are) (?:speaking |talking )?too fast") != nil { return .slower }
        if groups("(?:speak|talk|read) (?:normally|at (?:a |the |your )?normal speed)") != nil { return .normal }
        if groups("(?:what|which) voices (?:do you have|are there|can you use)|(?:show |list )(?:me )?(?:the |your |all )?voices") != nil { return .list }
        if groups("(?:change|switch) (?:your|the) voice|(?:use|try) (?:a different|another|a new|the next) voice|next voice") != nil { return .next }
        if let g = groups("(?:change|switch|set) (?:your|the) voice to (.+)|(?:use|speak (?:with|in)|talk (?:with|in)) (?:the )?(.+?)(?:'s)? voice|(?:speak|talk) (?:like|as) ([a-z]+)") { return .named(g[1] + g[2] + g[3]) }
        return nil
    }
    var title: String {
        switch self {
        case .faster: return "Speak faster"
        case .slower: return "Speak slower"
        case .normal: return "Speak at the usual speed"
        case .next: return "Use another voice"
        case .named(let n): return "Speak with the voice \(n.capitalized)"
        case .list: return "Show the voices"
        }
    }
}

/// How long each app was in front. Only counted once somebody asks for it, and only on this Mac.
enum TimeJob: Hashable {
    enum When: String, Hashable { case today, yesterday, week = "this week" }
    case track(Bool), app(String, When), top(When), clear

    static func parse(_ text: String) -> TimeJob? {
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        func when(_ s: String) -> When { s.lowercased().contains("yesterday") ? .yesterday : s.lowercased().contains("week") ? .week : .today }
        if groups("(?:start |begin )?(?:keep(?:ing)? track of|track(?:ing)?|count(?:ing)?) (?:my )?(?:app |screen )?time(?: on)?|(?:turn on|start) (?:time|screen time) tracking") != nil { return .track(true) }
        if groups("(?:stop|don't) (?:keep(?:ing)? track of|track(?:ing)?|count(?:ing)?) (?:my )?(?:app |screen )?time|(?:turn off|stop) (?:time|screen time) tracking") != nil { return .track(false) }
        if groups("(?:delete|clear|forget) (?:my )?(?:app|screen) time(?: history)?") != nil { return .clear }
        let day = "(?: (today|yesterday|this week|in the last week))?"
        if groups("how long have i been (?:working|on (?:my |the |this )?(?:mac|computer|laptop)|at (?:my |the |this )?(?:mac|computer|laptop))\(day)") != nil { return .top(.today) }
        if let g = groups("how (?:much time|long) (?:did i spend|have i spent|have i been|was i|did i use|have i used)(?: (?:in|on|with|using))? ((?!(?:today|yesterday)$|(?:an?|hold|the phone)\\b).+?)\(day)") { return .app(g[1], when(g[2])) }
        if let g = groups("(?:which|what) apps (?:did i use|have i used|do i use)(?: the)?(?: most)?\(day)|(?:show |what(?:'s| is|'s been) )?(?:me )?my (?:app|screen) time\(day)|what did i (?:do|work on)(?: on (?:my|the) mac)?\(day)|where did my (?:time|day) go\(day)|how much time did i spend on (?:my |the )?(?:mac|computer)\(day)") { return .top(when(g.dropFirst().joined())) }
        return nil
    }
    var title: String {
        switch self {
        case .track(let on): return on ? "Keep track of how long I use each app" : "Stop keeping track of my time"
        case .app(let a, let w): return "Time in \(a) \(w.rawValue)"
        case .top(let w): return "Which apps took the time \(w.rawValue)"
        case .clear: return "Delete what was counted"
        }
    }
}

/// Seconds for each app on each day.
struct AppTimes: Codable, Hashable {
    var days: [String: [String: Double]] = [:]
    static let kept = 14

    static func key(_ d: Date, _ c: Calendar = .current) -> String {
        let p = c.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }
    mutating func add(_ app: String, _ seconds: Double, at d: Date) {
        days[AppTimes.key(d), default: [:]][app, default: 0] += seconds
        if days.count > AppTimes.kept { for k in days.keys.sorted().dropLast(AppTimes.kept) { days[k] = nil } }
    }
    func total(_ w: TimeJob.When, now: Date) -> [(app: String, seconds: Double)] {
        let c = Calendar.current, back = w == .today ? 0...0 : w == .yesterday ? 1...1 : 0...6
        var sum: [String: Double] = [:]
        for n in back { if let d = c.date(byAdding: .day, value: -n, to: now) { for (a, s) in days[AppTimes.key(d)] ?? [:] { sum[a, default: 0] += s } } }
        return sum.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { ($0.key, $0.value) }
    }
    static func words(_ s: Double) -> String {
        let m = Int((s / 60).rounded()), h = m / 60, r = m % 60
        if m < 1 { return "less than a minute" }
        return [h > 0 ? "\(h) hour\(h == 1 ? "" : "s")" : "", r > 0 ? "\(r) minute\(r == 1 ? "" : "s")" : ""].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

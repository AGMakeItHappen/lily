import Foundation

/// The calendar by voice.
enum CalendarJob: Hashable {
    case join, next
    /// What is on one day, counted from today.
    case day(Int)
    /// A new event, and how many seconds it lasts.
    case add(Reminder, Double)

    private static let thing = "(?:meeting|event|appointment|call|class|lesson|lecture)"

    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> CalendarJob? {
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        if groups("(?:join|enter|open|start|get me (?:in|into|to)|take me to|hop on|jump (?:on|into)) (?:my |the |this )?(?:next |current |upcoming )?(?:zoom |teams |google |video |online )?(?:meeting|call|class|lecture|meet)(?: link| now)?") != nil { return .join }
        if groups("(?:when(?:'s| is)|what(?:'s| is)) (?:my |the )?(?:next|upcoming) \(thing)|(?:when do i have|do i have) (?:my |a |an |any )?(?:next )?\(thing)s?(?: (?:soon|coming up))?|what(?:'s| is) (?:coming )?up next|(?:my )?next (?:event|appointment)") != nil { return .next }
        let days = "(today|tonight|tomorrow|the day after tomorrow|day after tomorrow|(?:(?:on|this|next) )?(?:sunday|monday|tuesday|wednesday|thursday|friday|saturday)|on [a-z0-9 ]+)"
        if let g = groups("(?:what(?:'s| is| do i have| have i got)|show(?: me)?|check|read)?(?: ?on)?(?: ?in)? ?(?:my |the )?(?:events|calendar|schedule|agenda|meetings|appointments|plans?|day)(?: look like)?(?: for| on)? \(days)|(?:am i|are we) (?:free|busy)(?: on| for)? \(days)|(?:what do i have|what have i got|do i have (?:anything|something|any (?:plans|meetings|events)|plans|meetings|an? (?:call|meeting|class|appointment)))(?: on| planned| going on)*(?: for| on)? \(days)|what(?:'s| is)(?: on| happening| planned)(?: for| on)? \(days)") {
            let d = (g[1] + g[2] + g[3] + g[4]).lowercased()
            return offset(d, now, calendar).map { .day($0) }
        }
        var what: String?
        if let g = groups("(?:add|put|create|make|set up|schedule|book|plan) (.+?) (?:to|in|on|into) (?:my |the )?calendar(?: (?:for )?(.+))?") { what = g[1] + " " + g[2] }
        else if let g = groups("(?:add|create|make|set up|schedule|book|plan|new)(?: me)? (?:an? |the )?(?:new )?(?:calendar )?(?:event|entry|appointment)(?: (?:called|named|titled|for|about))? (.+)") { what = g[1] }
        else if let g = groups("(?:schedule|book|set up|plan|add|create|new) (?:an? )?((?:[a-z]+ ){0,2}(?:meeting|call|class|lesson|lunch|dinner|breakfast|coffee|appointment|party|interview) .+)") { what = g[1] }
        guard let what, let (r, seconds) = event(what, now, calendar) else { return nil }
        return .add(r, seconds)
    }

    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    static func offset(_ said: String, _ now: Date, _ calendar: Calendar) -> Int? {
        var d = said
        if d == "today" || d == "tonight" { return 0 }
        if weekdays.contains(d) { d = "on " + d }
        // "Friday" on a Friday is today, unless it is the next one.
        if let i = weekdays.firstIndex(where: { d.hasSuffix($0) }), !d.hasPrefix("next"), i + 1 == calendar.component(.weekday, from: now) { return 0 }
        guard let date = Reminder.parse("remind me x \(d)", now: now, calendar: calendar)?.date else { return nil }
        let n = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day
        return n.flatMap { (0...730).contains($0) ? $0 : nil }
    }

    /// "lunch with Sam on Friday at 1 for 2 hours". Nil without a day or a time.
    static func event(_ raw: String, _ now: Date, _ calendar: Calendar) -> (Reminder, Double)? {
        var t = raw, seconds: Double?
        for lead in ["an ", "a ", "the "] where t.lowercased().hasPrefix(lead) { t = String(t.dropFirst(lead.count)); break }
        var until: String?
        let clock = "([0-9]{1,2}(?:[:.][0-9]{2})?(?: ?[ap]\\.?m\\.?)?)"
        if let g = Interpreter.groups("(.*?) from \(clock) (?:to|until|till) \(clock)(.*)", t) {
            // "from 3 to 4 pm" says the afternoon only once.
            let half = Interpreter.groups(".*?([ap]\\.?m\\.?)", g[3])?[1] ?? ""
            let from = half.isEmpty || g[2].lowercased().contains("m") ? g[2] : g[2] + " " + half
            until = g[3]
            t = g[1] + g[4] + " at " + from
        } else if let g = Interpreter.groups("(.*?) for (\(Span.pattern))( .*)?", t), let s = Span.parse(g[2]) {
            seconds = s
            t = g[1] + (g.last ?? "")
        }
        func read(_ s: String) -> Reminder? {
            if let r = Reminder.parse("remind me to \(s)", now: now, calendar: calendar), let d = r.date, !r.hasTime || calendar.isDateInDay(d, saidIn: s) { return r }
            // "Friday at 1", without the "on"
            let fixed = s.replacingOccurrences(of: "(?i)(?<!on |this |next )\\b(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\\b", with: "on $1", options: .regularExpression)
            return Reminder.parse("remind me to \(fixed)", now: now, calendar: calendar).flatMap { $0.date == nil ? nil : $0 }
        }
        guard let r = read(t), let start = r.date else { return nil }
        if let until, r.hasTime, let end = Reminder.parse("remind me to x at \(until)", now: calendar.startOfDay(for: start), calendar: calendar)?.date {
            var s = end.timeIntervalSince(start)
            if s <= 0 { s += 43200 }
            if s <= 0 { s += 43200 }
            seconds = s
        }
        return (r, seconds ?? 3600)
    }

    var title: String {
        switch self {
        case .join: return "Join the next meeting"
        case .next: return "Show the next event"
        case .day(let n): return n == 0 ? "Show what's on today" : n == 1 ? "Show what's on tomorrow" : "Show what's \(CalendarJob.name(n))"
        case .add(let r, _): return "Add \u{201C}\(r.title)\u{201D} to your calendar"
        }
    }
    var detail: String {
        if case .add(let r, let s) = self { return r.when() + (r.hasTime ? ", for \(Span.words(s))" : ", all day") }
        return "Calendar"
    }

    static func name(_ days: Int, now: Date = Date()) -> String {
        guard days > 1, let d = Calendar.current.date(byAdding: .day, value: days, to: now) else { return days == 1 ? "tomorrow" : "today" }
        return days < 7 ? "on " + d.formatted(.dateTime.weekday(.wide)) : "on " + d.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

private extension Calendar {
    /// Whether a day named in a sentence was understood, and not only its time.
    func isDateInDay(_ d: Date, saidIn s: String) -> Bool {
        let low = s.lowercased()
        guard let i = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"].firstIndex(where: { low.contains($0) }) else { return true }
        return component(.weekday, from: d) == i + 1 || low.contains("tomorrow") || low.contains("today")
    }
}

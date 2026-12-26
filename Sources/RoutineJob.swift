import Foundation

/// Things done by themselves, set up by talking: "every weekday at 9 open Mail".
enum RoutineJob: Hashable {
    case add(command: String, hour: Int, minute: Int, days: Set<Int>), remove(String)

    private static let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    static func parse(_ text: String, _ i: Interpreter) -> RoutineJob? {
        if let g = Interpreter.groups("(?:delete|remove|cancel|stop|forget) (?:the |my )?(?:daily |weekly )?routine (?:to |for |that |called )?(.+)|(?:delete|remove|cancel|stop|forget) (?:the |my )?(.+) routine", text) { return .remove(g[1] + g[2]) }
        let day = "(?:sun|mon|tues|wednes|thurs|fri|satur)days?"
        let when = "((?:every ?|each )(?:single )?(?:day|morning|afternoon|evening|night|weekdays?|working day|weekends?|\(day)(?:(?:,? and |, | )(?:every )?\(day))*)|daily|on (?:weekdays|weekends)|on (?:sun|mon|tues|wednes|thurs|fri|satur)days(?:(?:,? and |, | )(?:sun|mon|tues|wednes|thurs|fri|satur)days)*)"
        let clock = "(?: at)? ((?:[0-9]{1,2}(?:[:. ][0-9]{2})?|noon|midday|midnight|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)(?: o'?clock)?(?: ?[ap]\\.?m\\.?)?(?: in the (?:morning|afternoon|evening))?)"
        let text = text.replacingOccurrences(of: "\u{2019}", with: "'")
        var said = "", at = "", work = ""
        if let g = Interpreter.groups("\(when)\(clock),? (?:please )?(.+)", text) { (said, at, work) = (g[1], g[2], g[3]) }
        else if let g = Interpreter.groups("at\(clock) \(when),? (?:please )?(.+)", text) { (said, at, work) = (g[2], g[1], g[3]) }
        else if let g = Interpreter.groups("(.+?),? \(when)\(clock)", text) { (said, at, work) = (g[2], g[3], g[1]) }
        else if let g = Interpreter.groups("(.+?),? at\(clock) \(when)", text) { (said, at, work) = (g[3], g[2], g[1]) }
        else if let g = Interpreter.groups("(every ?(?:day|morning|afternoon|evening|night)),? (.+)", text) { (said, work) = (g[1], g[2]) }
        else { return nil }
        let low = said.lowercased()
        let late = low.contains("evening") || low.contains("night") || low.contains("afternoon")
        let time: (Int, Int)
        if at.isEmpty {
            // Without a time only the parts of a day are clear enough.
            guard let h = [("morning", 8), ("afternoon", 14), ("evening", 18), ("night", 21)].first(where: { low.contains($0.0) })?.1 else { return nil }
            time = (h, 0)
        } else {
            guard var t = TimerRequest.time(at, morning: low.contains("morning")) else { return nil }
            // "at 9" is in the morning, "at 5" in the afternoon.
            if t.0 >= 24 { let h = t.0 - 24; t.0 = late || h < 7 ? h + 12 : h }
            time = t
        }
        var days: Set<Int> = []
        if low.contains("weekday") || low.contains("working day") { days = [2, 3, 4, 5, 6] } else if low.contains("weekend") { days = [1, 7] } else {
            for (n, d) in names.enumerated() where low.contains(d) { days.insert(n + 1) }
            if days.isEmpty { days = Set(1...7) }
        }
        // "remind me to drink" said out loud at that time, instead of one more line in Reminders.
        if let g = Interpreter.groups("remind me (?:to |that |about )?(.+)", work) { work = "say " + g[1] }
        guard work.count <= 200, let actions = i.parse(work), !actions.isEmpty, !actions.contains(where: {
            switch $0 {
            case .notFound, .tool(.remind), .tool(.ability(.routine)), .tool(.ability(.teach)), .tool(.ability(.ask)), .tool(.ability(.about)): return true
            default: return false
            }
        }) else { return nil }
        return .add(command: Interpreter.clean(work), hour: time.0, minute: time.1, days: days)
    }

    static func when(_ days: Set<Int>) -> String {
        if days.count == 7 { return "every day" }
        if days == [2, 3, 4, 5, 6] { return "every weekday" }
        if days == [1, 7] { return "every weekend" }
        return "every " + days.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.map { names[$0 - 1].capitalized }.joined(separator: " and ")
    }

    var title: String {
        switch self {
        case .add(let c, let h, let m, let d): return "\(c.prefix(1).uppercased() + c.dropFirst()), \(RoutineJob.when(d)) at \(Routine(hour: h, minute: m).time)"
        case .remove(let w): return "Delete the routine \u{201C}\(w)\u{201D}"
        }
    }
}

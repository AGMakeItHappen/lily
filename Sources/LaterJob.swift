import Foundation

enum LaterJob: Hashable {
    case add(String, Double), cancel(String), list
    /// Again and again. Something to say has no command.
    case every(Double, command: String, says: String)
    /// Ends what repeats, and leaves what waits for its time alone.
    case stop(String)

    static let eyes = "Look at something far away for twenty seconds", rest = "Time for a short break"

    /// "every 20 minutes remind me to look away"
    static func repeated(_ text: String, _ i: Interpreter) -> LaterJob? {
        if Interpreter.groups("(?:start |turn on )?(?:my )?eye breaks?(?: on)?|(?:remind me to )?(?:rest|look after|take care of) my eyes", text) != nil { return .every(1200, command: "", says: eyes) }
        if Interpreter.groups("(?:start |turn on )?(?:taking )?(?:regular )?breaks(?: on)?|(?:remind me to |make me )?take (?:regular )?breaks", text) != nil { return .every(3000, command: "", says: rest) }
        if let g = Interpreter.groups("(?:stop|cancel|turn off|end) (?:the |my |all )?(?:eye |regular )?(?:breaks?|nudges)(?: reminders?)?|stop reminding me(?: (?:to|about) (.+))?|(?:stop|cancel) (?:the |all )?repeating(?: (.+))?", text) { return .stop(g.dropFirst().joined()) }
        let span = "every (\(Span.pattern)|minute|hour|half hour|half an hour)"
        guard let g = Interpreter.groups("\(span),? (?:please )?(.+)|(.+?),? \(span)", text) else { return nil }
        var time = (g[1] + g[4]).lowercased(), work = Interpreter.clean(g[2] + g[3])
        if ["minute", "hour"].contains(time) { time = "1 " + time } else if time.hasPrefix("half") { time = "30 minutes" }
        guard let s = Span.parse(time), (60...43200).contains(s) else { return nil }
        if let r = Interpreter.groups("(?:remind|tell|nudge) me (?:to|that|about) (.+)|say (.+)", work) {
            work = r[1] + r[2]
            return .every(s, command: "", says: work.prefix(1).uppercased() + work.dropFirst())
        }
        guard !["click", "press", "tap", "type"].contains(work.split(separator: " ").first?.lowercased() ?? ""), case .add(let c, _)? = plan(work, s, i) else { return nil }
        return .every(s, command: c, says: "")
    }

    static func parse(_ text: String, _ i: Interpreter, now: Date = Date()) -> LaterJob? {
        if Interpreter.groups("(?:what(?:'s| is| do you have) |show (?:me )?(?:what(?:'s| is) )?)planned|planned commands", text) != nil { return .list }
        if let g = Interpreter.groups("(?:cancel|stop|forget) (?:what(?:'s| is) |everything |all |the )?planned(?: commands?)?(?: (.+))?", text) { return .cancel(g[1]) }
        let span = "(\(Span.pattern))"
        // "at 5 pm close Mail": the next time the clock says so.
        let clock = "((?:[0-9]{1,2}(?:[:. ][0-9]{2})?|noon|midday|midnight|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)(?: o'?clock)?(?: ?[ap]\\.?m\\.?)?(?: (?:in the (?:morning|afternoon|evening)|tonight))?)"
        if let g = Interpreter.groups("at \(clock),? (?:please )?(.+)|(.+?),? at \(clock)", text), let t = TimerRequest.time(g[1] + g[4], morning: false) {
            let c = Calendar.current
            // Without am or pm, whichever comes first.
            let next = (t.0 >= 24 ? [t.0 - 24, t.0 - 12] : [t.0]).compactMap { c.nextDate(after: now, matching: DateComponents(hour: $0, minute: t.1, second: 0), matchingPolicy: .nextTime) }.min()
            if let next { return plan(Interpreter.clean(g[2] + g[3]), next.timeIntervalSince(now).rounded(), i) }
        }
        guard let g = Interpreter.groups("in \(span)(?: from now)?,? (?:please )?(.+)|(.+) in \(span)(?: from now)?|(.+) after \(span)|(?:after|wait) \(span),? (?:and |then )*(.+)", text) else { return nil }
        let time = g[1] + g[4] + g[6] + g[7], work = Interpreter.clean(g[2] + g[3] + g[5] + g[8])
        guard let s = Span.parse(time) else { return nil }
        return plan(work, s, i)
    }

    private static func plan(_ work: String, _ s: Double, _ i: Interpreter) -> LaterJob? {
        guard (5...86400).contains(s), !work.isEmpty, let actions = i.parse(work) else { return nil }
        return fits(actions) ? .add(work, s) : nil
    }

    /// Whether these can be done with nobody watching.
    static func fits(_ actions: [Action]) -> Bool {
        // Typing and clicking would land in whatever is in front by then, and a question would find nobody there.
        return !actions.isEmpty && !actions.contains { a in
            switch a {
            case .notFound, .closeAll, .forceQuit, .quitSelf, .tool(.remind), .tool(.translate), .findFiles, .openURL, .tool(.define): return true
            case .tool(.ability(let b)):
                switch b { case .mac(let m): return m.asks; case .speak, .clock, .weather, .song, .music, .shortcut, .layout, .place: break; default: return true }
            default: break
            }
            return a.isPowerful
        }
    }

    var title: String {
        switch self {
        case .add(let c, let s): return "\(c.prefix(1).uppercased() + c.dropFirst()) in \(Span.words(s))"
        case .every(let s, let c, let t): return "Every \(Span.words(s)): \(t.isEmpty ? c : "\u{201C}\(t)\u{201D}")"
        case .stop(let c): return c.isEmpty ? "Stop everything that repeats" : "Stop repeating \u{201C}\(c)\u{201D}"
        case .cancel(let c): return c.isEmpty ? "Cancel what is planned" : "Cancel \u{201C}\(c)\u{201D}"
        case .list: return "Show what is planned"
        }
    }
}

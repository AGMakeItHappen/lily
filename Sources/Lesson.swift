import Foundation

/// A few things to try, one after the other. Each one really happens, and the next follows once it worked.
struct Lesson: Hashable {
    enum Job: Hashable { case start, skip, stop }
    struct Step { let say: String, why: String, fits: (Action) -> Bool }

    static let steps: [Step] = [
        Step(say: "what time is it", why: "questions get an answer") { $0 == .tool(.tellTime) },
        Step(say: "turn it up a bit", why: "your own words are fine") { if case .system(.changeVolume) = $0 { return true }; return false },
        Step(say: "that's not what I meant", why: "it puts the last thing back") { $0 == .tool(.ability(.takeBack)) },
        Step(say: "open Calculator", why: "it works with any app") { if case .openApp = $0 { return true }; return false },
        Step(say: "switch back", why: "to where you were") { $0 == .tool(.ability(.lastApp)) },
        Step(say: "set a 5 minute tea timer", why: "timers can have names") { if case .tool(.ability(.timer(.start))) = $0 { return true }; return false },
        Step(say: "cancel all timers", why: "so no tea is needed") { $0 == .tool(.ability(.timer(.stopAll))) },
    ]
    static let end = "That was the last one. Ask \u{201C}what can I say\u{201D} whenever you want more ideas."

    /// Nil when no lesson is going on.
    private(set) var at: Int?

    private var line: String {
        guard let at else { return "" }
        let s = Self.steps[at]
        return "Try \u{201C}\(s.say)\u{201D}: \(s.why)"
    }

    mutating func `do`(_ job: Job) -> String? {
        switch job {
        case .start: at = 0; return "\(Self.steps.count) things to try. \(line)"
        case .skip: return at == nil ? nil : next()
        case .stop: defer { at = nil }; return at == nil ? nil : "Lesson over"
        }
    }

    /// What to say after something ran. Anything that isn't part of the lesson leaves it where it is.
    mutating func ran(_ actions: [Action]) -> String? {
        guard let at, actions.contains(where: Self.steps[at].fits) else { return nil }
        return next()
    }

    private mutating func next() -> String {
        guard let now = at, now + 1 < Self.steps.count else { at = nil; return Self.end }
        at = now + 1
        return line
    }

    static func parse(_ t: String) -> Job? {
        func said(_ p: String) -> Bool { Interpreter.groups(p, t) != nil }
        if said("(?:teach me|show me)(?: how (?:to use you|you work|this works))?|(?:start |open |give me |show me |begin |do )?(?:the |a |your )?(?:lesson|tutorial|tour|practice)|practi[cs]e(?: with me)?|let's practi[cs]e|how do(?:es)? (?:you|this) work") { return .start }
        if said("(?:skip|next)(?: this| the| that)? (?:step|lesson|part)") { return .skip }
        if said("(?:stop|end|quit|leave|cancel|finish|exit) (?:the |this )?(?:lesson|tutorial|tour|practi[cs]e|practicing)") { return .stop }
        return nil
    }
}

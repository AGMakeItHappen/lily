import Foundation

/// Typing something that isn't said word for word: the date, the time, or something Lily was asked to remember.
enum InsertJob: Hashable {
    case date, time, both, mine(String)

    static func parse(_ raw: String) -> InsertJob? {
        let text = raw.replacingOccurrences(of: "\u{2019}", with: "'"), verb = "(?:type|insert|write|enter|put in|add|paste|fill in)(?: in)?"
        func said(_ p: String) -> Bool { Interpreter.groups(p, text) != nil }
        if said("\(verb) (?:the |today's |a )?(?:current )?(?:date and (?:the )?time|time and (?:the )?date|date ?time|time ?stamp)(?: here)?") { return .both }
        if said("\(verb) (?:the |today's )(?:current )?date(?: here)?|\(verb) (?:the )?current date(?: here)?") { return .date }
        if said("\(verb) (?:the )(?:current )?time(?: here)?") { return .time }
        // Short, so that "type my dog is called Rex" stays what it says.
        if let g = Interpreter.groups("(?:type|insert|enter|fill in|put in)(?: in)? (my [a-z'-]+(?: [a-z'-]+){0,2})(?: here)?", text), Interpreter.groups(".* (?:is|are|was|were|has|had|and|i|to|with|in|on|at|about|for|of) .*|.* (?:is|are|was|were|i|to)", g[1]) == nil { return .mine(g[1].lowercased()) }
        return nil
    }

    var title: String {
        switch self {
        case .date: return "Type today's date"
        case .time: return "Type the time"
        case .both: return "Type the date and the time"
        case .mine(let w): return "Type \(w)"
        }
    }

    func text(_ now: Date, facts: [String]) -> String? {
        switch self {
        case .date: return now.formatted(date: .long, time: .omitted)
        case .time: return now.formatted(date: .omitted, time: .shortened)
        case .both: return now.formatted(date: .long, time: .shortened)
        case .mine(let w): return InsertJob.value(of: w, in: facts)
        }
    }

    /// What "my email is sam@example.com" says that my email is.
    static func value(of thing: String, in facts: [String]) -> String? {
        var shorter = thing.replacingOccurrences(of: " address", with: "").replacingOccurrences(of: " number", with: "")
        if !shorter.contains(" ") { shorter = thing }
        for wanted in [thing, shorter, shorter + " address", shorter + " number"] {
            for f in facts.reversed() {
                let t = f.replacingOccurrences(of: "\u{2019}", with: "'")
                guard let r = t.range(of: wanted, options: [.caseInsensitive, .anchored]) else { continue }
                let rest = t[r.upperBound...]
                for join in [" is ", " are ", ": "] where rest.hasPrefix(join) { return String(rest.dropFirst(join.count)).trimmingCharacters(in: .whitespaces) }
            }
        }
        return nil
    }
}

/// Questions about Lily itself, and about switches of the Mac.
enum SelfJob: Hashable {
    case recording, privacy, maker, version, languages, dark, volume, wake

    static func parse(_ raw: String) -> SelfJob? {
        let text = raw.replacingOccurrences(of: "\u{2019}", with: "'")
        func said(_ p: String) -> Bool { Interpreter.groups(p, text) != nil }
        if said("(?:are you|do you) (?:recording|record|always listening|spying on|listening to everything|save|saving|keep|keeping)(?: me| my voice| what i say| everything i say| recordings| on me)*(?: right now)?|where does my voice go|who (?:can )?hears? (?:me|what i say)") { return .recording }
        if said("(?:is|are) (?:my (?:data|information|voice)|this|it|you|what i say) (?:private|safe|secure)|what (?:data|information) do you (?:send|collect|share|keep)|do you (?:send|share|sell|collect) (?:my |any )?(?:data|information|anything)(?: .+)?|(?:tell me about )?(?:your )?privacy") { return .privacy }
        if said("who (?:made|built|created|wrote|programmed) you|where (?:do|did) you come from|are you (?:siri|a robot|human|an ai|a person|open source)") { return .maker }
        if said("(?:what|which) version (?:are you|of lily (?:is this|do i have|am i on|am i using))|what(?:'s| is) your version(?: number)?|your version") { return .version }
        if said("(?:what|which) languages (?:do|can) you (?:speak|understand|know)|do you (?:speak|understand) (?:any )?(?:other languages|[a-z]+)") { return .languages }
        if said("is (?:dark|light) mode on|am i (?:in|using) (?:dark|light) mode") { return .dark }
        if said("(?:what(?:'s| is) (?:the |my )?(?:volume|sound level)(?: at| level| set to)?|how loud is (?:it|the sound|the volume|my mac)|is (?:the |my )?(?:sound|volume|mac|speaker) (?:on|off|muted|on mute))") { return .volume }
        if said("(?:what (?:do|should) i call you|what name do you listen to|what(?:'s| is) (?:the|your) wake word)") { return .wake }
        return nil
    }

    var title: String {
        switch self {
        case .recording: return "Say what happens to your voice"
        case .privacy: return "Say what leaves this Mac"
        case .maker: return "Say who Lily is"
        case .version: return "Say which version this is"
        case .languages: return "Say which languages work"
        case .dark: return "Check dark mode"
        case .volume: return "Check the volume"
        case .wake: return "Say which name to call"
        }
    }
}

import Foundation

/// The Mac's own reminders.
enum ReminderJob: Hashable {
    case list, done(String)

    static func parse(_ text: String) -> ReminderJob? {
        if Interpreter.groups("(?:(?:what(?:'s| is| are)|show(?: me)?|read(?: me)?|list|check|tell me|open) )?(?:in |on )?(?:all )?(?:of )?(?:my |the )reminders?(?: for today| today| list)?|do i have (?:any |some )?reminders?(?: today)?|what do (?:i|we) (?:have to|need to|still have to) do(?: today)?|what(?:'s| is) due(?: today)?", text) != nil { return .list }
        if let g = Interpreter.groups("(?:mark|tick|check) (?:off )?(?:the |my )?(?:reminder (?:to |for )?)?(.+?) (?:as )?(?:done|off|complete|completed|finished)|(?:complete|finish|tick off|check off) (?:the |my )?reminder (?:to |for |about )?(.+)|(?:the |my )?reminder (?:to |for |about )?(.+) is done", text) { return .done(g[1] + g[2] + g[3]) }
        return nil
    }
}

/// Where sound goes and comes from: "switch to my headphones".
enum SoundJob: Hashable {
    case list, use(String, input: Bool)

    private static let kinds = "(?:speakers?|headphones?|headset|earphones?|earbuds|ear ?pods|air ?pods(?: pro| max)?|(?:mac|macbook|laptop|computer|monitor|display|tv|bluetooth)(?:'s)? (?:speakers?|sound))"

    static func parse(_ text: String) -> SoundJob? {
        if Interpreter.groups("(?:show |list |what are )?(?:my |the )?(?:sound|audio) (?:outputs?|devices)|(?:which|what) (?:speakers?|sound outputs?|audio outputs?|sound devices?)(?: (?:is|are) .+| (?:do|can) i .+)?|where (?:is|does) (?:the|my) (?:sound|audio)(?: playing| going| come(?:s)?(?: from)?| go)?", text) != nil { return .list }
        let the = "(?:the |my |this |a )?"
        if let g = Interpreter.groups("(?:use|switch to|change to|connect(?: to)?) \(the)(.+?) (?:mic|microphone)|(?:switch|change|set) \(the)(?:mic|microphone|(?:sound|audio) input|input) to \(the)(.+)", text) { return .use(g[1] + g[2], input: true) }
        if let g = Interpreter.groups("(?:switch|change|set|move|send|put|route) \(the)(?:sound|audio|music|(?:sound |audio )?output|speakers?) (?:over )?(?:to|onto|on) \(the)(.+)|(?:play|put) (?:the |my |all )?(?:sound|audio|music|everything|this|it) (?:through|on|over|from|out of|with) \(the)(\(kinds))|use \(the)(.+?) (?:for (?:the )?(?:sound|audio|music)|as (?:the |my )?(?:speakers?|output))|(?:use|switch(?: over)? to|change to|connect(?: to)?|go to) \(the)(\(kinds))", text) {
            let name = g[1] + g[2] + g[3] + g[4]
            return Interpreter.groups("[0-9]+(?: ?%| percent)?|max|full|half|zero", name) == nil ? .use(name, input: false) : nil
        }
        return nil
    }

    struct Device: Equatable { var name: String; var builtIn = false; var bluetooth = false }

    /// Which one was meant. "Headphones" and "speakers" are looked up by what kind of thing it is.
    static func match(_ wanted: String, _ all: [Device]) -> Int? {
        let w = Interpreter.squash(wanted)
        guard !w.isEmpty else { return nil }
        if let i = all.firstIndex(where: { Interpreter.squash($0.name) == w }) ?? all.firstIndex(where: { Interpreter.squash($0.name).contains(w) }) { if !w.hasPrefix("speaker") { return i } }
        func has(_ d: Device, _ words: [String]) -> Bool { words.contains { Interpreter.squash(d.name).contains($0) } }
        let ears = ["airpod", "headphone", "headset", "earphone", "earpod", "buds", "beats", "pods"]
        switch true {
        case w.hasPrefix("headphone"), w.hasPrefix("headset"), w.hasPrefix("ear"): return all.firstIndex { has($0, ears) } ?? all.firstIndex { $0.bluetooth }
        case w.hasPrefix("speaker"), w.hasPrefix("mac"), w.hasPrefix("laptop"), w.hasPrefix("computer"):
            return all.firstIndex { $0.builtIn && !has($0, ears) } ?? all.firstIndex { has($0, ["speaker"]) }
        case w.hasPrefix("bluetooth"): return all.firstIndex { $0.bluetooth }
        case w.hasPrefix("monitor"), w.hasPrefix("display"), w.hasPrefix("tv"): return all.firstIndex { has($0, ["display", "monitor", "tv", "lg", "dell", "samsung", "hdmi", "benq", "asus", "acer", "philips"]) && !$0.builtIn && !$0.bluetooth }
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .list: return "Show where sound can play"
        case .use(let n, let input): return input ? "Use the microphone of \u{201C}\(n)\u{201D}" : "Play sound on \u{201C}\(n)\u{201D}"
        }
    }
}

/// Writing to and calling people in Contacts. It gets the message ready; sending stays with the person.
enum PeopleJob: Hashable {
    enum Way: String { case text, email, call, video }
    /// Where the name ends is only known once Contacts has been looked at: "text Anna Maria I'm late".
    case reach(Way, String)

    static func parse(_ text: String) -> PeopleJob? {
        let some = "(?:a |an |the )?(?:new |quick )?"
        let ways: [(Way, String)] = [
            (.video, "(?:face ?time|video ?call|video chat with)|(?:start|make) \(some)(?:face ?time|video call) (?:with|to)"),
            (.text, "(?:text|message|i ?message)|(?:send|write) \(some)(?:text|message|i ?message|sms) to"),
            (.email, "(?:e-?mail|mail)|(?:send|write|start|compose) \(some)(?:e-?mail|mail) to"),
            (.call, "(?:call|phone|ring|dial|give a call to)|make \(some)(?:phone )?call to"),
        ]
        for (way, p) in ways {
            guard let g = Interpreter.groups("(?:\(p)) (.+)", text) else { continue }
            var rest = g[1]
            if rest.lowercased().hasPrefix("my ") {
                // "Write an email to my boss saying..." is for the writing help, which words the whole email.
                if way == .email, Interpreter.groups("(?:send|write|start|compose|draft) .+", text) != nil { return nil }
                rest = String(rest.dropFirst(3))
            }
            let first = rest.lowercased().split(separator: " ").first.map(String.init) ?? ""
            // "Call it a day", "text from the screen", "mail app".
            if ["it", "this", "that", "me", "a", "an", "the", "from", "to", "size", "bigger", "smaller", "app", "larger", "on", "in", "for", "of", "editor", "messages", "emails", "everyone", "off", "back", "someone", "edit", "file", "names"].contains(first) { return nil }
            return .reach(way, rest)
        }
        if let g = Interpreter.groups("(?:send|write) ([\\p{L}'-]+) \(some)(text|message|e-?mail)(?: (?:saying|that says|about|telling (?:him|her|them)) (.+))?", text), !["me", "a", "an", "the", "this", "that", "in", "my"].contains(g[1].lowercased()) {
            return .reach(g[2].lowercased().hasSuffix("mail") ? .email : .text, g[1] + (g[3].isEmpty ? "" : " saying " + g[3]))
        }
        return nil
    }

    /// Every way the words can be cut into a name and a message, the longest name first.
    static func cuts(_ rest: String) -> [(name: String, message: String)] {
        let words = rest.split(separator: " ").map(String.init)
        var out: [(String, String)] = []
        for n in stride(from: min(4, words.count), through: 1, by: -1) {
            let name = words[..<n].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",:.")), message = words[n...].joined(separator: " ")
            out.append((name, Interpreter.groups("(?:and |to )?(?:saying|say|that says|telling (?:him|her|them)|tell (?:him|her|them)|that) (.+)", message)?[1] ?? message))
        }
        return out
    }

    /// Without what sets a link apart, so a message can't change who it goes to.
    static func link(_ way: Way, _ to: String, _ message: String) -> URL? {
        var plain = CharacterSet.alphanumerics; plain.insert(charactersIn: "-._~")
        func safe(_ s: String, _ more: String = "") -> String { s.addingPercentEncoding(withAllowedCharacters: plain.union(CharacterSet(charactersIn: more))) ?? "" }
        let number = to.filter { $0.isASCII && $0.isNumber || $0 == "+" }
        let text = message.contains("://") || message.isEmpty ? message : message.prefix(1).uppercased() + message.dropFirst()
        switch way {
        case .text: return URL(string: "sms:\(to.contains("@") ? safe(to, "@") : number)" + (text.isEmpty ? "" : "&body=\(safe(text))"))
        case .email: return URL(string: "mailto:\(safe(to, "@"))" + (text.isEmpty ? "" : Interpreter.groups("about (.+)", message).map { "?subject=\(safe($0[1].prefix(1).uppercased() + $0[1].dropFirst()))" } ?? "?body=\(safe(text))"))
        case .call: return number.count < 3 ? nil : URL(string: "tel:\(number)")
        case .video: return URL(string: "facetime:\(to.contains("@") ? safe(to, "@") : number)")
        }
    }

    var title: String {
        guard case .reach(let way, let rest) = self else { return "" }
        switch way {
        case .text: return "Write a message: \(rest)"
        case .email: return "Write an email: \(rest)"
        case .call: return "Call \(rest)"
        case .video: return "FaceTime \(rest)"
        }
    }
}

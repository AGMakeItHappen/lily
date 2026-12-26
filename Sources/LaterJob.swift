import Foundation

enum LaterJob: Hashable {
    case add(String, Double), cancel(String), list

    static func parse(_ text: String, _ i: Interpreter) -> LaterJob? {
        if Interpreter.groups("(?:what(?:'s| is| do you have) |show (?:me )?(?:what(?:'s| is) )?)planned|planned commands", text) != nil { return .list }
        if let g = Interpreter.groups("(?:cancel|stop|forget) (?:what(?:'s| is) |everything |all |the )?planned(?: commands?)?(?: (.+))?", text) { return .cancel(g[1]) }
        let span = "(\(Span.pattern))"
        guard let g = Interpreter.groups("in \(span)(?: from now)?,? (?:please )?(.+)|(.+) in \(span)(?: from now)?|(.+) after \(span)|(?:after|wait) \(span),? (?:and |then )*(.+)", text) else { return nil }
        let time = g[1] + g[4] + g[6] + g[7], work = Interpreter.clean(g[2] + g[3] + g[5] + g[8])
        guard let s = Span.parse(time), (5...43200).contains(s), !work.isEmpty, let actions = i.parse(work) else { return nil }
        // Typing and clicking would land in whatever is in front by then, and a question would find nobody there.
        let fits = !actions.isEmpty && !actions.contains { a in
            switch a {
            case .notFound, .closeAll, .forceQuit, .quitSelf, .tool(.remind), .tool(.translate), .findFiles, .openURL, .tool(.define): return true
            case .tool(.ability(let b)):
                switch b { case .mac(let m): return m.asks; case .speak, .clock, .weather, .song, .music, .shortcut, .layout, .place: break; default: return true }
            default: break
            }
            return a.isPowerful
        }
        return fits ? .add(work, s) : nil
    }

    var title: String {
        switch self {
        case .add(let c, let s): return "\(c.prefix(1).uppercased() + c.dropFirst()) in \(Span.words(s))"
        case .cancel(let c): return c.isEmpty ? "Cancel what is planned" : "Cancel \u{201C}\(c)\u{201D}"
        case .list: return "Show what is planned"
        }
    }
}

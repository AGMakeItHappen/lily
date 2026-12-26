import Foundation

/// Something that happens on the Mac, and what Lily does then: "when I open Xcode, close Discord".
struct Trigger: Codable, Hashable {
    enum Event: String, Codable { case opens, closes, wakes, plugged, unplugged, display }
    var event: Event
    /// Only for an app that opens or closes.
    var app: String = ""
    var command: String

    var when: String {
        switch event {
        case .opens: return "When \(app) opens"
        case .closes: return "When \(app) closes"
        case .wakes: return "When the Mac wakes up"
        case .plugged: return "When the charger is plugged in"
        case .unplugged: return "When the charger is unplugged"
        case .display: return "When a screen is connected"
        }
    }
}

enum TriggerJob: Hashable {
    case add(Trigger), remove(String), list

    static func parse(_ raw: String, _ i: Interpreter) -> TriggerJob? {
        let text = raw.replacingOccurrences(of: "\u{2019}", with: "'")
        if Interpreter.groups("(?:show|list|what are)(?: me)? (?:all )?(?:my |the )?(?:automations|triggers)|my (?:automations|triggers)|what (?:do you do|happens) by itself", text) != nil { return .list }
        if let g = Interpreter.groups("(?:delete|remove|stop|cancel|forget) (?:the |my )?(?:automation|trigger)s?(?: (?:for|about|when|with|to) (.+))?", text) { return .remove(g[1]) }
        let lead = "(?:when(?:ever)?|every time|each time|as soon as|if)"
        guard let g = Interpreter.groups("\(lead) (.+)", text) else {
            // "close Discord when I open Xcode"
            guard let h = Interpreter.groups("(.+?),? (?:when(?:ever)?|every time|each time|as soon as) (.+)", text), let (e, app, rest) = event(h[2], i), rest.isEmpty else { return nil }
            return make(e, app, h[1], i)
        }
        guard Interpreter.groups("i say .+", g[1]) == nil, let (e, app, rest) = event(g[1], i), !rest.isEmpty else { return nil }
        return make(e, app, rest, i)
    }

    private static func make(_ e: Trigger.Event, _ app: String, _ work: String, _ i: Interpreter) -> TriggerJob? {
        let work = Interpreter.clean(work.trimmingCharacters(in: CharacterSet(charactersIn: " ,")))
        guard work.count >= 3, work.count <= 200, let actions = i.parse(work), LaterJob.fits(actions) else { return nil }
        // One that opens or closes the app it waits for would run in circles.
        guard !actions.contains(where: { a in
            switch a { case .openApp(let x), .closeApp(let x): return !app.isEmpty && x.name == app; case .tool(.ability(.relaunch)): return true; default: return false }
        }) else { return nil }
        return .add(Trigger(event: e, app: app, command: work))
    }

    /// The event at the start of the words, the app it is about, and what is left after it.
    private static func event(_ t: String, _ i: Interpreter) -> (Trigger.Event, String, String)? {
        let mac = "(?:my |the |this )?(?:mac|macbook|laptop|computer)", power = "(?:the |my )?(?:charger|power|power cable|cable)", end = "(?:,? (?:then )?(.+))?"
        let fixed: [(Trigger.Event, String)] = [
            (.wakes, "(?:\(mac) wakes(?: up)?|i (?:wake(?: up)? \(mac)|open (?:the|my) (?:lid|laptop|macbook)|unlock \(mac)|come back))"),
            (.unplugged, "(?:i (?:unplug|disconnect)(?: (?:\(mac)|\(power)))?|\(power) is (?:unplugged|disconnected)|\(mac) is unplugged)"),
            (.plugged, "(?:i (?:plug in|connect)(?: (?:\(mac)|\(power)))|i plug (?:\(mac)|\(power)|it) in|i plug in|\(power) is (?:plugged in|connected)|\(mac) (?:is plugged in|starts charging|is charging))"),
            (.display, "(?:i (?:connect|plug in) (?:a|an|the|my) (?:external |second |other )?(?:screen|monitor|display)|(?:a|an|the|my) (?:external |second |other )?(?:screen|monitor|display) is (?:connected|plugged in))"),
        ]
        for (e, p) in fixed { if let g = Interpreter.groups(p + end, t) { return (e, "", g[1]) } }
        func app(_ s: String) -> String? { i.matches(s.trimmingCharacters(in: CharacterSet(charactersIn: " ,")), in: i.apps, atLeast: 95).first?.0.name }
        if let g = Interpreter.groups("i (open|launch|start|close|quit|exit) (.+)", t) {
            let e: Trigger.Event = ["open", "launch", "start"].contains(g[1].lowercased()) ? .opens : .closes
            if let a = app(g[2]) { return (e, a, "") }
            if let c = g[2].firstIndex(of: ","), let a = app(String(g[2][..<c])) { return (e, a, String(g[2][g[2].index(after: c)...]).replacingOccurrences(of: #"^ ?then "#, with: "", options: .regularExpression)) }
            // Speech has no comma, so the longest name that fits ends the first part.
            let words = g[2].split(separator: " ").map(String.init)
            for n in stride(from: min(4, words.count - 1), through: 1, by: -1) {
                if let a = app(words[..<n].joined(separator: " ")) { return (e, a, words[(words[n].lowercased() == "then" ? n + 1 : n)...].joined(separator: " ")) }
            }
            return nil
        }
        if let g = Interpreter.groups("(.+?) (opens|starts|launches|closes|quits)" + end, t), let a = app(g[1]) { return (["closes", "quits"].contains(g[2].lowercased()) ? .closes : .opens, a, g[3]) }
        return nil
    }

    var title: String {
        switch self {
        case .add(let t): return "\(t.when): \(t.command)"
        case .remove(let w): return w.isEmpty ? "Delete every automation" : "Delete the automation \u{201C}\(w)\u{201D}"
        case .list: return "Show what happens by itself"
        }
    }

    /// Which ones the words are about.
    static func about(_ words: String, _ all: [Trigger]) -> [Trigger] {
        let key = Interpreter.squash(words.replacingOccurrences(of: "i open ", with: "", options: .caseInsensitive).replacingOccurrences(of: "i close ", with: "", options: .caseInsensitive))
        return key.isEmpty ? all : all.filter { Interpreter.squash($0.app + " " + $0.command).contains(key) || Interpreter.squash($0.when).contains(key) }
    }
}

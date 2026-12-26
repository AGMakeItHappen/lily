import Foundation

/// Changing how Lily looks by talking.
enum LookJob: Hashable {
    case theme(String), color(String, String), list, seasons(Bool)

    static let colors: [String: String] = ["red": "#C93A3A", "blue": "#2F74D0", "light blue": "#5AA9E6", "green": "#3B9E5B", "pink": "#D9568C", "purple": "#8A56C9", "violet": "#7A5CD6", "orange": "#E0782F", "yellow": "#C9A21B", "gold": "#B8902A", "teal": "#1F9A93", "turquoise": "#25A7A7", "brown": "#8A5A3A", "gray": "#6F7682", "grey": "#6F7682", "coral": "#E8705F", "mint": "#3FA98A"]

    static func parse(_ raw: String) -> LookJob? {
        let text = raw.replacingOccurrences(of: "\u{2019}", with: "'")
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        let look = "(?:theme|look|colou?rs?|style|skin)", yours = "(?:your |the |lily's )?"
        if groups("(?:(?:what|which) themes (?:are there|do you have|can i (?:use|pick|choose))|(?:show|list)(?: me)? (?:the |your |all )?themes|themes|change (?:your|the) (?:theme|look))") != nil { return .list }
        if groups("(?:follow|go with|change with) the seasons?|(?:seasonal|seasons) (?:theme|look)|(?:turn on )?seasons? theme") != nil { return .seasons(true) }
        if groups("(?:stop following|don't follow) the seasons?") != nil { return .seasons(false) }
        guard let g = groups("(?:change|set|switch|turn|make) \(yours)\(look) (?:to |into )?(.+?)(?: theme)?|(?:use|pick|choose|try|switch to|change to|go with|put on) (?:the |a |your )?(.+?) (?:theme|look)|(.+?) theme|(?:make|turn|paint) yourself (.+)|(?:be|wear|dress in) (.+)") else { return nil }
        let name = (g[1] + g[2] + g[3] + g[4] + g[5]).lowercased()
        let key = Interpreter.squash(name)
        // "Be quiet" isn't about colors, so the loose ways need a name that is known.
        if let t = Theme.all.first(where: { Interpreter.squash($0.name) == key }) { return .theme(t.id) }
        if g[5].isEmpty, ["dark", "darker", "light", "lighter", "default", "normal", "original", "white", "black"].contains(name) {
            return .theme(["light", "lighter", "white"].contains(name) ? "lily-light" : name == "black" ? "graphite" : "lily")
        }
        if let c = colors[name] { return .color(name, c) }
        return nil
    }

    var title: String {
        switch self {
        case .theme(let id): return "Wear the theme \(Theme.named(id, custom: "").name)"
        case .color(let n, _): return "Turn \(n)"
        case .list: return "Show the themes"
        case .seasons(let on): return on ? "Follow the seasons" : "Keep one theme all year"
        }
    }
}

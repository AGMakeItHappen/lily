import Foundation

/// Runs what you made in Apple's Shortcuts app, which reaches lights, messages and other apps.
enum ShortcutJob: Hashable {
    case run(String, input: String), list

    static func parse(_ text: String) -> ShortcutJob? {
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        if groups("(?:show|list|what are|which are)(?: me)? (?:all )?(?:my |the )?(?:apple )?shortcuts(?: do i have)?|(?:what|which) shortcuts (?:do i have|are there|can you run)|my shortcuts") != nil { return .list }
        if let g = groups("(?:run|start|do|use|trigger|launch|open)? ?(?:the |my |a )?(?:apple )?shortcut (?:called |named )?(.+?)(?: (?:with|on|for) (?:the )?(?:text|input|words?) (.+))?") { return .run(g[1], input: g[2]) }
        if let g = groups("(?:run|start|use|trigger|launch) (?:the |my )?(.+?) shortcut(?: (?:with|on|for) (?:the )?(?:(?:text|input|words?) )?(.+))?"), !["keyboard", "new"].contains(g[1].lowercased()) { return .run(g[1], input: g[2]) }
        return nil
    }

    var title: String {
        switch self {
        case .run(let n, let i): return "Run the shortcut \u{201C}\(n)\u{201D}" + (i.isEmpty ? "" : " with \u{201C}\(i)\u{201D}")
        case .list: return "Show your Apple shortcuts"
        }
    }

    /// The one that is meant. A near miss never runs, because nobody knows what a shortcut does.
    static func pick(_ said: String, _ names: [String]) -> String? {
        let s = Interpreter.squash(said)
        guard !s.isEmpty else { return nil }
        if let n = names.first(where: { Interpreter.squash($0) == s }) { return n }
        let near = names.filter { let n = Interpreter.squash($0); return n.count > 2 && s.count > 2 && (n.hasPrefix(s) || s.hasPrefix(n)) }
        return near.count == 1 ? near[0] : nil
    }
}

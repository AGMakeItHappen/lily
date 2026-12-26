import Foundation

/// Looking after your own commands by voice.
enum OwnJob: Hashable {
    case list, explain(String), rename(String, String)

    static func parse(_ raw: String) -> OwnJob? {
        let text = raw.replacingOccurrences(of: "\u{2019}", with: "'")
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        if groups("(?:show|list|see)(?: me)? (?:all )?my (?:own )?commands|(?:what|which) commands (?:did i|have i|do i) (?:make|made|teach you|taught you|have|create|created|add|added)|what (?:did|have) i (?:teach|taught) you|my (?:own )?commands") != nil { return .list }
        if let g = groups("rename (?:the |my )?command (.+?) (?:to|as|into) (.+)") { return .rename(g[1], g[2]) }
        if let g = groups("(?:what does|explain) (?:the |my )?command (.+?)(?: do| mean)?|what (?:happens|do you do) when i say (.+)") { return .explain(g[1] + g[2]) }
        return nil
    }

    var title: String {
        switch self {
        case .list: return "Show your own commands"
        case .explain(let n): return "Explain what \u{201C}\(n)\u{201D} does"
        case .rename(let a, let b): return "Call the command \u{201C}\(a)\u{201D} \u{201C}\(b)\u{201D}"
        }
    }

    static func find(_ name: String, _ all: [StoredCommand]) -> StoredCommand? {
        let key = Interpreter.squash(name)
        func names(_ c: StoredCommand) -> [String] { ([c.command.name] + c.command.phrases).map { Interpreter.squash($0.replacingOccurrences(of: "{query}", with: "")) } }
        guard !key.isEmpty else { return nil }
        return all.first { names($0).contains(key) } ?? all.first { names($0).contains { $0.hasPrefix(key) } }
    }

    /// "Open app Notes, open website example.com"
    static func words(_ c: Command) -> String {
        c.steps.prefix(6).map { s in
            let v = Teaching.plain(s.value).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            return s.kind == .lily ? v : "\(s.kind.label) \(v.count > 60 ? v.prefix(60) + "\u{2026}" : v)"
        }.joined(separator: ", then ") + (c.steps.count > 6 ? " and \(c.steps.count - 6) more" : "")
    }

    /// The same command under another name. What it answered to before goes, unless the person gave it more words.
    static func renamed(_ c: Command, to new: String) -> Command {
        var out = c
        let name = new.trimmingCharacters(in: CharacterSet(charactersIn: " ,.\"\u{201C}\u{201D}"))
        let old = Interpreter.squash(c.name), hasGap = c.phrases.first?.hasSuffix(" {query}") == true
        out.name = name.prefix(1).uppercased() + name.dropFirst() + (hasGap ? " \u{2026}" : "")
        let phrase = name + (hasGap ? " {query}" : "")
        if let i = out.phrases.firstIndex(where: { Interpreter.squash($0.replacingOccurrences(of: "{query}", with: "")) == old }) ?? out.phrases.indices.first { out.phrases[i] = phrase } else { out.phrases = [phrase] }
        return out
    }
}

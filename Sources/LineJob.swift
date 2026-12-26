import Foundation

/// Tidying the selected lines, and typing words the way programmers write names.
enum LineJob: String, Hashable, CaseIterable {
    case sort, backwards, unique, number, bullets, join, trim, quotes, brackets, sum

    static func parse(_ text: String) -> LineJob? {
        let these = "(?:(?:the |my )?(?:selected |selection|lines?|rows?|items?|list)+|(?:this|these|those|that)(?: (?:lines?|rows?|items?|list|text|words?|numbers|selection))?)"
        func said(_ p: String) -> Bool { Interpreter.groups(p, text) != nil }
        if said("(?:sort|alphabeti[sz]e|order) \(these)(?: (?:alphabetically|a to z|by name|in order|in alphabetical order))?|put \(these) in (?:alphabetical )?order") { return .sort }
        if said("(?:reverse|flip) (?:the order of )?\(these)|sort \(these) (?:backwards|in reverse|z to a)") { return .backwards }
        if said("(?:remove|delete|drop|get rid of) (?:the |all |any )?(?:duplicates?|doubles|repeated)(?: (?:lines|rows|items|ones))?(?: (?:from|in) \(these))?|(?:de-?duplicate|dedupe) \(these)") { return .unique }
        if said("number (?:the lines|the selected lines|these|these (?:lines|rows|items)|the list|this list)|(?:make|turn) \(these)(?: into)? a numbered list") { return .number }
        if said("(?:make|turn) \(these)(?: into)? a (?:bulleted |bullet )?list|(?:add|put) bullets (?:to|on|in front of) \(these)|bullet \(these)") { return .bullets }
        if said("(?:join|merge) \(these)(?: (?:together|into one(?: line)?))?|(?:make|turn|put) \(these)(?: (?:into|on))? one line") { return .join }
        if said("(?:remove|delete) (?:the |all )?(?:empty|blank) lines(?: (?:from|in) \(these))?|(?:trim|clean up) \(these)|(?:remove|delete) (?:the |all )?(?:extra |double )spaces(?: (?:from|in) \(these))?") { return .trim }
        if said("(?:put|wrap) \(these) in(?:to|side)? (?:quotes|quotation marks)|(?:add quotes to|quote) \(these)") { return .quotes }
        if said("(?:put|wrap) \(these) in(?:to|side)? (?:brackets|parenthes[ei]s)") { return .brackets }
        if said("(?:add up|sum(?: up)?|total) (?:\(these)|(?:the |these |those |the selected )numbers)|what(?:'s| is) the (?:sum|total) of (?:\(these)|(?:the |these |those |the selected )numbers)|what do (?:these|those)(?: numbers)? add up to") { return .sum }
        return nil
    }

    var title: String {
        switch self {
        case .sort: return "Sort the selected lines"
        case .backwards: return "Turn the selected lines around"
        case .unique: return "Take repeated lines out of the selection"
        case .number: return "Number the selected lines"
        case .bullets: return "Make the selection a list"
        case .join: return "Join the selected lines"
        case .trim: return "Take empty lines and extra spaces out of the selection"
        case .quotes: return "Put the selection in quotes"
        case .brackets: return "Put the selection in brackets"
        case .sum: return "Add up the selected numbers"
        }
    }

    /// The new text, or nil if there is nothing to do it to.
    func change(_ t: String) -> String? {
        let ends = t.hasSuffix("\n"), lines = (ends ? String(t.dropLast()) : t).components(separatedBy: "\n")
        func back(_ l: [String]) -> String { l.joined(separator: "\n") + (ends ? "\n" : "") }
        func bare(_ l: String) -> String { l.replacingOccurrences(of: "^\\s*(?:[-*\u{2022}]|[0-9]+[.)])\\s+", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        func blank(_ l: String) -> Bool { l.allSatisfy(\.isWhitespace) }
        switch self {
        case .sort: return lines.count < 2 ? nil : back(lines.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        case .backwards: return lines.count < 2 ? nil : back(lines.reversed())
        case .unique:
            var seen = Set<String>()
            return back(lines.filter { blank($0) || seen.insert($0.trimmingCharacters(in: .whitespaces)).inserted })
        case .number:
            var n = 0
            return back(lines.map { l in if blank(l) { return l }; n += 1; return "\(n). \(bare(l))" })
        case .bullets: return back(lines.map { blank($0) ? $0 : "\u{2022} \(bare($0))" })
        case .join: return lines.count < 2 ? nil : back([lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")])
        case .trim:
            return back(lines.filter { !blank($0) }.map { l in
                // What a line starts with may matter, in code for example.
                let lead = l.prefix { $0 == " " || $0 == "\t" }
                return lead + l.dropFirst(lead.count).split(separator: " ").joined(separator: " ")
            })
        case .quotes, .brackets:
            let inner = t.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !inner.isEmpty, let r = t.range(of: inner) else { return nil }
            return t.replacingCharacters(in: r, with: self == .quotes ? "\"\(inner)\"" : "(\(inner))")
        case .sum: return nil
        }
    }

    /// Every number in a text, added up. "1,250.50" is one number.
    static func total(_ t: String) -> (sum: Double, count: Int)? {
        guard let re = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}.,])[-\u{2212}]?[$\u{20AC}\u{A3}]?((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\\.[0-9]+)?|\\.[0-9]+)(?![\\p{L}\\p{N}])") else { return nil }
        let all = t as NSString
        let found = re.matches(in: t, range: NSRange(location: 0, length: all.length)).compactMap { m -> Double? in
            guard let v = Double(all.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: "")) else { return nil }
            return "-\u{2212}".contains(all.substring(with: m.range).prefix(1)) ? -v : v
        }
        return found.isEmpty ? nil : (found.reduce(0, +), found.count)
    }
}

/// "camel case hello world"
enum NameStyle {
    static func parse(_ text: String) -> String? {
        guard let g = Interpreter.groups("(?:type |write )?(camel|pascal|snake|kebab|dash|constant|title|sentence|dot|no)[ -]?case (.+)|(?:type |write )?(all caps|no spaces) (.+)", text) else { return nil }
        let style = (g[1] + g[3]).lowercased(), said = g[2] + g[4]
        if ["this", "that", "it", "the selection"].contains(said.lowercased()) { return nil }
        let words = said.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        guard !words.isEmpty else { return nil }
        func big(_ w: String) -> String { w.prefix(1).uppercased() + w.dropFirst() }
        switch style {
        case "camel": return words[0] + words.dropFirst().map(big).joined()
        case "pascal": return words.map(big).joined()
        case "snake": return words.joined(separator: "_")
        case "kebab", "dash": return words.joined(separator: "-")
        case "constant": return words.joined(separator: "_").uppercased()
        case "dot": return words.joined(separator: ".")
        case "no", "no spaces": return words.joined()
        case "title": return TextTools.change(said, .title)
        case "sentence": return TextTools.change(said, .sentence)
        default: return said.uppercased()
        }
    }
}

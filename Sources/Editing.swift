import Foundation

/// Moving through a text and changing it by voice.
enum EditJob: Hashable {
    enum Unit: String, Hashable { case character, word, line, paragraph }
    enum Edge: Hashable { case start, end }
    enum Spot: Hashable { case select, before, after, remove }

    case move(Unit, Int, forward: Bool)
    case edge(Edge, selecting: Bool)
    case select(Unit, Int, forward: Bool)
    case around(Unit)
    case delete(Unit, Int, forward: Bool)
    case find(String, Spot)
    case replace(String, String)
    /// New words next to some that are there.
    case insert(String, near: String, before: Bool)
    case recase(String, SelectionJob.Case)
    /// From some words to others, or to the end if there are none.
    case span(String, String?, removes: Bool)
    case sentence(last: Bool, removes: Bool)
    case spell(String)
    case letters(String)

    private static let units = "(characters?|letters?|words?|lines?|paragraphs?)"
    private static func unit(_ s: String) -> Unit {
        let l = s.lowercased()
        return l.hasPrefix("w") ? .word : l.hasPrefix("li") ? .line : l.hasPrefix("p") ? .paragraph : .character
    }
    private static func count(_ s: String) -> Int? {
        let l = s.trimmingCharacters(in: .whitespaces).lowercased()
        if l.isEmpty || l == "a" || l == "one" || l == "an" { return 1 }
        return SpokenNumber.parse(l).flatMap { (1...100).contains($0) ? $0 : nil }
    }

    static func parse(_ text: String) -> EditJob? {
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        let number = "((?:[a-z]+[ -])??(?:[a-z]+|[0-9]+) )?"
        if let g = groups("(?:go|move|jump)(?: the cursor)? (left|right|back|backwards?|forwards?|up|down)(?: by)? \(number)\(units)"), let n = count(g[2]) {
            return .move(unit(g[3]), n, forward: ["right", "forward", "forwards", "down"].contains(g[1].lowercased()))
        }
        if let g = groups("(?:go|move|jump)(?: the cursor)? to (?:the )?(start|beginning|front|end) of (?:the |this )?line") { return .edge(g[1].lowercased() == "end" ? .end : .start, selecting: false) }
        if let g = groups("(?:select|highlight) to (?:the )?(start|beginning|end)(?: of (?:the |this )?line)?") { return .edge(g[1].lowercased() == "end" ? .end : .start, selecting: true) }
        if let g = groups("(?:select|highlight) (?:the )?(last|previous|next) \(number)\(units)"), let n = count(g[2]) { return .select(unit(g[3]), n, forward: g[1].lowercased() == "next") }
        if let g = groups("(?:select|highlight) (?:the |this |that |the current |the whole )(word|line|paragraph)") { return .around(unit(g[1])) }
        if let g = groups("(?:delete|erase|remove) (?:the )?(last|previous|next) \(number)\(units)"), let n = count(g[2]) { return .delete(unit(g[3]), n, forward: g[1].lowercased() == "next") }
        if let g = groups("(?:replace|swap)(?: the (?:words?|text))? (.+?) (?:with|by|for)(?: the (?:words?|text))? (.+)|(?:change|correct)(?: the)? words? (.+?) (?:to|into) (.+)") { return .replace(g[1] + g[3], g[2] + g[4]) }
        let these = "(?:the )?(?:(?:words?|text|phrase) )?"
        if let g = groups("(?:select|highlight|delete|erase|remove)(?: everything| all)? from \(these)(.+?) (?:to|until|through|till) (?:(?:the )?(end)(?: of (?:the |this )?(?:text|page|document))?|\(these)(.+))") {
            return .span(g[1], g[2].isEmpty ? g[3] : nil, removes: !["s", "h"].contains(text.prefix(1).lowercased()))
        }
        if let g = groups("(select|highlight|delete|erase|remove) (?:the |this )?(last|previous|current|whole|this)? ?sentence") {
            return .sentence(last: ["last", "previous"].contains(g[2].lowercased()), removes: !["select", "highlight"].contains(g[1].lowercased()))
        }
        if let g = groups("(?:insert|put|add) (?:a |an |the )?(comma|new line|line break|period|full stop|dot|question mark|exclamation mark|exclamation point|colon|semicolon|dash|hyphen) (before|after) \(these)(.+)") {
            let marks = ["comma": ",", "new line": "\n", "line break": "\n", "period": ".", "full stop": ".", "dot": ".", "question mark": "?", "exclamation mark": "!", "exclamation point": "!", "colon": ":", "semicolon": ";", "dash": " -", "hyphen": "-"]
            return .insert(marks[g[1].lowercased()] ?? ",", near: g[3], before: g[2].lowercased() == "before")
        }
        if let g = groups("(?:insert (?:the )?(?:(?:words?|text|phrase) )?|(?:put|add) (?:the )?(?:words?|text|phrase) )(.+?) (before|after|in front of|behind) \(these)(.+)") {
            return .insert(g[1], near: g[3], before: ["before", "in front of"].contains(g[2].lowercased()))
        }
        if let g = groups("(capitali[sz]e|uppercase|upper case|lowercase|lower case|all caps) (?:the )?(?:words?|phrase|name) (.+)|(capitali[sz]e) (?!(?:this|that|it|the|my|all|each|every|everything)\\b)([^ ]+)") {
            let how = (g[1] + g[3]).lowercased()
            return .recase(g[2] + g[4], how.hasPrefix("cap") ? .title : how.hasPrefix("low") ? .lower : .upper)
        }
        if let g = groups("(?:select|highlight)(?: the)? (?:words?|text|phrase) (.+)") { return .find(g[1], .select) }
        if let g = groups("(?:delete|erase|remove)(?: the)? (?:words?|text|phrase) (.+)") { return .find(g[1], .remove) }
        if let g = groups("(?:go|move|jump|put the cursor|insert)(?: to)?(?: right)? (before|after)(?: the)?(?: words?)? (.+)") { return .find(g[2], g[1].lowercased() == "before" ? .before : .after) }
        if let g = groups("spell(?: out)? (.+)") {
            if let s = Speller.word(g[1]) { return .spell(s) }
            if g[1].allSatisfy(\.isLetter) { return .letters(g[1]) }
        }
        if let g = groups("how (?:do (?:you|i|we)|to|is) (?:spell )?([\\p{L}'-]+)(?: spelled| spelt)?"), text.lowercased().contains("spel") { return .letters(g[1]) }
        return nil
    }

    var title: String {
        func some(_ n: Int, _ u: Unit) -> String { n == 1 ? "one \(u.rawValue)" : "\(n) \(u.rawValue)s" }
        switch self {
        case .move(let u, let n, let f): return "Move \(some(n, u)) \(f ? "forward" : "back")"
        case .edge(let e, let s): return (s ? "Select" : "Go") + " to the \(e == .end ? "end" : "start") of the line"
        case .select(let u, let n, let f): return "Select the \(f ? "next" : "last") " + (n == 1 ? u.rawValue : some(n, u))
        case .around(let u): return "Select this \(u.rawValue)"
        case .delete(let u, let n, let f): return "Delete the \(f ? "next" : "last") " + (n == 1 ? u.rawValue : some(n, u))
        case .find(let t, let s): return (s == .select ? "Select" : s == .remove ? "Delete" : s == .before ? "Go before" : "Go after") + " \u{201C}\(t)\u{201D}"
        case .replace(let a, let b): return "Replace \u{201C}\(a)\u{201D} with \u{201C}\(b)\u{201D}"
        case .insert(let t, let n, let b): return "Put " + (t == "\n" ? "a new line" : "\u{201C}\(t.trimmingCharacters(in: .whitespaces))\u{201D}") + " \(b ? "before" : "after") \u{201C}\(n)\u{201D}"
        case .recase(let w, let c): return "Write \u{201C}\(w)\u{201D} \(c == .title ? "with a capital" : c == .lower ? "in lowercase" : "in capitals")"
        case .span(let a, let b, let r): return "\(r ? "Delete" : "Select") from \u{201C}\(a)\u{201D} to " + (b.map { "\u{201C}\($0)\u{201D}" } ?? "the end")
        case .sentence(let l, let r): return "\(r ? "Delete" : "Select") \(l ? "the last" : "this") sentence"
        case .spell(let s): return "Type \u{201C}\(s)\u{201D}"
        case .letters(let w): return "Spell \u{201C}\(w)\u{201D}"
        }
    }

    /// The keys that do it, for all that needs only keys. They are the same in every Mac text field.
    var keys: [(chord: KeyChord, times: Int)] {
        func arrow(_ u: Unit, _ f: Bool, _ more: KeyChord.Modifiers = []) -> KeyChord {
            switch u {
            case .character: return KeyChord(key: f ? .named(124, "Right") : .named(123, "Left"), modifiers: more)
            case .word: return KeyChord(key: f ? .named(124, "Right") : .named(123, "Left"), modifiers: more.union(.option))
            case .line: return KeyChord(key: f ? .named(125, "Down") : .named(126, "Up"), modifiers: more)
            case .paragraph: return KeyChord(key: f ? .named(125, "Down") : .named(126, "Up"), modifiers: more.union(.option))
            }
        }
        func side(_ e: Edge, _ more: KeyChord.Modifiers = []) -> KeyChord { KeyChord(key: e == .end ? .named(124, "Right") : .named(123, "Left"), modifiers: more.union(.command)) }
        let delete = KeyChord(key: .named(51, "Delete")), forward = KeyChord(key: .named(117, "Forward Delete"))
        switch self {
        case .move(let u, let n, let f): return [(arrow(u, f), n)]
        case .edge(let e, let s): return [(side(e, s ? .shift : []), 1)]
        case .select(let u, let n, let f): return [(arrow(u, f, .shift), n)]
        case .around(.word): return [(arrow(.word, false), 1), (arrow(.word, true, .shift), 1)]
        case .around(.paragraph): return [(arrow(.paragraph, false), 1), (arrow(.paragraph, true, .shift), 1)]
        case .around: return [(side(.start), 1), (side(.end, .shift), 1)]
        case .delete(.character, let n, let f): return [(f ? forward : delete, n)]
        case .delete(.word, let n, let f): return [(KeyChord(key: f ? forward.key : delete.key, modifiers: .option), n)]
        case .delete(let u, let n, let f): return [(arrow(u, f, .shift), n), (delete, 1)]
        case .find, .replace, .spell, .letters, .insert, .recase, .span, .sentence: return []
        }
    }
}

/// Letters said one by one.
enum Speller {
    private static let names: [String: String] = {
        var all = ["space": " ", "dash": "-", "hyphen": "-", "minus": "-", "underscore": "_", "dot": ".", "period": ".", "point": ".", "comma": ",", "at": "@", "slash": "/", "plus": "+", "hash": "#", "apostrophe": "'", "colon": ":",
                   "zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9"]
        for w in ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india", "juliet", "kilo", "lima", "mike", "november", "oscar", "papa", "quebec", "romeo", "sierra", "tango", "uniform", "victor", "whiskey", "yankee", "zulu"] { all[w] = String(w.prefix(1)) }
        all["alfa"] = "a"; all["juliett"] = "j"; all["whisky"] = "w"; all["xray"] = "x"; all["x-ray"] = "x"
        // What the recognizer writes for a letter by itself.
        for (w, l) in ["ay": "a", "bee": "b", "be": "b", "see": "c", "sea": "c", "dee": "d", "ee": "e", "ef": "f", "gee": "g", "aitch": "h", "eye": "i", "jay": "j", "kay": "k", "el": "l", "em": "m", "en": "n", "oh": "o", "pea": "p", "cue": "q", "queue": "q", "are": "r", "ess": "s", "tea": "t", "tee": "t", "you": "u", "vee": "v", "ex": "x", "why": "y", "zee": "z", "zed": "z"] { all[w] = l }
        return all
    }()

    /// "c a t", "capital s, a, m", "alpha bravo 7". Nil if it isn't letters, such as one whole word.
    static func word(_ raw: String) -> String? {
        let parts = raw.split { " ,".contains($0) }.map(String.init)
        guard parts.count > 1 else { return nil }
        var out = "", big = false, allBig = false
        for p in parts {
            let l = p.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            if ["capital", "uppercase", "cap"].contains(l) { big = true; continue }
            if l == "caps" { allBig = true; continue }
            // The recognizer runs letters together: "CAT", "c-a-t".
            let piece: String
            if let n = names[l] { piece = n } else if l.count == 1 { piece = l } else if p.count <= 5, p.allSatisfy({ $0.isUppercase || $0.isNumber }) { piece = l } else { return nil }
            out += big || allBig ? piece.uppercased() : piece
            big = false
        }
        return out.isEmpty ? nil : out
    }
}

/// Finds words in a text field.
enum TextFinder {
    /// The last place before the cursor, or else the first one after it. Whole words come first.
    static func range(of words: String, in text: String, cursor: Int) -> NSRange? {
        let all = text as NSString, plain = NSRegularExpression.escapedPattern(for: words.trimmingCharacters(in: .whitespaces)).replacingOccurrences(of: "'", with: "['\u{2019}]")
        guard !plain.isEmpty else { return nil }
        for pattern in ["(?<![\\p{L}\\p{N}])\(plain)(?![\\p{L}\\p{N}])", plain] {
            guard let r = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
            let found = r.matches(in: text, range: NSRange(location: 0, length: all.length)).map(\.range)
            if let best = found.last(where: { NSMaxRange($0) <= cursor }) ?? found.first { return best }
        }
        return nil
    }

    /// What to select, and what goes there instead. Nothing instead means it stays as it is.
    struct Plan: Equatable { var range: NSRange; var new: String? }

    static func plan(_ job: EditJob, in text: String, cursor: Int) -> Plan? {
        let all = text as NSString
        func find(_ w: String) -> NSRange? { range(of: w, in: text, cursor: cursor) }
        switch job {
        case .find(let w, let spot):
            guard let r = find(w) else { return nil }
            switch spot {
            case .select: return Plan(range: r)
            case .remove: return Plan(range: r, new: "")
            case .before: return Plan(range: NSRange(location: r.location, length: 0))
            case .after: return Plan(range: NSRange(location: NSMaxRange(r), length: 0))
            }
        case .replace(let a, let b): return find(a).map { Plan(range: $0, new: like(all.substring(with: $0), b)) }
        case .insert(let t, let near, let before):
            guard let r = find(near) else { return nil }
            // A comma belongs to the word in front of it.
            let mark = !t.contains { $0.isLetter || $0.isNumber }, old = all.substring(with: r)
            return Plan(range: r, new: before ? t + (t == "-" || t == "\n" ? "" : " ") + old : old + (mark ? "" : " ") + t)
        case .recase(let w, let how): return find(w).map { Plan(range: $0, new: TextTools.change(all.substring(with: $0), how)) }
        case .span(let a, let b, let removes):
            guard let from = find(a) else { return nil }
            var end = all.length
            if let b {
                // The end has to come after the start.
                let rest = all.substring(from: NSMaxRange(from))
                guard let to = range(of: b, in: rest, cursor: 0) else { return nil }
                end = NSMaxRange(from) + NSMaxRange(to)
            }
            return Plan(range: NSRange(location: from.location, length: end - from.location), new: removes ? "" : nil)
        case .sentence(let last, let removes):
            var found: [NSRange] = []
            all.enumerateSubstrings(in: NSRange(location: 0, length: all.length), options: [.bySentences, .substringNotRequired]) { _, r, _, _ in found.append(r) }
            // The one the cursor is in, or right behind.
            guard let at = found.lastIndex(where: { $0.location < cursor }) ?? (found.isEmpty ? nil : 0) else { return nil }
            _ = last
            var r = found[at]
            if !removes { while r.length > 0, all.substring(with: NSRange(location: NSMaxRange(r) - 1, length: 1)).allSatisfy(\.isWhitespace) { r.length -= 1 } }
            return r.length > 0 ? Plan(range: r, new: removes ? "" : nil) : nil
        default: return nil
        }
    }

    /// A word that starts big is replaced by one that starts big.
    static func like(_ old: String, _ new: String) -> String {
        guard let o = old.first, let n = new.first, o.isUppercase, n.isLowercase else { return new }
        return old.count > 1 && old == old.uppercased() ? new.uppercased() : String(n).uppercased() + new.dropFirst()
    }
}

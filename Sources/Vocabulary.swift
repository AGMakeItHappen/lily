import Foundation

/// Words the recognizer gets wrong, and what is meant by them.
enum WordJob: Hashable {
    case mean(String, String), learn(String), forget(String), show

    static func parse(_ text: String) -> WordJob? {
        let edges = CharacterSet(charactersIn: " ,.:\"'\u{201C}\u{201D}\u{2018}\u{2019}")
        func tidy(_ s: String) -> String { s.trimmingCharacters(in: edges) }
        if let g = Interpreter.groups("(?:when(?:ever)?|if) (?:you (?:hear|understand|write)|i say)(?: the words?)? (.+?),? (?:then )?(?:i (?:actually |really )?(?:mean|meant|said)|it (?:means|should be)|write)(?: the words?)? (.+)", text) {
            let wrong = tidy(g[1]), right = tidy(g[2])
            return Vocabulary.fits(wrong, right) ? .mean(wrong, right) : nil
        }
        if let g = Interpreter.groups("(?:learn|add|remember) (?:the |a |this )?(?:new )?(?:word|name) (.+)|add (.+) to (?:the |my |your )?(?:vocabulary|dictionary|words)", text) {
            let w = tidy(g[1] + g[2])
            return Vocabulary.fits(w, w) && !w.lowercased().contains(" before ") && !w.lowercased().contains(" after ") ? .learn(w) : nil
        }
        if let g = Interpreter.groups("forget (?:the |my )?(?:word|name) (.+)", text) { return .forget(tidy(g[1])) }
        if Interpreter.groups("(?:show |list |open |what are )?(?:me )?(?:my|your|the) (?:words|vocabulary)|(?:what|which) words (?:do|did) you (?:know|learn)", text) != nil { return .show }
        return nil
    }

    var title: String {
        switch self {
        case .mean(let a, let b): return "Understand \u{201C}\(a)\u{201D} as \u{201C}\(b)\u{201D}"
        case .learn(let w): return "Learn the word \u{201C}\(w)\u{201D}"
        case .forget(let w): return "Forget the word \u{201C}\(w)\u{201D}"
        case .show: return "Show the words I learned"
        }
    }
}

enum Vocabulary {
    static let most = 200

    static func fits(_ wrong: String, _ right: String) -> Bool {
        (2...60).contains(wrong.count) && (1...60).contains(right.count) && wrong.contains(where: \.isLetter) && !right.contains("\n") && !["it", "to", "the", "in", "on", "and", "is", "of", "my", "yes", "no", "stop"].contains(wrong.lowercased())
    }

    /// What was heard, with the known mistakes put right. Goes over it once, so one correction never sets off another.
    static func fix(_ heard: String, _ words: [String: String]) -> String {
        guard !words.isEmpty, !heard.isEmpty else { return heard }
        let known = Dictionary(words.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a })
        let any = known.keys.filter { !$0.isEmpty }.sorted { ($0.count, $0) > ($1.count, $1) }.map(NSRegularExpression.escapedPattern).joined(separator: "|")
        guard !any.isEmpty, let r = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])(?:\(any))(?![\\p{L}\\p{N}])", options: .caseInsensitive) else { return heard }
        let all = heard as NSString
        var out = "", from = 0
        for m in r.matches(in: heard, range: NSRange(location: 0, length: all.length)) {
            let word = all.substring(with: m.range)
            out += all.substring(with: NSRange(location: from, length: m.range.location - from)) + (known[word.lowercased()] ?? word)
            from = NSMaxRange(m.range)
        }
        return out + all.substring(from: from)
    }
}

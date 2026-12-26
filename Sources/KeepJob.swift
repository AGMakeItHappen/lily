import Foundation

/// Things Lily keeps for you: what you tell it to remember, pieces of text and pages.
enum KeepJob: Hashable {
    case fact(String), recall(String), forget(String), facts
    /// The selected text, under a name.
    case snippet(String)
    /// The page in front, under a name. Empty means the name of the site.
    case page(String)

    static let list = "remembered"

    static func parse(_ text: String) -> KeepJob? {
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        if groups("(?:what (?:did|have) i (?:ask|asked|tell|told) you to remember|what do you (?:remember|know about me)|(?:show|list) (?:me )?(?:what you remember|the things you remember|everything you remember))") != nil { return .facts }
        if let g = groups("(?:what do you (?:remember|know) about|what did i (?:tell you|say) about) (.+)") { return .recall(g[1]) }
        if let g = groups("(?:save|keep|store|add) (?:this|that|the selection|the selected text|it)(?: text)? (?:as|to) (?:a |my )?snippets?(?: (?:called|named|as) (.+))?|(?:make|create) a snippet(?: from this| of this)? (?:called|named) (.+)") {
            let n = g[1] + g[2]
            return n.isEmpty ? nil : .snippet(n)
        }
        if let g = groups("(?:save|keep|store|remember|bookmark|add) (?:this|the|that) (?:page|site|website|web page|webpage)(?: (?:as|under|called|named) (?:my )?(.+?)| (?:to|in) my (?:websites|sites|places)(?: as (.+))?)") { return .page(g[1] + g[2]) }
        if let g = groups("(?:please )?(?:remember|don't forget|keep in mind|make a note to remember) (?:that )?(?!(?:to|this|the word|when|it|these|how|what|where)\\b)(.+)"), g[1].split(separator: " ").count > 2 { return .fact(g[1]) }
        if let g = groups("forget (?:that |about |what i (?:said|told you) about )?((?:my|our|where|when|i) .+)") { return .forget(g[1]) }
        // Asked about somebody's own things, the web wouldn't know.
        if let g = groups("(?:what(?:'s| is| are| was| were)|when(?:'s| is| was| are)|where(?:'s| is| are| did(?! i (?:save|download|store))| do)|who(?:'s| is| are)|which .+ (?:is|did|do)) ((?:my|our|i|we) .+)") { return .recall(g[1]) }
        return nil
    }

    /// Kept as plain text, so the things that need a safe don't belong here.
    static func isSecret(_ t: String) -> Bool {
        let low = " " + t.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined() + " "
        return ["password", "passcode", "pass code", "pin", "pin code", "pin number", "credit card", "debit card", "card number", "cvv", "cvc", "security code", "social security", "ssn", "passport", "bank account", "account number", "iban", "recovery key", "recovery phrase", "seed phrase", "api key", "private key"]
            .contains { low.contains(" \($0) ") || low.contains(" \($0)s ") }
    }

    var title: String {
        switch self {
        case .fact(let t): return "Remember: \(t)"
        case .recall(let t): return "What you told me about \u{201C}\(Facts.turned(t))\u{201D}"
        case .forget(let t): return "Forget what you told me about \u{201C}\(Facts.turned(t))\u{201D}"
        case .facts: return "Show what you asked me to remember"
        case .snippet(let n): return "Save the selected text as the snippet \u{201C}\(n)\u{201D}"
        case .page(let n): return n.isEmpty ? "Save this page to your websites" : "Save this page as \u{201C}\(n)\u{201D}"
        }
    }
}

enum Facts {
    private static let small: Set<String> = ["my", "our", "your", "the", "a", "an", "i", "we", "you", "is", "are", "was", "were", "did", "do", "does", "that", "in", "on", "at", "to", "of", "for", "it", "what", "where", "when", "who", "which", "about", "am", "have", "has", "had", "put", "s", "and", "with"]
    private static func words(_ t: String) -> Set<String> {
        Set(t.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "'s", with: "").split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !small.contains($0) }.map { w in
            // "park" for "parked" and "parking"
            for end in ["ing", "ed", "es", "s"] where w.count > end.count + 2 && w.hasSuffix(end) { return String(w.dropLast(end.count)) }
            return w
        })
    }

    /// The facts that hold every word that matters, or else most of them. The newest come first.
    static func find(_ question: String, in facts: [String]) -> [String] {
        let asked = words(question)
        guard !asked.isEmpty else { return [] }
        let scored = facts.reversed().map { ($0, asked.intersection(words($0)).count) }
        let best = scored.map(\.1).max() ?? 0
        guard best * 2 > asked.count || best == asked.count, best > 0 else { return [] }
        return scored.filter { $0.1 == best }.map(\.0)
    }

    /// "my spot is 42" said back: "your spot is 42"
    static func turned(_ t: String) -> String {
        let swap = ["my": "your", "mine": "yours", "i": "you", "i'm": "you're", "me": "you", "am": "are", "our": "your", "we": "you", "i've": "you've", "i'll": "you'll", "myself": "yourself"]
        return t.split(separator: " ", omittingEmptySubsequences: false).map { w in
            let l = w.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            let end = String(l.reversed().prefix { ".,!?".contains($0) }.reversed())
            return swap[String(l.dropLast(end.count))].map { $0 + end } ?? String(w)
        }.joined(separator: " ")
    }
}

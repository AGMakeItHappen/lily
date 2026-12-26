import Foundation

/// What to do with the address of the page in front.
enum LinkJob: Hashable {
    case copy, send(PeopleJob.Way, String), translate(String)

    static func parse(_ raw: String) -> LinkJob? {
        let text = raw.replacingOccurrences(of: "\u{2019}", with: "'")
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        let page = "(?:this |the |this whole )(?:web ?)?(?:page|site|website|article|tab|video|link|address|url)", link = "(?:link|address|url)"
        if groups("(?:copy|get|give me|grab) (?:me )?(?:the |this |that |a )?(?:page's |page |web |site's |tab's )?\(link)(?: (?:of|to|for|from) (?:\(page)|this))?|copy \(page)(?:'s)? \(link)|share \(page)") != nil { return .copy }
        if let g = groups("(?:share|send|text|message) (?:\(page)|the link|a link to \(page)) (?:to|with) (.+)|(?:text|message|send) ([\\p{L}'-]+(?: [\\p{L}'-]+)?) (?:\(page)|the link|a link to \(page))") { return who(g[1] + g[2]).map { .send(.text, $0) } }
        if let g = groups("(?:e-?mail|mail) (?:\(page)|the link|a link to \(page)) to (.+)|(?:e-?mail|mail) ([\\p{L}'-]+(?: [\\p{L}'-]+)?) (?:\(page)|the link|a link to \(page))") { return who(g[1] + g[2]).map { .send(.email, $0) } }
        if let g = groups("translate \(page)(?: (?:in|into|to) ([a-z ]+))?(?: for me)?") { return .translate(g[1].lowercased()) }
        return nil
    }
    private static func who(_ s: String) -> String? {
        let t = s.lowercased().hasPrefix("my ") ? String(s.dropFirst(3)) : s
        return ["me", "myself", "everyone", "the", "this", "trash", "the trash", "bin", "the bin", "printer", "the printer"].contains(t.lowercased()) || t.lowercased().hasPrefix("the ") ? nil : t
    }

    /// Google's page translator, or nil for addresses only this Mac or its network can open.
    static func translator(_ page: URL, into code: String) -> URL? {
        guard let host = page.host, host.contains("."), !host.hasSuffix(".local"), host.contains(where: \.isLetter), var c = URLComponents(string: "https://translate.google.com/translate") else { return nil }
        c.queryItems = [.init(name: "sl", value: "auto"), .init(name: "tl", value: code), .init(name: "u", value: page.absoluteString)]
        // A plus sign in the address would arrive as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }
    static func code(_ found: String) -> String { found.hasPrefix("zh") ? (found.contains("TW") || found.contains("HK") ? "zh-TW" : "zh-CN") : String(found.prefix { $0 != "-" }) }

    var title: String {
        switch self {
        case .copy: return "Copy the address of this page"
        case .send(let w, let n): return "\(w == .email ? "Email" : "Text") this page to \(n)"
        case .translate(let l): return "Translate this page" + (l.isEmpty ? "" : " into \(l.capitalized)")
        }
    }
}

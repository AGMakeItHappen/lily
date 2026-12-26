import Foundation

/// Files by what is in them, what kind they are, or when they were changed: "PDFs about taxes from last week".
struct FindJob: Hashable {
    enum Kind: String { case any = "files", pdf = "PDFs", picture = "pictures", document = "documents", video = "videos", music = "songs", sheet = "spreadsheets", slides = "presentations", folder = "folders" }
    enum When: String { case today, yesterday, week = "this week", month = "this month" }
    var kind = Kind.any
    var about = ""
    var when: When?
    var big = false

    static func parse(_ text: String) -> FindJob? {
        let kinds = "(files?|pdfs?(?: files?)?|pictures?|photos?|images?|documents?|docs?|videos?|movies?|songs?|audio files?|spreadsheets?|presentations?|slides|folders?)"
        let find = "(?:find|show(?: me)?|search(?: for)?|look for|list|get|which|what|where (?:is|are))(?: me)?", the = "(?:(?:all|any|some|every) )?(?:the |my |a |an )?"
        let time = "(?:(?:that |which )?(?:i |were |was )?(?:made|changed|edited|created|saved|worked on|added|taken|took)? ?(?:from |in |on )?(?:the )?(today|yesterday|this week|(?:the )?(?:last|past) week|(?:the )?last (?:7|seven) days|this month|(?:the )?(?:last|past) month))"
        var j = FindJob()
        if Interpreter.groups("\(find)? ?\(the)(?:big|large|huge|biggest|largest)(?:gest)? (?:files|things)(?: .*)?|what(?:'s| is) (?:taking|using|eating)(?: up)?(?: all)?(?: of)?(?: my| the)? (?:space|storage|disk space)", text) != nil { j.big = true; return j }
        if let g = Interpreter.groups("\(find) \(the)\(kinds) (?:about|on|with|containing|that (?:contains?|mentions?|says?|talks? about|has|have)|which (?:contains?|mentions?|says?)|contains?|mentions?|says?|has|have|mentioning|saying)(?: the words?)? (.+?)(?: \(time))?", text) {
            j.kind = kind(g[1]); j.about = tidy(g[2]); j.when = when(g[3])
            // "Show me videos about cats" is for YouTube.
            if [.video, .picture, .music].contains(j.kind), Interpreter.groups("find .+|.+ (?:containing|mention|named).+", text) == nil { return nil }
            return j.about.isEmpty ? nil : j
        }
        if let g = Interpreter.groups("(?:search|look (?:in|through)) \(the)(?:files|documents|mac) for (.+)", text) { j.about = tidy(g[1]); return j }
        if let g = Interpreter.groups("\(find) \(the)\(kinds)(?: (?:did|have) i (?:change|changed|edit|edited|make|made|save|saved|create|created|work on|worked on|add|added|take|taken))? ?\(time)", text), let w = when(g[2]) {
            j.kind = kind(g[1]); j.when = w; return j
        }
        if let g = Interpreter.groups("find \(the)\(kinds)", text), !["files", "file", "folder", "folders"].contains(g[1].lowercased()) { j.kind = kind(g[1]); return j }
        return nil
    }

    private static func tidy(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: " \"\u{201C}\u{201D}'.,?")) }
    private static func when(_ s: String) -> When? {
        let l = s.lowercased()
        return l.isEmpty ? nil : l == "today" ? .today : l == "yesterday" ? .yesterday : l.contains("month") ? .month : .week
    }
    private static func kind(_ s: String) -> Kind {
        let l = s.lowercased()
        for (starts, k) in [("pdf", Kind.pdf), ("pic", .picture), ("photo", .picture), ("ima", .picture), ("doc", .document), ("vid", .video), ("mov", .video), ("song", .music), ("aud", .music), ("spread", .sheet), ("pres", .slides), ("slide", .slides), ("fold", .folder)] where l.hasPrefix(starts) { return k }
        return .any
    }

    /// The question for Spotlight. What was said stays inside its quotes, whatever is in it.
    var query: String {
        var parts: [String] = []
        if !about.isEmpty {
            func safe(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "*", with: "\\*") }
            // Every word has to be there, but not next to each other.
            let words = about.split(separator: " ").map { safe(String($0)) }.filter { !$0.isEmpty }.prefix(8)
            parts.append("(" + words.map { "kMDItemTextContent == \"\($0)*\"cdw" }.joined(separator: " && ") + " || kMDItemDisplayName == \"*\(safe(about))*\"cd)")
        }
        let types: [Kind: [String]] = [.pdf: ["com.adobe.pdf"], .picture: ["public.image"], .video: ["public.movie"], .music: ["public.audio"], .folder: ["public.folder"],
                                       .sheet: ["public.spreadsheet", "public.comma-separated-values-text"], .slides: ["public.presentation"],
                                       .document: ["com.adobe.pdf", "public.text", "public.composite-content", "public.spreadsheet", "public.presentation"]]
        if let t = types[kind] { parts.append("(" + t.map { "kMDItemContentTypeTree == \"\($0)\"" }.joined(separator: " || ") + ")") } else { parts.append("kMDItemContentTypeTree != \"public.folder\"") }
        let changed = "kMDItemFSContentChangeDate"
        switch when {
        case .today: parts.append("\(changed) >= $time.today")
        case .yesterday: parts.append("\(changed) >= $time.yesterday && \(changed) < $time.today")
        case .week: parts.append("\(changed) >= $time.today(-7)")
        case .month: parts.append("\(changed) >= $time.today(-31)")
        case nil: break
        }
        if big { parts.append("kMDItemFSSize > 500000000") }
        return parts.joined(separator: " && ")
    }

    var title: String {
        big ? "Find your biggest files" : "Find \(kind.rawValue)" + (about.isEmpty ? "" : " about \u{201C}\(about)\u{201D}") + (when.map { " from \($0.rawValue)" } ?? "")
    }
}

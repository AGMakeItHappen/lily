import Foundation

/// Steering the video or the song that is playing.
enum VideoJob: Hashable {
    /// Forward, or back below zero.
    case skip(Double), start, part(Int), fullScreen, captions, mute, faster, slower, speed(Double)

    static func parse(_ raw: String) -> VideoJob? {
        let text = raw.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        let it = "(?:the |this |that |my )?(?:video|movie|film|clip|episode|song|track|podcast)", film = "(?:the |this |that )?(?:video|movie|film|clip|episode)"
        let span = "(\(Span.pattern))", inIt = "(?: (?:in|on) \(it))?"
        if let g = groups("(?:skip|jump|go|move|fast[ -]?forward|seek)(?: \(it))?(?: ahead| forwards?| on)?(?: by)? \(span)(?: ahead| forwards?| on)?\(inIt)"), !g[1].isEmpty, !text.hasPrefix("go \(g[1])") || text.contains("forward") || text.contains("ahead") {
            return Span.parse(g[1]).map { .skip($0) }
        }
        if let g = groups("(?:rewind|(?:skip|jump|go|move|seek)(?: \(it))? back(?:wards?)?)(?: \(it))?(?: by)? \(span)\(inIt)|(?:skip|jump|go) \(span) back(?:wards?)?\(inIt)|(?:play|repeat) the last \(span)(?: again)?") {
            return Span.parse(g[1] + g[2] + g[3]).map { .skip(-$0) }
        }
        if groups("(?:skip|jump) (?:ahead|forwards?)(?: a (?:bit|little))?\(inIt)|fast[ -]?forward(?: \(it))?") != nil { return .skip(10) }
        if groups("rewind(?: \(it))?(?: a (?:bit|little))?|(?:skip|jump) back(?:wards?)?(?: a (?:bit|little))?\(inIt)|what did (?:he|she|they) (?:just )?say") != nil { return .skip(-10) }
        if groups("(?:restart|start over|replay) \(it)|(?:start|play) \(it) (?:over|again|from the (?:start|beginning))(?: again)?|(?:go|jump|skip) (?:back )?to the (?:start|beginning) of \(it)") != nil { return .start }
        if let g = groups("(?:go|jump|skip) to (?:the )?(middle|halfway|half|([0-9]{1,2}) ?(?:%|percent))(?: (?:point|mark))?(?: (?:of|in|into) \(it))"), let n = g[2].isEmpty ? 50 : Int(g[2]) { return .part(n) }
        if groups("(?:make|put|play|show) \(film) (?:in )?full[ -]?screen|full[ -]?screen \(film)|(?:exit|leave|end) full[ -]?screen (?:in |of |on )?\(film)") != nil { return .fullScreen }
        if groups("(?:turn |switch )?(?:on |off )?(?:the )?(?:captions?|subtitles?)(?: on| off)?(?: please)?|(?:show|hide) (?:me )?(?:the )?(?:captions?|subtitles?)") != nil { return .captions }
        if groups("(?:un)?mute \(film)") != nil { return .mute }
        if groups("(?:play|make|speed) \(film) (?:faster|up)|speed up \(film)|play(?: it)? faster") != nil { return .faster }
        if groups("(?:play|make) \(film) slower|slow \(film) down|slow down \(film)|play(?: it)? slower") != nil { return .slower }
        let how = "(half|normal|regular|double|triple|([0-9](?:\\.[0-9]{1,2})?) ?(?:x|times))"
        if let g = groups("(?:play|watch)(?: it| \(film))? (?:at|in) \(how)(?: the)?(?: normal)?(?: speed)?") {
            // Older compilers need to be told what these are.
            let known: [String: Double] = ["half": 0.5, "normal": 1, "regular": 1, "double": 2, "triple": 3]
            let v: Double = known[g[1]] ?? Double(g[2]) ?? 0
            return (0.25...4).contains(v) ? .speed(v) : nil
        }
        return nil
    }

    var title: String {
        switch self {
        case .skip(let s): return s < 0 ? "Go back \(Span.words(-s))" : "Skip ahead \(Span.words(s))"
        case .start: return "Play it from the start"
        case .part(let n): return "Go to \(n)% of it"
        case .fullScreen: return "Full screen for the video"
        case .captions: return "Switch the captions"
        case .mute: return "Mute or unmute the video"
        case .faster: return "Play the video faster"
        case .slower: return "Play the video slower"
        case .speed(let v): return "Play the video at \(VideoJob.plain(v)) times the speed"
        }
    }
    static func plain(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }

    enum Site: Hashable { case youtube, netflix
        static func of(_ url: URL) -> Site? {
            let host = url.host?.lowercased() ?? "", path = url.path
            if ["www.youtube.com", "youtube.com"].contains(host), path == "/watch" { return .youtube }
            return ["www.netflix.com", "netflix.com"].contains(host) && path.hasPrefix("/watch/") ? .netflix : nil
        }
    }
    enum Key: Hashable { case letter(Character), shifted(Character), left, right }

    /// The keys the player on that page listens to, or nil if it has none for this.
    func keys(_ site: Site) -> [Key]? {
        switch (self, site) {
        case (.skip(let s), _):
            let step = site == .youtube ? 5.0 : 10, n = max(1, Int((min(abs(s), 600) / step).rounded())), ahead = s > 0
            if site == .netflix { return Array(repeating: ahead ? .right : .left, count: n) }
            return Array(repeating: .letter(ahead ? "l" : "j"), count: n / 2) + (n % 2 == 1 ? [ahead ? .right : .left] : [])
        case (.fullScreen, _): return [.letter("f")]
        case (.mute, _): return [.letter("m")]
        case (.start, .youtube): return [.letter("0")]
        case (.part(let n), .youtube): return [.letter(Character(String(min(n / 10, 9))))]
        case (.captions, .youtube): return [.letter("c")]
        case (.faster, .youtube): return [.shifted(".")]
        case (.slower, .youtube): return [.shifted(",")]
        case (.speed(let v), .youtube):
            // All the way down first, because the page doesn't say how fast it plays now. The steps are a quarter each, from a quarter to two.
            guard v <= 2, (v * 4).truncatingRemainder(dividingBy: 1) == 0 else { return nil }
            return Array(repeating: .shifted(","), count: 7) + Array(repeating: .shifted("."), count: Int(v * 4) - 1)
        default: return nil
        }
    }

    /// The same for QuickTime Player, which takes orders in words.
    var quickTime: String? {
        switch self {
        case .skip(let s): return "set t to (current time of d) + (\(Int(s)))\nif t < 0 then set t to 0\nif t > (duration of d) then set t to duration of d\nset current time of d to t"
        case .start: return "set current time of d to 0\nplay d"
        case .part(let n): return "set current time of d to (duration of d) * \(n) / 100"
        case .fullScreen: return "set presenting of d to not (presenting of d)"
        case .mute: return "set muted of d to not (muted of d)"
        case .faster: return "set rate of d to (rate of d) + 0.25"
        case .slower: return "if (rate of d) > 0.5 then set rate of d to (rate of d) - 0.25"
        case .speed(let v): return "set rate of d to \(v)"
        case .captions: return nil
        }
    }

    /// And for Spotify and Music, where only the place in the song can change.
    var player: String? {
        switch self {
        case .skip(let s): return "set t to (player position) + (\(Int(s)))\nif t < 0 then set t to 0\nset player position to t"
        case .start: return "set player position to 0"
        default: return nil
        }
    }
}

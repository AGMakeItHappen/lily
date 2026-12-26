import Foundation

/// How the Mac is doing.
enum CheckJob: Hashable {
    case storage, busy(memory: Bool), address, uptime

    static func parse(_ text: String) -> CheckJob? {
        func said(_ p: String) -> Bool { Interpreter.groups(p, text) != nil }
        let mac = "(?: (?:on|of) (?:my |this |the )?(?:mac|macbook|computer|laptop|disk|drive))?", space = "(?:storage|disk space|free space|hard drive space|space)"
        if said("how much (?:free )?\(space)(?: is| do i have)?(?: left| free| available| remaining)*\(mac)|(?:check |show |what(?:'s| is) )(?:my |the |how much )?(?:free )?(?:storage|disk space|free space)(?: left)?\(mac)|(?:storage|disk space)(?: left)?|(?:is|am) (?:my (?:disk|drive|mac)|i) (?:full|nearly full|running out of space)") { return .storage }
        if let g = Interpreter.groups("(?:what(?:'s| is)|which apps? (?:is|are)|what apps? (?:is|are)|who(?:'s| is)) (?:using|eating|hogging|taking|slowing)(?: up| down)?(?: all| most of| so much| the most)?(?: of)?(?: (?:my|the|this))? (cpu|processor|power|memory|ram|mac|computer|laptop)|why is (?:my |this |the )?(mac|computer|laptop|fan)(?: so| being| running)* (?:slow|hot|loud|on)|(?:show )?(?:the )?(?:top|busiest|heaviest) (?:apps|processes)(?: by (cpu|memory|ram))?", text) {
            return .busy(memory: ["memory", "ram"].contains((g[1] + g[3]).lowercased()))
        }
        if said("(?:what(?:'s| is) |show |check )?(?:my |the |this mac's )?(?:local )?ip(?: address)?") { return .address }
        if said("(?:how long (?:has|have) (?:my |this |the )?(?:mac|computer|laptop) been (?:on|running|up|awake)|(?:what(?:'s| is) (?:my |the )?)?uptime|when did i (?:last )?restart(?: (?:my |this |the )?(?:mac|computer|laptop))?(?: last)?)") { return .uptime }
        return nil
    }

    var title: String {
        switch self {
        case .storage: return "See how much space is left"
        case .busy(let m): return m ? "See what uses the most memory" : "See what keeps the Mac busy"
        case .address: return "Show this Mac's address on the network"
        case .uptime: return "See how long the Mac has been on"
        }
    }

    /// The heaviest programs in what `ps` printed. An app's helpers count as the app.
    static func heaviest(_ ps: String, memory: Bool, count: Int = 3) -> [(name: String, amount: Double)] {
        var sums: [String: Double] = [:]
        for line in ps.split(separator: "\n") {
            let p = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard p.count == 3, let cpu = Double(p[0].replacingOccurrences(of: ",", with: ".")), let kb = Double(p[1]) else { continue }
            var name = p[2].trimmingCharacters(in: .whitespaces)
            if let r = name.range(of: " Helper") { name = String(name[..<r.lowerBound]) }
            if name.hasPrefix("com.apple.WebKit") { name = "Web pages" }
            if name == "plugin-container" || name == "firefox" { name = "Firefox" }
            sums[name, default: 0] += memory ? kb * 1024 : cpu
        }
        return sums.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(count).filter { $0.value >= (memory ? 1e6 : 1) }.map { ($0.key, $0.value) }
    }
}

/// QR codes, made and read on this Mac.
enum CodeJob: Hashable {
    case scan
    /// Nothing means whatever was copied last.
    case make(String)

    static func parse(_ text: String) -> CodeJob? {
        let code = "(?:a |an |the |this |that )?qr(?:[ -]?code)?"
        if Interpreter.groups("(?:scan|read|open|check|decode)(?: me)? \(code)(?: on (?:the |my )?screen)?|what(?:'s| is) (?:in |behind )?\(code)|what does \(code) say", text) != nil { return .scan }
        guard let g = Interpreter.groups("(?:(?:make|create|generate|show)(?: me)? )?\(code)(?: (?:for|of|from|with|to|that says) (.+))?", text) else { return nil }
        return .make(["this", "that", "it", "the clipboard", "my clipboard", "what i copied", "what i just copied"].contains(g[1].lowercased()) ? "" : g[1])
    }

    var title: String { switch self { case .scan: return "Read the QR code on the screen"; case .make(let t): return t.isEmpty ? "Make a QR code from what you copied" : "Make a QR code for \u{201C}\(t)\u{201D}" } }

    /// "example.com" is meant as an address, so phones open it instead of showing words.
    static func content(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return Interpreter.groups("(?:[a-z0-9-]+\\.)+[a-z]{2,}(?:/[^ ]*)?", t) != nil ? "https://" + t : t
    }

    /// An address that may be opened, with the site it leads to. The rest of an address can pretend to be something else.
    static func link(_ s: String) -> (url: URL, host: String)? {
        guard let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let h = u.host(), !h.isEmpty else { return nil }
        return (u, h)
    }
}

enum Password {
    static func parse(_ text: String) -> Int? {
        guard let g = Interpreter.groups("(?:(?:make|create|generate|give|suggest|think of)(?: me)? )?(?:a |an )?(?:new |strong |random |secure |safe |good )*password(?: (?:of|with) ([a-z0-9 -]+?) (?:characters|letters|signs|long))?(?: for (?:me|.+))?", text),
              text.lowercased() != "password", Interpreter.groups("password for .+", text) == nil else { return nil }
        if g[1].isEmpty { return 20 }
        return SpokenNumber.parse(g[1]).flatMap { (8...100).contains($0) ? $0 : nil }
    }

    /// Without the letters that look alike, and always with one of each kind.
    static func make(_ count: Int) -> String {
        let kinds = ["abcdefghijkmnpqrstuvwxyz", "ABCDEFGHJKLMNPQRSTUVWXYZ", "23456789", "-!?#%+=@"].map(Array.init), all = kinds.flatMap { $0 }
        var safe = SystemRandomNumberGenerator()
        while true {
            let p = (0..<max(count, 8)).map { _ in all.randomElement(using: &safe)! }
            if kinds.allSatisfy({ k in p.contains(where: k.contains) }) { return String(p) }
        }
    }
}

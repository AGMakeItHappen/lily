import Foundation

/// Sums the way people say them, and times and dates that need a little counting.
enum Sums {
    /// The last answer, so that "add 5 to that" means something. It is forgotten after ten minutes.
    static var last: (value: Double, at: Date)?
    static func keep(_ text: String, now: Date = Date()) {
        if let v = Double(text.replacingOccurrences(of: ",", with: "")), v.isFinite { last = (v, now) }
    }

    /// "add 5 to that", "times 3", "20 percent off that"
    static func following(_ raw: String, now: Date) -> String? {
        guard let last, now.timeIntervalSince(last.at) < 600 else { return nil }
        var t = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ?.="))
        for lead in ["and ", "then ", "now ", "okay ", "what is ", "what's ", "whats "] where t.hasPrefix(lead) { t = String(t.dropFirst(lead.count)) }
        let words: [String: Double] = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "twenty": 20, "a hundred": 100, "a thousand": 1000]
        let n = "(-?[0-9][0-9,]*(?:\\.[0-9]+)?|" + words.keys.sorted { $0.count > $1.count }.joined(separator: "|") + ")", that = "(?:that|it|the (?:answer|result))", per = " ?(?:%|percent|per cent)"
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, t) }
        func v(_ s: String) -> Double { words[s] ?? Double(s.replacingOccurrences(of: ",", with: "")) ?? .nan }
        let x = last.value
        var out: Double?
        if let g = groups("(?:add|plus) \(n)\(per)(?: to \(that))?|\(that) plus \(n)\(per)") { out = x * (1 + v(g[1] + g[2]) / 100) }
        else if let g = groups("(?:take|subtract|minus) \(n)\(per)(?: (?:from|off) \(that))?|\(n)\(per) off \(that)|\(that) minus \(n)\(per)") { out = x * (1 - v(g[1] + g[2] + g[3]) / 100) }
        else if let g = groups("\(n)\(per) of \(that)") { out = x * v(g[1]) / 100 }
        else if let g = groups("(?:add \(n) to \(that)|(?:\(that) )?plus \(n))") { out = x + v(g[1] + g[2]) }
        else if let g = groups("(?:(?:subtract|take|take away) \(n) (?:from|off) \(that)|(?:\(that) )?minus \(n))") { out = x - v(g[1] + g[2]) }
        else if let g = groups("(?:multiply \(that) by \(n)|(?:\(that) )?(?:times|multiplied by) \(n))") { out = x * v(g[1] + g[2]) }
        else if let g = groups("(?:(?:divide|split) \(that) by \(n)|(?:\(that) )?divided by \(n))") { let d = v(g[1] + g[2]); out = d == 0 ? nil : x / d }
        else if groups("double \(that)|twice \(that)") != nil { out = x * 2 }
        else if groups("triple \(that)") != nil { out = x * 3 }
        else if groups("halve \(that)|half (?:of )?\(that)") != nil { out = x / 2 }
        else if let g = groups("round \(that)(?: (up|down|off))?") { out = g[1] == "up" ? x.rounded(.up) : g[1] == "down" ? x.rounded(.down) : x.rounded() }
        guard let out, out.isFinite else { return nil }
        return Calculator.show(out)
    }

    static func answer(_ raw: String, now: Date) -> String? {
        var t = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ?.="))
        for lead in ["what is ", "what's ", "whats ", "what are ", "how much is ", "how many is ", "calculate ", "work out ", "tell me ", "the "] where t.hasPrefix(lead) { t = String(t.dropFirst(lead.count)) }
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, t) }
        let n = "[$\u{20AC}\u{A3}]?(-?[0-9][0-9,]*(?:\\.[0-9]+)?)", per = " ?(?:%|percent|per cent)"
        func v(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: "")) ?? .nan }
        // Parts
        if let g = groups("(half|a third|one third|two thirds|a quarter|one quarter|three quarters|a fifth|a tenth) of \(n)") {
            let part: [String: (Double, Double)] = ["half": (1, 2), "a third": (1, 3), "one third": (1, 3), "two thirds": (2, 3), "a quarter": (1, 4), "one quarter": (1, 4), "three quarters": (3, 4), "a fifth": (1, 5), "a tenth": (1, 10)]
            return part[g[1]].map { show(v(g[2]) * $0.0 / $0.1) }
        }
        if let g = groups("(double|twice|triple) \(n)") { return show(v(g[2]) * (g[1] == "triple" ? 3 : 2)) }
        if let g = groups("(?:([0-9]+) |a |half a )?dozen"), !t.hasPrefix("dozen") { return show(t.hasPrefix("half") ? 6 : (Double(g[1]) ?? 1) * 12) }
        // Percent
        if let g = groups("\(n)\(per) off(?: of)? \(n)") { return show(v(g[2]) * (1 - v(g[1]) / 100)) }
        if let g = groups("\(n) (plus|minus|\\+|-|with|and) \(n)\(per)(?: (off|more|less|added|tax|tip|vat))?") {
            let down = ["minus", "-"].contains(g[2]) || ["off", "less"].contains(g[4])
            return show(v(g[1]) * (1 + (down ? -1 : 1) * v(g[3]) / 100))
        }
        if let g = groups("\(n) (?:is )?what\(per) of \(n)|what\(per)(?:age)? (?:is \(n) of|of ([0-9][0-9,.]*) is) \(n)|\(n) (?:out of|of) \(n) (?:as a|in) (?:percentage|percent)") {
            let (a, b) = !g[1].isEmpty ? (v(g[1]), v(g[2])) : !g[3].isEmpty ? (v(g[3]), v(g[5])) : !g[4].isEmpty ? (v(g[5]), v(g[4])) : (v(g[6]), v(g[7]))
            return b == 0 ? nil : show(a / b * 100, places: 2) + "%"
        }
        if let g = groups("(?:percent(?:age)?|per cent) (?:change|increase|decrease|difference) (?:from|between) \(n) (?:to|and) \(n)"), v(g[1]) != 0 {
            let c = (v(g[2]) - v(g[1])) / abs(v(g[1])) * 100
            return (c > 0 ? "+" : "") + show(c, places: 2) + "%"
        }
        // Several numbers
        if let g = groups("(average|mean|median|sum|total|biggest|largest|highest|smallest|lowest)(?: number)? of ([0-9., and$-]+)") {
            let all = LineJob.total(g[2]) == nil ? [] : g[2].replacingOccurrences(of: " and ", with: " ").split { " ,".contains($0) }.compactMap { Double($0.replacingOccurrences(of: "$", with: "")) }.sorted()
            guard all.count > 1 else { return nil }
            switch g[1] {
            case "average", "mean": return show(all.reduce(0, +) / Double(all.count))
            case "median": return show(all.count % 2 == 1 ? all[all.count / 2] : (all[all.count / 2 - 1] + all[all.count / 2]) / 2)
            case "sum", "total": return show(all.reduce(0, +))
            case "smallest", "lowest": return show(all[0])
            default: return show(all[all.count - 1])
            }
        }
        if let g = groups("([0-9]{1,3})(?: factorial|!)|factorial of ([0-9]{1,3})"), let k = Int(g[1] + g[2]) {
            guard k <= 170 else { return nil }
            return show(k < 2 ? 1 : (2...k).reduce(1.0) { $0 * Double($1) })
        }
        // Other ways to write a number
        if let g = groups("([0-9]{1,4}) in roman(?: numerals?)?|roman numerals? (?:for|of) ([0-9]{1,4})"), let k = Int(g[1] + g[2]), (1...3999).contains(k) { return roman(k) }
        if let g = groups("([mdclxvi]+) in (?:numbers|digits|decimal|arabic(?: numerals)?)|roman numerals? ([mdclxvi]+)") {
            let s = (g[1] + g[2]).uppercased()
            return (1...3999).first { roman($0) == s }.map(String.init)
        }
        if let g = groups("([0-9]{1,15}) in (binary|hex|hexadecimal|octal)|(binary|hex|hexadecimal|octal) (?:of|for) ([0-9]{1,15})"), let k = Int(g[1] + g[4]) {
            let to = g[2] + g[3]
            return to == "binary" ? String(k, radix: 2) : to == "octal" ? String(k, radix: 8) : "0x" + String(k, radix: 16).uppercased()
        }
        if let g = groups("(?:binary ([01]+)|(?:hex|hexadecimal|0x) ?([0-9a-f]+))(?: (?:in|to) (?:decimal|numbers))?") { return Int(g[1] + g[2], radix: g[1].isEmpty ? 16 : 2).map(String.init) }
        return dates(t, now: now)
    }

    private static func dates(_ t: String, now: Date) -> String? {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, t) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = c
        let span = "([0-9]+|an?) (minutes?|hours?|days?|weeks?|months?|years?)(?: and ([0-9]+) (minutes?|hours?|days?|weeks?))?"
        if let g = groups("(?:what )?(time|date|day)(?: will it be| is it| was it)? (?:in \(span)|\(span) (?:from now|ago|later))|\(span) (from now|ago)") {
            let ago = t.hasSuffix(" ago"), at = !g[2].isEmpty ? 2 : !g[6].isEmpty ? 6 : 10
            var d = now, small = false
            for i in [at, at + 2] where !g[i].isEmpty {
                let u = g[i + 1], n = (Int(g[i]) ?? 1) * (ago ? -1 : 1)
                guard abs(n) < 100_000, let next = c.date(byAdding: u.hasPrefix("mi") ? .minute : u.hasPrefix("h") ? .hour : u.hasPrefix("d") ? .day : u.hasPrefix("w") ? .weekOfYear : u.hasPrefix("mo") ? .month : .year, value: n, to: d) else { return nil }
                if u.hasPrefix("mi") || u.hasPrefix("h") { small = true }
                d = next
            }
            f.dateFormat = small ? (c.isDate(d, inSameDayAs: now) ? "h:mm a" : "h:mm a, EEEE d MMMM") : "EEEE, d MMMM yyyy"
            return f.string(from: d)
        }
        if let g = groups("how many days (?:are )?(?:there )?in ([a-z]+)(?: ([0-9]{4}))?") {
            let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
            guard let m = months.firstIndex(of: g[1]) else { return nil }
            return c.date(from: DateComponents(year: Int(g[2]) ?? c.component(.year, from: now), month: m + 1, day: 1)).flatMap { c.range(of: .day, in: .month, for: $0) }.map { "\($0.count) days" }
        }
        if groups("(?:what |which )?(?:calendar )?week(?: number)?(?: (?:is (?:it|this)|are we in))(?: now)?|week number") != nil {
            var iso = Calendar(identifier: .iso8601); iso.timeZone = .current
            return "Week \(iso.component(.weekOfYear, from: now))"
        }
        if let g = groups("time (?:zone )?difference (?:between|from|with|to) (.+?)(?: (?:and|to) (.+))?|how (?:far|many hours) (?:ahead|behind) is (.+?)(?: (?:of|from) (.+))?") {
            let a = g[1] + g[3], b = g[2] + g[4]
            guard let one = Answers.place(a), let two = b.isEmpty ? .current : Answers.place(b) else { return nil }
            let minutes = (one.secondsFromGMT(for: now) - two.secondsFromGMT(for: now)) / 60, h = abs(minutes) / 60, m = abs(minutes) % 60
            func name(_ s: String) -> String { s.isEmpty || s == "here" ? "here" : s.count <= 3 ? s.uppercased() : s.capitalized }
            if minutes == 0 { return "\(name(a)) and \(name(b)) have the same time".replacingOccurrences(of: "and here", with: "and this Mac") }
            return "\(name(a)) is \(h > 0 ? "\(h) hour\(h == 1 ? "" : "s")" : "")\(h > 0 && m > 0 ? " " : "")\(m > 0 ? "\(m) minutes" : "") \(minutes > 0 ? "ahead of" : "behind") \(name(b))"
        }
        // Only days that have a name: "when is lunch" isn't a sum.
        if let g = groups("when(?:'s| is| does)? (?:the )?(christmas(?: day| eve)?|new year(?:'?s)?(?: day| eve)?|halloween|valentine'?s day|boxing day|easter(?: sunday| monday)?|good friday|thanksgiving)(?: this year| next| fall| on)?"), let d = Answers.date(g[1], now: now, past: false) {
            let n = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: d)).day ?? 0
            f.dateFormat = "EEEE, d MMMM yyyy"
            return f.string(from: d) + (n == 0 ? ", today" : n == 1 ? ", tomorrow" : ", in \(n) days")
        }
        if let g = groups("is (?:it|([0-9]{4})|this(?: year)?) a leap year"), let y = Int(g[1]) ?? Optional(c.component(.year, from: now)) {
            return y % 4 == 0 && y % 100 != 0 || y % 400 == 0 ? "Yes, \(y) is a leap year" : "No, \(y) isn't a leap year"
        }
        if let g = groups("how old (?:am i|is (?:he|she|someone|somebody)|are you)?,? ?(?:if )?(?:i was |he was |she was |someone |somebody )?(?:was )?born (?:in|on) (?:([0-9]{4})|(.+))") {
            let year = c.component(.year, from: now)
            if let y = Int(g[1]) { return (1900...year).contains(y) ? "\(year - y - 1) or \(year - y), depending on the birthday" : nil }
            for p in ["d MMMM yyyy", "MMMM d yyyy", "MMMM d, yyyy"] {
                f.dateFormat = p
                if let d = f.date(from: g[2]), d < now { return "\(c.dateComponents([.year], from: d, to: now).year ?? 0) years" }
            }
        }
        return nil
    }

    static func roman(_ n: Int) -> String {
        var left = n, out = ""
        for (v, s) in [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")] { while left >= v { out += s; left -= v } }
        return out
    }

    private static func show(_ v: Double, places: Int = 6) -> String {
        guard v.isFinite else { return "too big" }
        if abs(v) >= 1e15 { return String(format: "%.6g", v) }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.numberStyle = .decimal; f.usesGroupingSeparator = abs(v) >= 10_000; f.maximumFractionDigits = places; f.groupingSeparator = ","
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }
}

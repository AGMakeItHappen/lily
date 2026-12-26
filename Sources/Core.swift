import CoreGraphics
import Foundation

// Everything in this file is plain logic with no user interface, so it can be tested on its own.

// MARK: - Custom commands

enum StepKind: String, Codable, CaseIterable {
    case openApp = "open-app"
    case closeApp = "close-app"
    case openURL = "open-website"
    case openPath = "open-file"
    case webSearch = "web-search"
    case showVideos = "show-videos"
    case click = "click"
    case clickText = "click-text"
    case shortcut = "run-shortcut"
    case shell = "run-script"
    case say = "say"
    case copy = "copy-text"
    case wait = "wait-seconds"
    /// Anything that could be typed in the box.
    case lily = "tell-lily"

    var label: String {
        switch self {
        case .openApp: return "Open app"
        case .closeApp: return "Close app"
        case .openURL: return "Open website"
        case .openPath: return "Open file or folder"
        case .webSearch: return "Search the web"
        case .showVideos: return "Show YouTube videos"
        case .click: return "Click the screen"
        case .clickText: return "Click a word or button"
        case .shortcut: return "Run Apple Shortcut"
        case .shell: return "Run script"
        case .say: return "Say out loud"
        case .copy: return "Copy text"
        case .wait: return "Wait (seconds)"
        case .lily: return "Tell Lily"
        }
    }
}

struct Step: Codable, Hashable {
    var kind: StepKind
    var value: String = ""
    /// Only for a click step.
    var clicks: ClickPlan? = nil
    enum CodingKeys: String, CodingKey { case kind = "do", value, clicks }
}

extension Step {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(StepKind.self, forKey: .kind)
        clicks = try c.decodeIfPresent(ClickPlan.self, forKey: .clicks)
        if kind == .click {
            guard clicks?.points.isEmpty == false else {
                throw DecodingError.keyNotFound(CodingKeys.clicks, .init(codingPath: c.codingPath, debugDescription: ""))
            }
            value = try c.decodeIfPresent(String.self, forKey: .value) ?? ""
        } else {
            value = try c.decode(String.self, forKey: .value)
        }
    }
}

// MARK: - Clicks

enum ClickKind: String, Codable, CaseIterable {
    case left, right, double
    var label: String {
        switch self {
        case .left: return "Click"
        case .right: return "Right click"
        case .double: return "Double click"
        }
    }
}

/// One place to click. x and y go from 0 (left, top) to 1 (right, bottom), so a plan fits any screen size.
/// Without them the click lands wherever the pointer is.
struct ClickPoint: Codable, Hashable {
    var x: Double?
    var y: Double?
    var kind: ClickKind = .left
    /// How many times to click here, and the seconds between those clicks.
    var count: Int = 1
    var delay: Double = 0.2
    /// Seconds to wait before moving on to the next place.
    var pause: Double = 0.5
}

extension ClickPoint {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        x = try c.decodeIfPresent(Double.self, forKey: .x)
        y = try c.decodeIfPresent(Double.self, forKey: .y)
        kind = try c.decodeIfPresent(ClickKind.self, forKey: .kind) ?? .left
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 1
        delay = try c.decodeIfPresent(Double.self, forKey: .delay) ?? 0.2
        pause = try c.decodeIfPresent(Double.self, forKey: .pause) ?? 0.5
    }
}

struct ClickPlan: Codable, Hashable {
    var points: [ClickPoint]
    /// Seconds before the first click.
    var startDelay: Double = 0
    /// How many times to go through all the points.
    var rounds: Int = 1
    /// Which display, counting from 0. The main one is used if it isn't connected.
    var display: Int = 0

    static let maxClicks = 10_000

    /// Every click with the seconds to wait before it. Values from hand-edited files are kept within sane limits.
    func timeline() -> [(point: ClickPoint, wait: Double)] {
        func seconds(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 3600) : 0 }
        var out: [(ClickPoint, Double)] = []
        var wait = seconds(startDelay)
        for _ in 0..<min(max(rounds, 1), ClickPlan.maxClicks) {
            for p in points {
                for i in 0..<min(max(p.count, 1), ClickPlan.maxClicks) {
                    if out.count >= ClickPlan.maxClicks { return out }
                    out.append((p, i == 0 ? wait : max(seconds(p.delay), 0.01)))
                }
                wait = max(seconds(p.pause), 0.01)
            }
        }
        return out
    }

    var summary: String {
        let clicks = timeline().count
        let length = timeline().reduce(0) { $0 + $1.wait }
        return "\(clicks) click\(clicks == 1 ? "" : "s"), about \(ClickPlan.short(length)) s"
    }

    static func short(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }
}

extension ClickPlan {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        points = try c.decode([ClickPoint].self, forKey: .points)
        startDelay = try c.decodeIfPresent(Double.self, forKey: .startDelay) ?? 0
        rounds = try c.decodeIfPresent(Int.self, forKey: .rounds) ?? 1
        display = try c.decodeIfPresent(Int.self, forKey: .display) ?? 0
    }
}

/// A word or button found on the screen, and how well it fits what was asked for.
struct ScreenTarget: Hashable {
    var text: String
    var x: Double
    var y: Double
    var score: Int

    /// A real button wins over the same word in plain text.
    static let buttonBonus = 5

    /// Finds the wanted words in a line of text. 100 is the whole line, 80 is part of it, 60 allows one misread letter.
    static func match(_ wanted: String, in line: String) -> (Range<String.Index>, Int)? {
        let w = Interpreter.squash(wanted)
        if w.isEmpty { return nil }
        let whole = line.startIndex..<line.endIndex, l = Interpreter.squash(line)
        if l == w { return (whole, 100) }
        let words = line.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        for i in words.indices {
            var joined = ""
            for j in i..<words.count {
                joined += words[j].lowercased()
                if joined == w { return (words[i].startIndex..<words[j].endIndex, 80) }
                if joined.count >= w.count { break }
            }
        }
        if w.count >= 5, Interpreter.distance(l, w) == 1 { return (whole, 60) }
        return nil
    }

    /// Buttons that do much the same under another name.
    private static let alike = [["join", "play", "connect", "enter", "jump in"], ["sign in", "log in", "login"], ["sign out", "log out", "logout"],
                                ["ok", "okay", "yes", "confirm", "continue", "accept", "done", "next"], ["close", "dismiss", "cancel", "exit"], ["delete", "remove", "trash"],
                                ["settings", "preferences", "options"], ["start", "play", "begin", "run", "launch"], ["stop", "end", "quit"], ["save", "apply"], ["download", "install", "get"]]

    /// Something like the wanted words, to offer when they aren't there. From 1 to 50, so it never beats a real match.
    static func near(_ wanted: String, in line: String) -> (Range<String.Index>, Int)? {
        let w = Interpreter.squash(wanted)
        guard w.count >= 2 else { return nil }
        let others = Set(alike.filter { $0.contains { Interpreter.squash($0) == w } }.flatMap { $0.map(Interpreter.squash) })
        let words = line.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        // A button is a few words. A sentence that happens to hold one of them isn't what was meant.
        let short = words.count <= 4
        var best: (Range<String.Index>, Int)?
        for i in words.indices {
            var joined = ""
            for j in i..<min(i + 4, words.count) {
                joined += words[j].lowercased()
                if joined.count > w.count * 2 + 4 { break }
                let off = Double(Interpreter.distance(joined, w)), like = 1 - off / Double(max(joined.count, w.count))
                var score = like >= 0.5 && joined.first == w.first ? Int(like * 45) : like >= 0.6 ? Int(like * 40) : 0
                if short, others.contains(joined) { score = max(score, 40) }
                if score > best?.1 ?? 0 { best = (words[i].startIndex..<words[j].endIndex, score) }
            }
        }
        return best
    }

    /// The closest things first, each spot once, at most nine.
    static func closest(_ all: [ScreenTarget]) -> [ScreenTarget] {
        var out: [ScreenTarget] = []
        for t in all.sorted(by: { ($1.score, $0.y, $0.x) < ($0.score, $1.y, $1.x) }) where out.count < 9 && !out.contains(where: { abs($0.x - t.x) < 24 && abs($0.y - t.y) < 14 }) { out.append(t) }
        return out
    }

    /// The best matches, without the same spot twice. More than one means they fit equally well.
    static func best(_ all: [ScreenTarget]) -> [ScreenTarget] {
        guard let top = all.map(\.score).max() else { return [] }
        var out: [ScreenTarget] = []
        for t in all where t.score == top && !out.contains(where: { abs($0.x - t.x) < 24 && abs($0.y - t.y) < 14 }) { out.append(t) }
        return out.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }
}

/// Reads "double click in the middle 5 times every 0.5 seconds after 3 seconds".
enum ClickParser {
    static let numbers = ["a": 1.0, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
                                  "eight": 8, "nine": 9, "ten": 10, "fifteen": 15, "twenty": 20, "thirty": 30, "fifty": 50, "hundred": 100, "half a": 0.5]
    private static let near = 0.1, far = 0.9
    private static let places: [String: (Double, Double)] = [
        "middle": (0.5, 0.5), "center": (0.5, 0.5), "centre": (0.5, 0.5),
        "top": (0.5, near), "top middle": (0.5, near), "top center": (0.5, near),
        "bottom": (0.5, far), "bottom middle": (0.5, far), "bottom center": (0.5, far),
        "left": (near, 0.5), "right": (far, 0.5), "middle left": (near, 0.5), "middle right": (far, 0.5),
        "top left": (near, near), "top right": (far, near), "bottom left": (near, far), "bottom right": (far, far)]

    /// nil when the text isn't about clicking or names a place it doesn't know.
    static func parse(_ raw: String) -> ClickPlan? {
        var t = " " + raw.lowercased().replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: "-", with: " ")
            .split(separator: " ").joined(separator: " ") + " "
        var point = ClickPoint()
        guard let verb = take(#"^ (left |right |double )?click(?:ing)? "#, &t) else { return nil }
        switch verb[1].trimmingCharacters(in: .whitespaces) {
        case "right": point.kind = .right
        case "double": point.kind = .double
        default: break
        }
        var plan = ClickPlan(points: [])
        let n = #"(\d+(?:\.\d+)?|\.\d+|half a|[a-z]+)"#, unit = #"(milliseconds?|ms|seconds?|secs?|s|minutes?)"#
        func amount(_ m: [String]) -> Double? {
            guard let v = Double(m[1]) ?? numbers[m[1]] else { return nil }
            return m[2].hasPrefix("mi") && !m[2].hasPrefix("mil") ? v * 60 : m[2].hasPrefix("m") ? v / 1000 : v
        }
        for pattern in [" every \(n) ?\(unit) ", " with \(n) ?\(unit) (?:delay |between |in between |apart )+", " \(n) ?\(unit) apart "] {
            if let m = take(pattern, &t) { guard let v = amount(m) else { return nil }; point.delay = v }
        }
        if take(" every second ", &t) != nil { point.delay = 1 }
        for pattern in [" (?:after|in|starting in|starting after) \(n) ?\(unit) "] {
            if let m = take(pattern, &t) { guard let v = amount(m) else { return nil }; plan.startDelay = v }
        }
        if take(" once ", &t) != nil { point.count = 1 }
        if take(" twice ", &t) != nil { point.count = 2 }
        if let m = take(" \(n) times ", &t) {
            guard let v = Double(m[1]) ?? numbers[m[1]], v >= 1, v <= Double(ClickPlan.maxClicks) else { return nil }
            point.count = Int(v)
        }
        let place = t.split(separator: " ").filter { !["in", "on", "at", "the", "of", "my", "screen", "side", "corner", "to", "and"].contains($0) }
            .joined(separator: " ")
        if place.isEmpty || place == "here" { plan.points = [point]; return plan }
        guard let (x, y) = places[place] else { return nil }
        point.x = x
        point.y = y
        plan.points = [point]
        return plan
    }

    /// "click Save", "press the Sign In button": the words to look for on the screen.
    static func parseText(_ raw: String) -> (String, ClickKind)? {
        var kind = ClickKind.left, rest: String?
        for (lead, k) in [("double click", ClickKind.double), ("double-click", .double), ("right click", .right), ("right-click", .right),
                          ("click", .left), ("press", .left), ("tap", .left)] where rest == nil {
            guard raw.lowercased().hasPrefix(lead) else { continue }
            let after = raw.dropFirst(lead.count)
            guard let next = after.first, !next.isLetter, !next.isNumber else { continue }
            rest = String(after)
            kind = k
        }
        guard var t = rest else { return nil }
        let edges = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'\u{201C}\u{201D}\u{2018}\u{2019}<>-\u{2013}\u{2014}:,."))
        t = t.trimmingCharacters(in: edges)
        for lead in ["on ", "the "] where t.lowercased().hasPrefix(lead) { t = String(t.dropFirst(lead.count)).trimmingCharacters(in: edges) }
        for tail in [" button", " link", " tab", " icon"] where t.lowercased().hasSuffix(tail) {
            t = String(t.dropLast(tail.count)).trimmingCharacters(in: edges)
            break
        }
        return Interpreter.squash(t).isEmpty ? nil : (t, kind)
    }

    /// Finds the pattern, removes it from the text, and returns its groups.
    private static func take(_ pattern: String, _ t: inout String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let whole = Range(m.range, in: t) else { return nil }
        let groups = (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: t).map { String(t[$0]) } ?? "" }
        t.replaceSubrange(whole, with: " ")
        return groups
    }
}

struct Command: Codable, Hashable {
    var name: String
    var phrases: [String]
    var steps: [Step]
    /// Extra blanks to ask for, for scripts, which can't have {name} in their text.
    var blanks: [String]? = nil
    /// The app it is for. Its words mean nothing, or something else, while another app is in front.
    var app: String? = nil

    func fits(_ front: String) -> Bool { app.map { !Interpreter.squash($0).isEmpty && Interpreter.squash(front).contains(Interpreter.squash($0)) } ?? true }

    /// Everything to ask for before it runs, in the order it is used. {query} comes from the sentence itself.
    var asks: [String] {
        var found: [String] = []
        for t in phrases + steps.filter({ $0.kind != .shell && $0.kind != .click }).map(\.value) { found += Blanks.names(in: t) }
        for b in blanks ?? [] { let n = Blanks.tidy(b); if !n.isEmpty { found.append(n) } }
        var seen: Set<String> = ["query"]
        return found.filter { seen.insert($0).inserted }
    }

    /// Whether it could do harm with nobody watching, because it runs scripts or presses things.
    var isPowerful: Bool { steps.contains { [.shell, .shortcut, .click, .clickText, .lily].contains($0.kind) } }
}

/// Blanks such as {name} in a command's text.
enum Blanks {
    static func tidy(_ s: String) -> String { String(s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "_" }).split(separator: "_").joined(separator: "_") }
    private static let shape = try? NSRegularExpression(pattern: #"\{([\p{L}][\p{L}0-9 _-]{0,30})\}"#)
    static func names(in text: String) -> [String] {
        (shape?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []).compactMap { Range($0.range(at: 1), in: text).map { tidy(String(text[$0])) } }
    }
    /// Puts the answers in, all at once, so an answer that looks like a blank is left as it is.
    static func fill(_ text: String, _ values: [String: String]) -> String {
        var out = "", at = text.startIndex
        for m in shape?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
            guard let whole = Range(m.range, in: text), let name = Range(m.range(at: 1), in: text), let v = values[tidy(String(text[name]))] else { continue }
            out += text[at..<whole.lowerBound] + v
            at = whole.upperBound
        }
        return out + text[at...]
    }
    /// What a script sees. The start of the name keeps a blank called "path" from replacing PATH.
    static func environment(_ values: [String: String]) -> [String: String] {
        Dictionary(values.map { ("FILL_" + $0.key.uppercased(), $0.value) }, uniquingKeysWith: { $1 }).filter { $0.key.allSatisfy { $0.isASCII } }
    }
}

/// Commands and their schedules in one file, to share.
struct Pack: Codable {
    var lilyPack = 1
    var commands: [Command]
    var routines: [Routine]?

    /// What an imported command would do, in words.
    static func summary(_ c: Command) -> String {
        "\(c.name) (\(c.phrases.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", "))): " + c.steps.map { step in
            let v = step.value.split(whereSeparator: \.isNewline).joined(separator: " ")
            return step.kind.label.lowercased() + (step.kind == .click ? " (\(step.clicks?.summary ?? "no places"))" : " \u{201C}\(v.prefix(120))\(v.count > 120 ? "\u{2026}" : "")\u{201D}")
        }.joined(separator: ", then ")
    }
}

/// A command that runs at a time of day while Lily is open.
struct Routine: Codable, Hashable, Identifiable {
    var id = UUID().uuidString
    var command = ""
    var hour = 8
    var minute = 0
    /// 1 is Sunday, as in Calendar.
    var days: Set<Int> = [2, 3, 4, 5, 6]
    var on = true
    /// Lets it run scripts and clicks with nobody watching.
    var unattended = false

    var time: String { String(format: "%d:%02d %@", hour % 12 == 0 ? 12 : hour % 12, minute, hour < 12 ? "AM" : "PM") }

    /// The times it should have run after one moment and up to another, looking back at most a week.
    func times(after start: Date, upTo end: Date, calendar: Calendar = .current) -> [Date] {
        guard on, !days.isEmpty, start < end else { return [] }
        var day = calendar.startOfDay(for: max(start, end.addingTimeInterval(-7 * 86400))), found: [Date] = []
        while day <= end {
            if days.contains(calendar.component(.weekday, from: day)), let t = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
               t > start, t <= end { found.append(t) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return found
    }
}

/// A keyboard shortcut for an app or a command.
struct KeyBind: Codable, Hashable, Identifiable {
    var id = UUID().uuidString
    var key: UInt32 = 0
    var modifiers: UInt32 = 0
    var label = ""
    /// An app's name, or a command as it would be typed.
    var app: String?
    var command: String?
}

/// A command together with the file it lives in.
struct StoredCommand: Hashable, Identifiable {
    var file: String
    var command: Command
    var id: String { file }
}

// MARK: - Widgets

enum WidgetKind: String, Codable, CaseIterable {
    case clock, stats, apps, actions, commands, calendar, notes, timer, links, screenshots, calculator, weather, spotify, custom

    var label: String {
        switch self {
        case .clock: return "Clock"
        case .stats: return "This Mac"
        case .apps: return "Open now"
        case .actions: return "Set up"
        case .commands: return "Your commands"
        case .calendar: return "Calendar"
        case .screenshots: return "Screenshots"
        case .notes: return "Notes"
        case .timer: return "Timer"
        case .links: return "Quick links"
        case .calculator: return "Calculator"
        case .weather: return "Weather"
        case .spotify: return "Spotify"
        case .custom: return "Your own widget"
        }
    }
    var about: String {
        switch self {
        case .clock: return "Time and date"
        case .stats: return "Processor, memory, battery"
        case .apps: return "Switch to or close apps"
        case .actions: return "Clicks, commands, colors"
        case .commands: return "Run them with a click"
        case .calendar: return "What's coming up"
        case .screenshots: return "Your latest ones"
        case .notes: return "Kept on this Mac"
        case .timer: return "Counts down and chimes"
        case .links: return "Your saved websites"
        case .calculator: return "Quick sums"
        case .weather: return "From open-meteo.com"
        case .spotify: return "A small player"
        case .custom: return "Shows what a script prints"
        }
    }
    var symbol: String {
        switch self {
        case .clock: return "clock"
        case .stats: return "gauge.with.dots.needle.50percent"
        case .apps: return "macwindow.on.rectangle"
        case .actions: return "slider.horizontal.3"
        case .commands: return "bolt"
        case .calendar: return "calendar"
        case .screenshots: return "photo.on.rectangle"
        case .notes: return "note.text"
        case .timer: return "timer"
        case .links: return "link"
        case .calculator: return "plus.forwardslash.minus"
        case .weather: return "cloud.sun"
        case .spotify: return "music.note"
        case .custom: return "terminal"
        }
    }
    /// Only these make sense more than once.
    var canRepeat: Bool { self == .notes || self == .weather || self == .custom }
}

struct WidgetItem: Codable, Hashable, Identifiable {
    var id: String
    var kind: WidgetKind
    var right: Bool
    /// The heading of your own widget.
    var title: String
    /// Notes hold their text here, weather its city, and your own widget its script.
    var value: String
    /// Seconds between runs of your own widget's script.
    var interval: Double

    init(_ kind: WidgetKind, right: Bool = false, id: String? = nil, title: String = "", value: String = "", interval: Double = 60) {
        self.id = id ?? kind.rawValue; self.kind = kind; self.right = right
        self.title = title; self.value = value; self.interval = interval
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(WidgetKind.self, forKey: .kind)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        right = try c.decodeIfPresent(Bool.self, forKey: .right) ?? false
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        value = try c.decodeIfPresent(String.self, forKey: .value) ?? ""
        interval = min(max(try c.decodeIfPresent(Double.self, forKey: .interval) ?? 60, 5), 86400)
    }

    static let standard = [WidgetItem(.clock), WidgetItem(.stats), WidgetItem(.apps), WidgetItem(.actions, right: true), WidgetItem(.commands, right: true)]

    /// Widgets this version doesn't know are left out instead of spoiling the whole file.
    struct Lenient: Decodable {
        var item: WidgetItem?
        init(from decoder: Decoder) throws { item = try? WidgetItem(from: decoder) }
    }
}

/// Works out sums such as "3 * (4 + 1.5)".
enum Calculator {
    static func result(_ text: String) -> Double? {
        let swaps: [Character: Character] = ["\u{00D7}": "*", "x": "*", "X": "*", "\u{00F7}": "/", "\u{2212}": "-"]
        let c = text.compactMap { $0 == " " || $0 == "," ? nil : swaps[$0] ?? $0 }
        guard !c.isEmpty, c.count <= 200 else { return nil }
        var i = 0
        func sum() -> Double? {
            guard var v = product() else { return nil }
            while i < c.count, c[i] == "+" || c[i] == "-" {
                let plus = c[i] == "+"
                i += 1
                guard let r = product() else { return nil }
                v = plus ? v + r : v - r
            }
            return v
        }
        func product() -> Double? {
            guard var v = signed() else { return nil }
            while i < c.count, c[i] == "*" || c[i] == "/" {
                let times = c[i] == "*"
                i += 1
                guard let r = signed() else { return nil }
                v = times ? v * r : v / r
            }
            return v
        }
        func signed() -> Double? {
            if i < c.count, c[i] == "-" { i += 1; return signed().map { -$0 } }
            return power()
        }
        func power() -> Double? {
            guard var v = atom() else { return nil }
            while i < c.count, c[i] == "%" { i += 1; v /= 100 }
            if i < c.count, c[i] == "^" { i += 1; return signed().map { pow(v, $0) } }
            return v
        }
        func atom() -> Double? {
            guard i < c.count else { return nil }
            if c[i] == "(" {
                i += 1
                guard let v = sum(), i < c.count, c[i] == ")" else { return nil }
                i += 1
                return v
            }
            let start = i
            while i < c.count, c[i] == "." || ("0"..."9").contains(c[i]) { i += 1 }
            return Double(String(c[start..<i]))
        }
        guard let v = sum(), i == c.count, v.isFinite else { return nil }
        return v
    }

    static func show(_ v: Double) -> String { String(format: "%.10g", v == 0 ? 0 : v) }
}

struct Settings: Codable, Equatable {
    /// "chrome" -> "Google Chrome"
    var nicknames: [String: String]
    /// "youtube" -> "https://www.youtube.com"
    var websites: [String: String]
    /// "youtube" -> "https://www.youtube.com/results?search_query={query}"
    var searches: [String: String]
    /// Which entry of `searches` a plain "search cats" uses.
    var defaultSearch: String
    /// One of Hotkey.choices.
    var hotkey: String
    /// The name you say to wake it up.
    var assistantName: String = "Lily"
    /// More names it answers to, separated by commas.
    var otherNames: String = ""
    var names: [String] {
        ([assistantName] + otherNames.split(separator: ",").map(String.init)).filter { !Interpreter.squash($0).isEmpty }
    }
    /// Whether it listens for that name all the time.
    var listensForName: Bool = true
    /// One of Theme.all, or "custom" to use customColor.
    var theme: String = "lily"
    var customColor: String = "#D9568C"
    /// How much the screen behind is tinted, from 0 (fully see-through) to 0.6.
    var backdrop: Double = 0
    /// How solid the panels are, from 0.15 to 0.95.
    var panelOpacity: Double = 0.5
    /// Keeps the bar on the desktop, behind other windows, while it isn't in use.
    var staysOnDesktop: Bool = false
    /// Off means the microphone is never used. It starts off, and the welcome window offers to turn it on.
    var micOn: Bool = false
    /// The microphone to listen through: Mic.builtIn, Mic.system, or the ID of one.
    var microphone: String = Mic.builtIn
    /// Pinned, the interface stays up while other apps are used, and clicks on empty space go to them.
    var pinned: Bool = false
    /// Keeps clicks on empty space from reaching other apps while pinned.
    var pinnedBlocksClicks: Bool = false
    /// Petals and rings keep moving while a pinned interface isn't in use.
    var movesWhilePinned: Bool = true
    /// A Flower, or "match" for the one that goes with the theme.
    var flower: String = "match"
    /// A Drift, or "match".
    var drift: String = "match"
    /// How much drifts, as a share of the usual amount.
    var driftAmount: Double = 1
    /// How solid Lily's own windows are.
    var windowOpacity: Double = 1
    var textSize: TextSize = .normal
    var roundedCorners: Bool = false
    /// A faint flower behind the text in Lily's windows.
    var backgroundFlower: Bool = true
    var followsSeasons: Bool = false
    var southern: Bool = false
    var opensWithF4: Bool = false
    /// Option + Shift + Space starts listening. Off until it is chosen, like every other shortcut.
    var talkShortcut: Bool = false
    /// Whether the welcome window was finished. Until then nothing listens and nothing opens at login.
    var welcomed: Bool = false
    /// Commands never click, scroll or type in these apps, where a misheard word could do the most harm.
    var protectedApps: [String] = ["Passwords", "Keychain Access", "1Password", "Bitwarden", "Claude"]
    var widgets: [WidgetItem] = WidgetItem.standard
    var snippets: [Snippet] = []
    /// Remembers copied text, in memory only. Off until it is first asked for.
    var clipboardOn: Bool = false
    /// The only copied texts that are saved: the ones pinned by hand.
    var pinnedClips: [String] = []
    var routines: [Routine] = []
    var shortcuts: [KeyBind] = []
    /// A command to run when Lily opens at login, or nothing.
    var startupCommand: String = ""
    var startupUnattended: Bool = false
    var keepsHistory: Bool = true
    var speaksReplies: Bool = false
    /// After a spoken command it listens on for a moment, so the next needs no name.
    var followsUp: Bool = true
    /// Asks the language model of this Mac what an unclear sentence may mean.
    var guesses: Bool = true
    /// What is heard wrong, in small letters, and what is meant.
    var words: [String: String] = [:]
    /// "play" means the library of Apple's Music app instead of Spotify.
    var usesAppleMusic: Bool = false
    /// The model of this Mac tidies up what is dictated.
    var polishes: Bool = false
    /// A soft sound when its name was heard, and another when something didn't work.
    var sounds: Bool = false
    /// Counts how long each app is in front.
    var tracksTime: Bool = false
    /// For weather without a place.
    var homeCity: String = ""
    /// Called by name, it shows a small bar instead of covering the screen.
    var smallWhenCalled: Bool = false
    /// A voice's identifier, or nothing for the Mac's own.
    var voice: String = ""
    /// From 0.3 (slow) to 0.7 (fast).
    var voiceSpeed: Double = 0.5
    /// Apps that are hidden during a focus session.
    var focusApps: [String] = []
    /// Whether it has offered to learn how you say its name.
    var voiceAsked: Bool = false

    /// Amazon has a shop of its own in many countries.
    static let amazon: String = "https://www.amazon." + (["GB": "co.uk", "IN": "in", "DE": "de", "FR": "fr", "IT": "it", "ES": "es", "NL": "nl", "SE": "se", "PL": "pl", "BE": "com.be", "IE": "ie", "CA": "ca", "MX": "com.mx", "BR": "com.br",
        "JP": "co.jp", "AU": "com.au", "SG": "sg", "AE": "ae", "SA": "sa", "EG": "eg", "TR": "com.tr", "ZA": "co.za"][Locale.current.region?.identifier ?? ""] ?? "com")

    static let standard = Settings(
        nicknames: ["vs code": "Visual Studio Code", "vscode": "Visual Studio Code",
                    "chrome": "Google Chrome", "zoom": "zoom.us", "settings": "System Settings", "system preferences": "System Settings"],
        websites: ["google": "https://www.google.com", "youtube": "https://www.youtube.com", "gmail": "https://mail.google.com",
                   "google drive": "https://drive.google.com", "google docs": "https://docs.google.com", "google calendar": "https://calendar.google.com",
                   "google maps": "https://www.google.com/maps", "outlook mail": "https://outlook.live.com", "wikipedia": "https://www.wikipedia.org",
                   "github": "https://github.com", "reddit": "https://www.reddit.com", "amazon": amazon, "netflix": "https://www.netflix.com",
                   "linkedin": "https://www.linkedin.com", "instagram": "https://www.instagram.com", "facebook": "https://www.facebook.com",
                   "whatsapp web": "https://web.whatsapp.com", "x": "https://x.com", "twitch": "https://www.twitch.tv"],
        searches: ["google": "https://www.google.com/search?q={query}",
                   "duckduckgo": "https://duckduckgo.com/?q={query}",
                   "bing": "https://www.bing.com/search?q={query}",
                   "youtube": "https://www.youtube.com/results?search_query={query}",
                   "wikipedia": "https://en.wikipedia.org/w/index.php?search={query}",
                   "maps": "https://www.google.com/maps/search/{query}",
                   "images": "https://www.google.com/search?udm=2&q={query}",
                   "news": "https://news.google.com/search?q={query}",
                   "github": "https://github.com/search?q={query}",
                   "stack overflow": "https://stackoverflow.com/search?q={query}",
                   "reddit": "https://www.reddit.com/search/?q={query}",
                   "amazon": amazon + "/s?k={query}",
                   "spotify": "https://open.spotify.com/search/{query}",
                   "apple music": "https://music.apple.com/search?term={query}",
                   "soundcloud": "https://soundcloud.com/search?q={query}",
                   "twitch": "https://www.twitch.tv/search?term={query}",
                   "netflix": "https://www.netflix.com/search?q={query}",
                   "steam": "https://store.steampowered.com/search/?term={query}",
                   "imdb": "https://www.imdb.com/find/?q={query}",
                   "pinterest": "https://www.pinterest.com/search/pins/?q={query}"],
        defaultSearch: "google",
        hotkey: "")

    init(nicknames: [String: String], websites: [String: String], searches: [String: String],
         defaultSearch: String, hotkey: String) {
        self.nicknames = nicknames; self.websites = websites; self.searches = searches
        self.defaultSearch = defaultSearch; self.hotkey = hotkey
    }

    /// The theme in use, which the date decides if it follows the seasons.
    func theme(on date: Date = Date()) -> Theme {
        let chosen = Theme.named(theme, custom: customColor)
        guard followsSeasons else { return chosen }
        return Theme.named(Season.on(date, southern: southern).rawValue + (chosen.isDark ? "-night" : ""), custom: customColor)
    }
    func flower(on date: Date = Date()) -> Flower { Flower(rawValue: flower) ?? theme(on: date).flower }
    func drift(on date: Date = Date()) -> Drift { Drift(rawValue: drift) ?? theme(on: date).drift }

    /// Puts everything about colors, flowers and windows back, and nothing else.
    mutating func resetLook() {
        let d = Settings.standard
        theme = d.theme; customColor = d.customColor; backdrop = d.backdrop; panelOpacity = d.panelOpacity
        flower = d.flower; drift = d.drift; driftAmount = d.driftAmount; windowOpacity = d.windowOpacity
        textSize = d.textSize; roundedCorners = d.roundedCorners; backgroundFlower = d.backgroundFlower
        followsSeasons = d.followsSeasons; southern = d.southern
    }

    /// A hand-edited file may leave parts out; those fall back to the standard ones.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = Settings.standard
        nicknames = try c.decodeIfPresent([String: String].self, forKey: .nicknames) ?? d.nicknames
        websites = try c.decodeIfPresent([String: String].self, forKey: .websites) ?? d.websites
        searches = try c.decodeIfPresent([String: String].self, forKey: .searches) ?? d.searches
        defaultSearch = try c.decodeIfPresent(String.self, forKey: .defaultSearch) ?? d.defaultSearch
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? d.hotkey
        assistantName = try c.decodeIfPresent(String.self, forKey: .assistantName) ?? d.assistantName
        otherNames = try c.decodeIfPresent(String.self, forKey: .otherNames) ?? d.otherNames
        listensForName = try c.decodeIfPresent(Bool.self, forKey: .listensForName) ?? d.listensForName
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? d.theme
        customColor = try c.decodeIfPresent(String.self, forKey: .customColor) ?? d.customColor
        backdrop = min(max(try c.decodeIfPresent(Double.self, forKey: .backdrop) ?? d.backdrop, 0), 0.6)
        panelOpacity = min(max(try c.decodeIfPresent(Double.self, forKey: .panelOpacity) ?? d.panelOpacity, 0.15), 0.95)
        staysOnDesktop = try c.decodeIfPresent(Bool.self, forKey: .staysOnDesktop) ?? d.staysOnDesktop
        microphone = try c.decodeIfPresent(String.self, forKey: .microphone) ?? d.microphone
        micOn = try c.decodeIfPresent(Bool.self, forKey: .micOn) ?? d.micOn
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? d.pinned
        movesWhilePinned = try c.decodeIfPresent(Bool.self, forKey: .movesWhilePinned) ?? d.movesWhilePinned
        pinnedBlocksClicks = try c.decodeIfPresent(Bool.self, forKey: .pinnedBlocksClicks) ?? d.pinnedBlocksClicks
        flower = try c.decodeIfPresent(String.self, forKey: .flower) ?? d.flower
        drift = try c.decodeIfPresent(String.self, forKey: .drift) ?? d.drift
        driftAmount = min(max(try c.decodeIfPresent(Double.self, forKey: .driftAmount) ?? d.driftAmount, 0.25), 2)
        windowOpacity = min(max(try c.decodeIfPresent(Double.self, forKey: .windowOpacity) ?? d.windowOpacity, Theme.clearest), 1)
        textSize = (try? c.decodeIfPresent(TextSize.self, forKey: .textSize)) ?? d.textSize
        roundedCorners = try c.decodeIfPresent(Bool.self, forKey: .roundedCorners) ?? d.roundedCorners
        backgroundFlower = try c.decodeIfPresent(Bool.self, forKey: .backgroundFlower) ?? d.backgroundFlower
        followsSeasons = try c.decodeIfPresent(Bool.self, forKey: .followsSeasons) ?? d.followsSeasons
        southern = try c.decodeIfPresent(Bool.self, forKey: .southern) ?? d.southern
        opensWithF4 = try c.decodeIfPresent(Bool.self, forKey: .opensWithF4) ?? d.opensWithF4
        protectedApps = try c.decodeIfPresent([String].self, forKey: .protectedApps) ?? d.protectedApps
        talkShortcut = try c.decodeIfPresent(Bool.self, forKey: .talkShortcut) ?? d.talkShortcut
        welcomed = try c.decodeIfPresent(Bool.self, forKey: .welcomed) ?? d.welcomed
        routines = (try? c.decodeIfPresent([Routine].self, forKey: .routines)) ?? d.routines
        shortcuts = (try? c.decodeIfPresent([KeyBind].self, forKey: .shortcuts)) ?? d.shortcuts
        startupCommand = try c.decodeIfPresent(String.self, forKey: .startupCommand) ?? d.startupCommand
        startupUnattended = try c.decodeIfPresent(Bool.self, forKey: .startupUnattended) ?? d.startupUnattended
        keepsHistory = try c.decodeIfPresent(Bool.self, forKey: .keepsHistory) ?? d.keepsHistory
        guesses = try c.decodeIfPresent(Bool.self, forKey: .guesses) ?? d.guesses
        words = try c.decodeIfPresent([String: String].self, forKey: .words) ?? d.words
        usesAppleMusic = try c.decodeIfPresent(Bool.self, forKey: .usesAppleMusic) ?? d.usesAppleMusic
        tracksTime = try c.decodeIfPresent(Bool.self, forKey: .tracksTime) ?? d.tracksTime
        sounds = try c.decodeIfPresent(Bool.self, forKey: .sounds) ?? d.sounds
        polishes = try c.decodeIfPresent(Bool.self, forKey: .polishes) ?? d.polishes
        homeCity = try c.decodeIfPresent(String.self, forKey: .homeCity) ?? d.homeCity
        followsUp = try c.decodeIfPresent(Bool.self, forKey: .followsUp) ?? d.followsUp
        smallWhenCalled = try c.decodeIfPresent(Bool.self, forKey: .smallWhenCalled) ?? d.smallWhenCalled
        speaksReplies = try c.decodeIfPresent(Bool.self, forKey: .speaksReplies) ?? d.speaksReplies
        voice = try c.decodeIfPresent(String.self, forKey: .voice) ?? d.voice
        voiceSpeed = min(max(try c.decodeIfPresent(Double.self, forKey: .voiceSpeed) ?? d.voiceSpeed, 0.3), 0.7)
        snippets = try c.decodeIfPresent([Snippet].self, forKey: .snippets) ?? d.snippets
        clipboardOn = try c.decodeIfPresent(Bool.self, forKey: .clipboardOn) ?? d.clipboardOn
        pinnedClips = try c.decodeIfPresent([String].self, forKey: .pinnedClips) ?? d.pinnedClips
        focusApps = try c.decodeIfPresent([String].self, forKey: .focusApps) ?? d.focusApps
        voiceAsked = try c.decodeIfPresent(Bool.self, forKey: .voiceAsked) ?? d.voiceAsked
        var seen: Set<String> = []
        widgets = try c.decodeIfPresent([WidgetItem.Lenient].self, forKey: .widgets)?.compactMap(\.item).map {
            // Two widgets with one id would confuse the display.
            var w = $0
            if !seen.insert(w.id).inserted { w.id = UUID().uuidString; seen.insert(w.id) }
            return w
        } ?? d.widgets
    }
}

// MARK: - Files on disk

/// Commands are one JSON file each, so a command can be shared by sending its file.
final class Store {
    let root: URL
    var commandsFolder: URL { root.appendingPathComponent("Commands", isDirectory: true) }
    var settingsFile: URL { root.appendingPathComponent("settings.json") }

    private(set) var commands: [StoredCommand] = []
    private(set) var problems: [String] = []
    private(set) var settings = Settings.standard

    init(root: URL) { self.root = root }

    /// Creates the folder the first time. It starts empty: every command is the person's own.
    func prepare() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: commandsFolder.path) { return }
        try fm.createDirectory(at: commandsFolder, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: settingsFile.path) { try saveSettings(.standard) }
    }

    func reload() {
        problems = []
        commands = []
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(atPath: commandsFolder.path)) ?? [])
            .filter { $0.lowercased().hasSuffix(".json") && !$0.hasPrefix(".") }.sorted()
        for f in files {
            do {
                let data = try Data(contentsOf: commandsFolder.appendingPathComponent(f))
                commands.append(StoredCommand(file: f, command: try JSONDecoder().decode(Command.self, from: data)))
            } catch {
                problems.append("\(f): \(Store.explain(error))")
            }
        }
        if fm.fileExists(atPath: settingsFile.path) {
            do { settings = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: settingsFile)) }
            catch { problems.append("settings.json: \(Store.explain(error))") }
        }
    }

    @discardableResult
    func save(_ command: Command, file: String?) throws -> String {
        let name = file ?? freeFileName(for: command.name)
        try Store.encode(command).write(to: commandsFolder.appendingPathComponent(name), options: .atomic)
        return name
    }

    /// Replaced in tests, which shouldn't fill the Trash.
    var discard: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    /// Moves a command's file to the Trash. One that is already gone counts as deleted.
    func delete(_ file: String) throws {
        let url = commandsFolder.appendingPathComponent(file)
        if FileManager.default.fileExists(atPath: url.path) { try discard(url) }
        commands.removeAll { $0.file == file }
    }

    func saveSettings(_ s: Settings) throws {
        try Store.encode(s).write(to: settingsFile, options: .atomic)
        settings = s
    }

    private func freeFileName(for name: String) -> String {
        let kept = name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        let slug = kept.split(separator: "-").joined(separator: "-")
        let base = slug.isEmpty ? "command" : String(slug.prefix(60))
        var candidate = base + ".json", n = 2
        while FileManager.default.fileExists(atPath: commandsFolder.appendingPathComponent(candidate).path) {
            candidate = "\(base)-\(n).json"; n += 1
        }
        return candidate
    }

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(value)
    }

    static func explain(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return error.localizedDescription }
        switch e {
        case .keyNotFound(let key, _): return "\"\(key.stringValue)\" is missing"
        case .typeMismatch(_, let c), .valueNotFound(_, let c):
            return "\"\(c.codingPath.last?.stringValue ?? "file")\" has the wrong kind of value"
        case .dataCorrupted(let c):
            if c.codingPath.last?.stringValue == "do" {
                return "unknown step. Use one of: " + StepKind.allCases.map(\.rawValue).joined(separator: ", ")
            }
            return "not valid JSON. Check for a missing comma or quote"
        @unknown default: return "could not be read"
        }
    }
}

// MARK: - Understanding what was typed or said

struct AppEntry: Hashable {
    var name: String
    var path: String
}

struct Snippet: Codable, Hashable {
    var keyword: String
    var text: String
}

enum FileJob: Hashable, CaseIterable { case preview, open, reveal, copy, copyPath, trash }

/// Where to put a window.
enum WindowPlace: Hashable {
    case left, right, topLeft, topRight, bottomLeft, bottomRight, maximize, center, nextDisplay
    case top, bottom, leftThird, middleThird, rightThird, leftTwoThirds, rightTwoThirds, larger, smaller

    /// The new frame. `areas` are the usable parts of the displays, measured from the top left like the window.
    func frame(for w: CGRect, in areas: [CGRect]) -> CGRect? {
        guard !areas.isEmpty else { return nil }
        let middle = CGPoint(x: w.midX, y: w.midY)
        let i = areas.firstIndex { $0.contains(middle) } ?? 0, a = areas[i]
        let hw = (a.width / 2).rounded(), hh = (a.height / 2).rounded(), third = (a.width / 3).rounded()
        switch self {
        case .left: return CGRect(x: a.minX, y: a.minY, width: hw, height: a.height)
        case .right: return CGRect(x: a.minX + hw, y: a.minY, width: a.width - hw, height: a.height)
        case .topLeft: return CGRect(x: a.minX, y: a.minY, width: hw, height: hh)
        case .topRight: return CGRect(x: a.minX + hw, y: a.minY, width: a.width - hw, height: hh)
        case .bottomLeft: return CGRect(x: a.minX, y: a.minY + hh, width: hw, height: a.height - hh)
        case .bottomRight: return CGRect(x: a.minX + hw, y: a.minY + hh, width: a.width - hw, height: a.height - hh)
        case .maximize: return a
        case .top: return CGRect(x: a.minX, y: a.minY, width: a.width, height: hh)
        case .bottom: return CGRect(x: a.minX, y: a.minY + hh, width: a.width, height: a.height - hh)
        case .leftThird: return CGRect(x: a.minX, y: a.minY, width: third, height: a.height)
        case .middleThird: return CGRect(x: a.minX + third, y: a.minY, width: a.width - 2 * third, height: a.height)
        case .rightThird: return CGRect(x: a.maxX - third, y: a.minY, width: third, height: a.height)
        case .leftTwoThirds: return CGRect(x: a.minX, y: a.minY, width: a.width - third, height: a.height)
        case .rightTwoThirds: return CGRect(x: a.minX + third, y: a.minY, width: a.width - third, height: a.height)
        case .larger, .smaller:
            // Grows around its middle, but stays on the display.
            let by = self == .larger ? 1.2 : 1 / 1.2
            let width = min(max(w.width * by, 200), a.width).rounded(), height = min(max(w.height * by, 150), a.height).rounded()
            return CGRect(x: min(max(w.midX - width / 2, a.minX), a.maxX - width).rounded(), y: min(max(w.midY - height / 2, a.minY), a.maxY - height).rounded(), width: width, height: height)
        case .center:
            let width = min(w.width, a.width), height = min(w.height, a.height)
            return CGRect(x: (a.midX - width / 2).rounded(), y: (a.midY - height / 2).rounded(), width: width, height: height)
        case .nextDisplay:
            guard areas.count > 1 else { return nil }
            // Keeps its share of the display.
            let b = areas[(i + 1) % areas.count], fx = b.width / a.width, fy = b.height / a.height
            return CGRect(x: (b.minX + (w.minX - a.minX) * fx).rounded(), y: (b.minY + (w.minY - a.minY) * fy).rounded(),
                          width: min(w.width * fx, b.width).rounded(), height: min(w.height * fy, b.height).rounded())
        }
    }

    var label: String {
        switch self {
        case .left: return "Move the window to the left half"
        case .right: return "Move the window to the right half"
        case .topLeft: return "Move the window to the top left"
        case .topRight: return "Move the window to the top right"
        case .bottomLeft: return "Move the window to the bottom left"
        case .bottomRight: return "Move the window to the bottom right"
        case .maximize: return "Fill the screen with the window"
        case .center: return "Center the window"
        case .nextDisplay: return "Move the window to the next display"
        case .top: return "Move the window to the top half"
        case .bottom: return "Move the window to the bottom half"
        case .leftThird: return "Move the window to the left third"
        case .middleThird: return "Move the window to the middle third"
        case .rightThird: return "Move the window to the right third"
        case .leftTwoThirds: return "Move the window to the left two thirds"
        case .rightTwoThirds: return "Move the window to the right two thirds"
        case .larger: return "Make the window larger"
        case .smaller: return "Make the window smaller"
        }
    }
}

/// The tools that show a list or work on something found.
enum Tool: Hashable {
    /// Copies text; the second part is what to call it.
    case copy(String, String)
    case snippets
    case clipboard(String)
    case clearClipboard
    case clipboardSwitch(Bool)
    case pinClip(String, Bool)
    case forgetClip(String)
    case focus(Double)
    case endFocus
    case translate(String, String)
    case emoji(String)
    case calendar
    case screenshots
    case window(WindowPlace)
    case windows(String)
    case raise(Int32, Int, String)
    case file(FileJob, String)
    case bookmarks(String)
    case define(String)
    case spotify(String)
    case spotifyApp(MediaKey)
    case passwords(String)
    case terminal(String)
    case largeType(String)
    case history
    case clearHistory
    case remind(Reminder)
    case briefing
    case screenText
    case routines
    case speakReplies(Bool)
    case stopSpeaking
    case tellTime
    case tellDate
    case battery
    case chance(Chance)
    /// A page of System Settings: its name and address.
    case pane(String, String)
    case teachVoice
    case versions
    case deleteCommand(StoredCommand)
    case ability(Ability)
}

enum Chance: Hashable { case coin, dice, number(Int, Int) }

enum MediaKey: Hashable { case playPause, next, previous }

/// Things done to the Mac itself.
enum SystemCommand: Hashable {
    case changeVolume(Int)
    case setVolume(Int)
    case mute(Bool)
    case media(MediaKey)
    case screenshot
    case lock
    case sleep
    case brightness(Bool)
    case hideAll
    case scroll(Int)
    /// No app means the one in front.
    case hideApp(AppEntry?)
    case minimize(AppEntry?)
    case mic(Bool)
    case pin(Bool)
}

enum Action: Hashable {
    case tool(Tool)
    case system(SystemCommand)
    case openApp(AppEntry)
    case closeApp(AppEntry)
    case forceQuit(AppEntry)
    case closeAll
    case openURL(URL)
    case openPath(String)
    case findFiles(String)
    case showVideos(String)
    case click(ClickPlan)
    case clickText(String, ClickKind)
    case clickPicker
    case quitSelf
    case runCommand(StoredCommand, query: String)
    /// The same with its blanks answered.
    case runFilled(StoredCommand, query: String, values: [String: String])
    case manage
    case newCommand
    case notFound(String)
}

struct Suggestion: Hashable, Identifiable {
    var title: String
    var detail: String
    var symbol: String
    var actions: [Action]
    /// Tells apart entries that look the same, such as two windows with one title.
    var key = ""
    var id: String { title + "|" + detail + "|" + key }
}

/// Making a pattern takes far longer than using it, and the same ones are used at every key press.
enum Patterns {
    private static let lock = NSLock()
    private static var made: [String: NSRegularExpression] = [:]
    static func whole(_ pattern: String) -> NSRegularExpression? {
        lock.lock(); defer { lock.unlock() }
        if let re = made[pattern] { return re }
        // Some patterns hold a name that was typed, so they can't be kept for ever.
        if made.count > 2000 { made = [:] }
        let re = try? NSRegularExpression(pattern: "^(?:" + pattern + ")$", options: .caseInsensitive)
        made[pattern] = re
        return re
    }
}

struct Interpreter {
    var apps: [AppEntry]
    var running: [AppEntry]
    var commands: [StoredCommand]
    var settings: Settings
    var home: String = NSHomeDirectory()
    /// The name of the app in front, asked for only when it is needed.
    var front: () -> String = { "" }

    private enum Verb { case open, close, force, find, visit }
    private static let verbs: [(String, Verb)] = [
        ("force quit", .force), ("force close", .force),
        ("open up", .open), ("switch to", .open), ("open", .open), ("launch", .open), ("start", .open), ("run", .open),
        ("close", .close), ("quit", .close), ("exit", .close),
        ("find files named", .find), ("find files", .find), ("find file", .find), ("find", .find),
        ("go to", .visit), ("visit", .visit)]
    private static let folders = ["trash": ".Trash", "bin": ".Trash", "downloads": "Downloads", "desktop": "Desktop", "documents": "Documents",
                                  "movies": "Movies", "music folder": "Music", "pictures": "Pictures"]

    // MARK: Text helpers

    static func clean(_ raw: String) -> String {
        var t = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let l = t.last, ".!?,".contains(l) { t.removeLast() }
        while let lead = ["please ", "hey ", "can you ", "could you "].first(where: { t.lowercased().hasPrefix($0) }) { t = String(t.dropFirst(lead.count)) }
        if t.lowercased().hasSuffix(" please") { t = String(t.dropLast(7)) }
        return t
    }

    /// What was said after one of the assistant's names, "" if only the name was said, or nil if it wasn't said.
    static func afterName(_ raw: String, names: [String]) -> String? { findName(raw, names: names)?.rest }

    /// The same, with the number of the word where the name starts. Looks from the word `from` on.
    static func findName(_ raw: String, names: [String], from: Int = 0) -> (at: Int, rest: String)? {
        let wanted = Set(spellings(of: names))
        guard let longest = wanted.map(\.count).max() else { return nil }
        let words = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        for i in words.indices.dropFirst(max(from, 0)) {
            // Speech recognition may split a name into several words.
            var joined = ""
            for j in i..<min(i + 4, words.count) {
                joined += squash(words[j])
                if wanted.contains(where: { joined == $0 || (joined == $0 + "s" && !$0.hasSuffix("ie")) }) { return (i, clean(words[(j + 1)...].joined(separator: " "))) }
                if joined.count > longest { break }
            }
        }
        return nil
    }

    /// Speech recognition picks one of several spellings of a common name, so all of them count.
    private static let sameSound = [["lily", "lilly", "lillie", "lilie", "lili"]]
    static func spellings(of names: [String]) -> [String] {
        names.map(squash).filter { !$0.isEmpty }.flatMap { n in sameSound.first { $0.contains(n) } ?? [n] }
    }

    /// Words among the last few that could be a misheard name, such as "Lilith" or "Billy". Only the sound can tell.
    static func nearName(_ raw: String, names: [String]) -> String? {
        let words = raw.split(whereSeparator: \.isWhitespace).map(String.init), wanted = names.map(squash).filter { $0.count >= 3 }
        for i in words.indices.dropFirst(max(words.count - 8, 0)) {
            var said: [String] = []
            for j in i..<min(i + 3, words.count) {
                said.append(words[j])
                let joined = squash(said.joined())
                if joined.count >= 2, wanted.contains(where: { joined.first == $0.first && distance(joined, $0) <= max($0.count / 3, 1) }) { return said.joined(separator: " ") }
            }
        }
        return nil
    }

    /// Cleans the text and drops the assistant's name from the front, for "Lily, open OBS".
    func prepare(_ raw: String) -> String {
        let text = Interpreter.clean(raw), names = settings.names
        // Only at the very front. The rest may mention it.
        guard let found = Interpreter.findName(text, names: names), found.at == 0 else { return text }
        return found.rest
    }

    /// Lowercase letters and digits only, so "Mine craft" equals "Minecraft".
    static func squash(_ s: String) -> String {
        String(s.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    private static func after(_ prefix: String, in text: String) -> String? {
        guard text.lowercased().hasPrefix(prefix + " "), text.count > prefix.count + 1 else { return nil }
        return String(text.dropFirst(prefix.count + 1))
    }

    private static func leadingVerb(_ text: String) -> (Verb, String)? {
        for (word, verb) in verbs { if let rest = after(word, in: text) { return (verb, rest) } }
        return nil
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty || y.isEmpty { return max(x.count, y.count) }
        var row = Array(0...y.count)
        for i in 1...x.count {
            var previous = row[0]; row[0] = i
            for j in 1...y.count {
                let old = row[j]
                row[j] = min(old + 1, row[j - 1] + 1, previous + (x[i - 1] == y[j - 1] ? 0 : 1))
                previous = old
            }
        }
        return row[y.count]
    }

    // MARK: Matching apps

    static func score(_ wanted: String, _ name: String) -> Int {
        let w = squash(wanted), n = squash(name)
        if w.isEmpty || n.isEmpty { return 0 }
        if w == n { return 100 }
        if n.hasPrefix(w) { return 85 }
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        for i in words.indices.dropFirst() where words[i...].joined().hasPrefix(w) { return 75 }
        if words.count > 1, w.count > 1, words.compactMap(\.first).map(String.init).joined() == w { return 70 }
        let allowed = w.count >= 7 ? 2 : (w.count >= 4 ? 1 : 0)
        if allowed > 0, distance(w, n) <= allowed { return 50 }
        return 0
    }

    func matches(_ wanted: String, in list: [AppEntry], atLeast: Int = 1) -> [(AppEntry, Int)] {
        let key = Interpreter.squash(wanted)
        let real = settings.nicknames.first { Interpreter.squash($0.key) == key }?.value
        return list.map { app -> (AppEntry, Int) in
            let nick = real.map { Interpreter.squash($0) == Interpreter.squash(app.name) } ?? false
            return (app, nick ? 101 : Interpreter.score(wanted, app.name))
        }
        .filter { $0.1 >= atLeast }
        .sorted { ($1.1, $0.0.name.count, $0.0.name) < ($0.1, $1.0.name.count, $1.0.name) }
    }

    // MARK: Websites and searches

    static func fill(_ template: String, _ query: String, _ values: [String: String] = [:]) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let q = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let safe = values.mapValues { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        return URL(string: Blanks.fill(template, safe.merging(["query": q]) { $1 }))
    }

    static func website(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.contains(" ") { return nil }
        let lower = t.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return URL(string: t) }
        let host = lower.split(whereSeparator: { "/?#:".contains($0) }).first.map(String.init) ?? ""
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, !parts.contains(where: \.isEmpty), let tld = parts.last,
              tld.count >= 2, tld.allSatisfy(\.isLetter) else { return nil }
        return URL(string: "https://" + t)
    }

    private func savedSite(_ text: String) -> URL? {
        let key = Interpreter.squash(text)
        return settings.websites.first { Interpreter.squash($0.key) == key }.flatMap { URL(string: $0.value) }
    }

    func searchURL(_ query: String, engine: String? = nil) -> URL? {
        let template = settings.searches[engine ?? settings.defaultSearch] ?? Settings.standard.searches["google"]!
        return Interpreter.fill(template, query)
    }

    static func videosURL(_ topic: String) -> URL? {
        fill("https://www.youtube.com/results?search_query={query}", topic)
    }

    /// "top videos about redstone", "show me redstone videos"
    static func videoTopic(_ text: String) -> String? {
        for pattern in ["^(?:show me |play |search for |search |find )?(?:the )?(?:top |best )?(?:youtube )?videos (?:about|on|of|for|from) (.+)$",
                        "^(?:show me |search for |search |find )?(?:the )?(?:top|best) (?:youtube )?(.+?) videos(?: on youtube)?$",
                        "^show me (.+?)(?: youtube)? videos(?: on youtube)?$"] {
            guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let r = Range(m.range(at: 1), in: text) else { continue }
            return String(text[r])
        }
        return nil
    }

    /// Names that are also everyday words, so they need "for", "of" or "about" after them.
    private static let everyday: Set<String> = ["images", "news", "maps", "steam", "amazon"]
    private static let sameAs = ["google images": "images", "google maps": "maps", "google news": "news", "pictures": "images", "photos": "images", "stackoverflow": "stack overflow",
                                 "the news": "news", "wiki": "wikipedia", "yt": "youtube", "you tube": "youtube", "sound cloud": "soundcloud", "duck duck go": "duckduckgo", "the web": "", "the internet": ""]

    /// Every way to name a search place, longest first, with the place it means.
    private var engines: [(said: String, key: String)] {
        let own = settings.searches.keys.filter { !$0.isEmpty }.map { ($0.lowercased(), $0) }
        let more = Interpreter.sameAs.compactMap { word, key -> (String, String)? in
            let key = key.isEmpty ? settings.defaultSearch : key
            return settings.searches[key] == nil || settings.searches[word] != nil ? nil : (word, key)
        }
        return (own + more).sorted { ($1.0.count, $0.0) < ($0.0.count, $1.0) }.map { (said: $0.0, key: $0.1) }
    }

    private func parseSearch(_ text: String) -> (query: String, engine: String)? {
        let engines = engines, lower = text.lowercased()
        for (l, key) in engines {
            for p in ["search \(l) for", "search on \(l) for", "look on \(l) for", "look up on \(l)", "search \(l)", "search on \(l)", "\(l) search for", "\(l) search", "\(l) for", "\(l) of", "\(l) about"] {
                if let q = Interpreter.after(p, in: text) { return (q, key) }
            }
            // "steam support center" is an app, and "news of the world" is not a wish to search.
            if !Interpreter.everyday.contains(l), let q = Interpreter.after(l, in: text), matches(text, in: apps, atLeast: 85).isEmpty { return (q, key) }
        }
        func split(_ q: String) -> (String, String)? {
            for (l, key) in engines {
                for tail in [" on \(l)", " in \(l)", " from \(l)", " using \(l)", " with \(l)"] where q.lowercased().hasSuffix(tail) && (tail.hasPrefix(" on") || !Interpreter.everyday.contains(l)) {
                    return (String(q.dropLast(tail.count)), key)
                }
            }
            return nil
        }
        for p in ["search the web for", "search the internet for", "search up", "search for", "search", "look up", "google"] {
            guard let q = Interpreter.after(p, in: text) else { continue }
            return split(q) ?? (q, settings.defaultSearch)
        }
        // These only search when a place is named, because "find", "play" and "watch" mean other things too.
        for p in ["look for", "show me", "find me", "find", "play me", "play", "watch", "listen to", "get", "buy", "shop for", "put on"] {
            if let q = Interpreter.after(p, in: text), let s = split(q) { return s }
        }
        if Interpreter.leadingVerb(text) == nil, !["turn", "log", "sign", "what's", "what", "whats", "i", "i'm", "go", "click", "press", "tap", "continue", "pause", "resume"].contains(lower.split(separator: " ").first.map(String.init) ?? ""),
           let s = split(text) { return s }
        return nil
    }

    /// The thing to do for a search in one of the places. YouTube and Spotify have their own.
    func search(_ query: String, in place: String) -> Action? {
        switch place {
        case "youtube": return .showVideos(query)
        case "spotify": return .tool(.spotify(query))
        default: return searchURL(query, engine: place).map { .openURL($0) }
        }
    }

    static func placeName(_ key: String) -> String {
        ["youtube": "YouTube", "github": "GitHub", "duckduckgo": "DuckDuckGo", "imdb": "IMDb", "soundcloud": "SoundCloud", "maps": "Google Maps", "images": "Google Images", "news": "Google News",
         "apple music": "Apple Music", "stack overflow": "Stack Overflow"][key] ?? key.prefix(1).uppercased() + key.dropFirst()
    }

    /// The search places for words that aren't an instruction, the likeliest first.
    func placeOrder(_ text: String) -> [String] {
        let t = " " + text.lowercased() + " "
        func has(_ words: [String]) -> Bool { words.contains { t.contains(" \($0) ") || t.contains(" \($0)s ") } }
        var first: [String] = []
        if has(["near me", "nearby", "restaurant", "directions", "route", "how far", "where is", "address"]) { first = ["maps"] }
        else if has(["song", "music", "album", "playlist", "remix", "soundtrack", "lofi", "lo-fi", "ost", "podcast"]) { first = ["spotify", "youtube"] }
        else if has(["video", "trailer", "tutorial", "gameplay", "walkthrough", "clip", "speedrun", "vlog", "livestream"]) { first = ["youtube"] }
        else if has(["news", "headline"]) { first = ["news"] }
        else if has(["price", "buy", "cheap", "cheapest", "for sale"]) { first = [settings.defaultSearch, "amazon"] }
        else if has(["picture", "photo", "image", "wallpaper"]) { first = ["images"] }
        else if has(["who is", "who was", "what is", "what are", "history of"]) { first = [settings.defaultSearch, "wikipedia"] }
        var out: [String] = []
        for p in first + [settings.defaultSearch, "youtube", "spotify", "wikipedia", "reddit", "maps", "amazon"] where settings.searches[p] != nil && !out.contains(p) { out.append(p) }
        return out
    }

    func places(for text: String) -> [Suggestion] {
        placeOrder(text).compactMap { p in
            guard let a = search(text, in: p) else { return nil }
            if case .openURL = a { return Suggestion(title: "Search \(Interpreter.placeName(p)) for \u{201C}\(text)\u{201D}", detail: Interpreter.placeName(p), symbol: "magnifyingglass", actions: [a]) }
            return describe([a])
        }
    }

    /// The place named in an answer to "Where should I look?", such as "on Spotify" or "YouTube please".
    func placeAnswer(_ raw: String) -> String? {
        guard let g = Interpreter.groups("(?:(?:search|look|try|use|check|find it|play it)(?: it)? )?(?:on |in |with )?(?:the )?(.+)", prepare(raw)) else { return nil }
        let said = Interpreter.squash(g[1])
        return engines.first { let e = Interpreter.squash($0.said); return e == said || e == "the" + said }?.key
    }

    /// "the second one", "number 3"
    static func numberAnswer(_ raw: String) -> Int? {
        let words = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "one": 1, "two": 2, "to": 2, "three": 3, "four": 4, "for": 4, "five": 5, "six": 6, "seven": 7]
        if let g = groups("(?:the )?(first|second|third|fourth|fifth|sixth|seventh)(?: one)?", clean(raw)) ?? groups("(?:number|option) ([a-z]+|[1-9])", clean(raw)) { return Int(g[1]) ?? words[g[1].lowercased()] }
        return nil
    }

    /// What someone tried to open that isn't on this Mac, to look for elsewhere.
    func missingThing(_ raw: String) -> String? {
        guard case .notFound(let name)? = parse(raw)?.first, parse(raw)?.count == 1, let (verb, _) = Interpreter.leadingVerb(prepare(raw)), verb == .open || verb == .visit else { return nil }
        return name
    }

    // MARK: Custom commands

    func customMatch(_ text: String) -> (StoredCommand, String)? {
        // Which app is in front only matters when some command belongs to one. Those go before the ones for everywhere.
        var commands = self.commands
        if commands.contains(where: { $0.command.app != nil }) {
            let now = front()
            commands = commands.filter { $0.command.app != nil && $0.command.fits(now) } + commands.filter { $0.command.app == nil }
        }
        for c in commands {
            for p in c.command.phrases + [c.command.name] where !p.contains("{query}") {
                let key = Interpreter.squash(Blanks.fill(p, Dictionary(Blanks.names(in: p).map { ($0, "") }, uniquingKeysWith: { a, _ in a })))
                if !key.isEmpty, key == Interpreter.squash(text) { return (c, "") }
            }
        }
        let lower = text.lowercased()
        for c in commands {
            for p in c.command.phrases {
                guard let r = p.range(of: "{query}") else { continue }
                let head = p[..<r.lowerBound].lowercased(), tail = p[r.upperBound...].lowercased()
                if head.isEmpty && tail.isEmpty { continue }
                guard lower.count > head.count + tail.count, lower.hasPrefix(head), lower.hasSuffix(tail) else { continue }
                let q = text.dropFirst(head.count).dropLast(tail.count).trimmingCharacters(in: .whitespaces)
                if !q.isEmpty { return (c, q) }
            }
        }
        return nil
    }

    // MARK: Main entry points

    /// Turns a sentence into actions, or nil when it isn't an instruction.
    /// The words as they are, and if they mean nothing, the plainest way to say the same.
    func parse(_ raw: String) -> [Action]? {
        Interpreter.once(raw) { understand(raw) }
    }

    /// Taking a sentence apart asks about the same pieces again and again. Each is worked out once per sentence, and then
    /// forgotten, because the apps, the commands and the time may be different the next time.
    private final class Pieces { var known: [String: [Action]?] = [:] }
    private static func once(_ raw: String, _ work: () -> [Action]?) -> [Action]? {
        let here = Thread.current.threadDictionary, key = "lily.pieces"
        if let p = here[key] as? Pieces {
            if let a = p.known[raw] { return a }
            let a = work()
            p.known[raw] = .some(a)
            return a
        }
        return remembering { once(raw, work) }
    }
    private static func remembering<T>(_ work: () -> T) -> T {
        let here = Thread.current.threadDictionary, key = "lily.pieces"
        guard here[key] == nil else { return work() }
        here[key] = Pieces()
        defer { here.removeObject(forKey: key) }
        return work()
    }

    private func understand(_ raw: String) -> [Action]? {
        // "In 10 minutes open Notes and mute" waits with both, instead of muting at once.
        let whole = prepare(raw)
        if Interpreter.groups("(?:in|after) (?:\(Span.pattern))(?: from now)?,? .+", whole) != nil, let j = LaterJob.parse(whole, self) { return [.tool(.ability(.later(j)))] }
        // "type hello and press return": the key is pressed, not written.
        if let g = Interpreter.groups("((?:type|write|enter|insert) .+?),? (?:and |then |and then )((?:press|hit) (?:the )?(?:return|enter|tab|space|escape|send)(?: key)?(?: twice)?|send(?: it)?)", whole), let a = parsePlainly(g[1]), a.count == 1, case .tool(.ability(.type)) = a[0],
           let b = parsePlainly(g[2].lowercased().hasPrefix("send") ? "press return" : g[2].replacingOccurrences(of: "hit ", with: "press ")) { return a + b }
        if let a = elsewhere(whole) ?? elsewhere(Phrasing.strip(whole)) { return [.tool(.ability(a))] }
        if let j = LaterJob.repeated(whole, self) ?? LaterJob.repeated(Phrasing.strip(whole), self) { return [.tool(.ability(.later(j)))] }
        // "open Notes then set a timer": what comes after "then" is another thing to do.
        if let two = compound(raw, [", and then ", " and then ", ", then ", " then "]) { return two }
        // "Open YouTube and search for cats": the search belongs on the site that was just opened.
        if let g = Interpreter.groups("(?:open|go to|visit) (youtube|google|wikipedia|reddit|amazon|github|spotify|maps|google maps)(?:,? and|,)? (?:search(?: for)?|look for|look up|find) (.+)", Phrasing.strip(whole)), let a = parsePlainly("search \(g[1]) for \(g[2])") { return a }
        let first = parsePlainly(raw)
        if let first, !first.contains(where: { if case .notFound = $0 { return true }; return false }) { return first }
        for other in Phrasing.others(prepare(raw)) {
            if let a = parsePlainly(other) ?? times(other), !a.contains(where: { if case .notFound = $0 { return true }; return false }) { return a }
        }
        if let two = compound(raw, [", and ", " and ", ", ", " & "]) { return two }
        if first == nil || first?.contains(where: { if case .notFound = $0 { return true }; return false }) == true {
            let text = prepare(raw)
            if let j = LaterJob.parse(text, self) { return [.tool(.ability(.later(j)))] }
            if let a = times(text) { return a }
            if let a = unpunctuated(text) { return a }
        }
        if let q = Ability.question(Phrasing.strip(prepare(raw))) { return [.tool(.ability(q))] }
        // A guess that led nowhere isn't worth mentioning, but "could you open Blorp" is an order.
        return first ?? parsePlainly(Phrasing.strip(prepare(raw)))
    }

    /// "next song 3 times"
    /// "open YouTube in Safari", "search for cats in Firefox", "open this page in Chrome"
    private func elsewhere(_ text: String) -> Ability? {
        guard let g = Interpreter.groups("((?:open|go to|visit|search|look up|google|show|find) .+?) (?:in|with|using) (?:the |my )?(safari|(?:google )?chrome|firefox|(?:microsoft )?edge|brave|arc|opera|vivaldi|orion|duckduckgo|zen)(?: browser)?", text),
              let app = matches(g[2], in: apps, atLeast: 80).first?.0 else { return nil }
        if Interpreter.groups("(?:open|show) (?:(?:this|that|the) (?:web ?)?(?:page|site|website|link|tab|article)|this|it)(?: again)?", g[1]) != nil { return .openIn(nil, app) }
        guard let a = parsePlainly(g[1]), a.count == 1, case .openURL(let u) = a[0], ["http", "https"].contains(u.scheme ?? "") else { return nil }
        return .openIn(u, app)
    }

    private func times(_ text: String) -> [Action]? {
        guard let g = Interpreter.groups("(.+?),? (twice|[a-z0-9]+ times)", text), let once = parsePlainly(g[1]), once.count == 1, once.allSatisfy(\.repeats) else { return nil }
        let n = g[2].lowercased() == "twice" ? 2 : SpokenNumber.parse(String(g[2].dropLast(6))) ?? 0
        return (1...20).contains(n) ? Array(repeating: once[0], count: n) : nil
    }

    /// Nobody says the commas in "open Notes, Safari and Mail". Only names that fit exactly are taken apart.
    private func unpunctuated(_ text: String) -> [Action]? {
        guard let g = Interpreter.groups("(open|launch|start|close|quit) (.+)", text) else { return nil }
        let words = g[2].replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init).filter { $0.lowercased() != "and" }
        guard (2...12).contains(words.count) else { return nil }
        let closing = ["close", "quit"].contains(g[1].lowercased())
        var out: [Action] = [], at = 0
        while at < words.count {
            var hit: Action?, used = 0
            for n in stride(from: min(4, words.count - at), through: 1, by: -1) {
                let name = words[at..<(at + n)].joined(separator: " ")
                if let a = matches(name, in: closing ? running : apps, atLeast: 100).first?.0 ?? (closing ? matches(name, in: apps, atLeast: 100).first?.0 : nil) { hit = closing ? .closeApp(a) : .openApp(a) }
                else if !closing, let u = savedSite(name) { hit = .openURL(u) }
                if hit != nil { used = n; break }
            }
            guard let hit else { return nil }
            out.append(hit); at += used
        }
        return out.count > 1 ? out : nil
    }

    /// Two things in one sentence, if both halves mean something by themselves.
    private func compound(_ raw: String, _ joins: [String]) -> [Action]? {
        let text = prepare(raw), low = text.lowercased()
        guard text.count < 300, joins.contains(where: { low.contains($0) }), verbatim(raw) == nil, Teaching.parse(text, self) == nil, RoutineJob.parse(text, self) == nil, TriggerJob.parse(text, self) == nil, customMatch(text) == nil else { return nil }
        func clear(_ a: [Action]?) -> [Action]? {
            guard let a, !a.contains(where: {
                switch $0 {
                case .notFound, .tool(.ability(.ask)), .tool(.ability(.about)), .tool(.ability(.teach)): return true
                default: return false
                }
            }) else { return nil }
            return a
        }
        // More than this in one breath is a story, not a list of things to do.
        guard joins.reduce(0, { $0 + low.components(separatedBy: $1).count - 1 }) <= 10 else { return nil }
        for join in joins {
            var from = text.startIndex
            while let r = text.range(of: join, options: .caseInsensitive, range: from..<text.endIndex) {
                from = r.upperBound
                let first = String(text[..<r.lowerBound]), second = String(text[r.upperBound...])
                guard let left = clear(parse(first)) else { continue }
                // "set volume to 30 and brightness to 50": the verb is said once.
                guard let right = clear(parse(second)) ?? Interpreter.groups("(set|(?:turn|switch) (?:on|off|up|down)|mute|hide|show|start|stop) .+", first).flatMap({ clear(parse($0[1] + " " + second)) }) else { continue }
                // These hold somebody's own words, which may well say "and then".
                if left.contains(where: {
                    switch $0 {
                    case .tool(.remind), .tool(.translate), .tool(.define), .tool(.ability(.list(.add))), .tool(.ability(.write)), .tool(.ability(.type)): return true
                    default: return false
                    }
                }) { continue }
                return left + right
            }
        }
        return nil
    }

    /// The name of an app or a website by itself: "Lily, Netflix".
    func bareName(_ raw: String) -> [Action]? {
        let text = prepare(raw), key = Interpreter.squash(text)
        guard key.count > 1, text.split(separator: " ").count <= 4, parse(text) == nil else { return nil }
        if let app = matches(text, in: apps, atLeast: 100).first?.0 { return [.openApp(app)] }
        return settings.websites.first { Interpreter.squash($0.key) == key }.flatMap { URL(string: $0.value) }.map { [.openURL($0)] }
    }

    private func parsePlainly(_ raw: String) -> [Action]? {
        let text = prepare(raw)
        if text.isEmpty { return nil }
        if let (c, q) = customMatch(text) { return [.runCommand(c, query: q)] }
        if let j = WordJob.parse(text) { return [.tool(.ability(.words(j)))] }
        if let j = RoutineJob.parse(text, self) { return [.tool(.ability(.routine(j)))] }
        if let t = Teaching.parse(text, self) { return [.tool(.ability(.teach(t)))] }
        if let j = TriggerJob.parse(text, self) { return [.tool(.ability(.trigger(j)))] }
        // These keep every character as it was typed.
        if let j = InsertJob.parse(text), !settings.snippets.contains(where: { InsertJob.mine("my " + $0.keyword.lowercased()) == j }) { return [.tool(.ability(.insert(j)))] }
        if let e = SpokenEmoji.parse(text) { return [.tool(.ability(.type(e)))] }
        if let t = verbatim(raw) { return [.tool(t)] }
        switch text.lowercased() {
        case "help", "commands", "edit commands", "manage commands", "settings", "your settings", "open your settings", "lily settings", "open lily settings", "customize", "open customize": return [.manage]
        case "new command", "add command", "add a command": return [.newCommand]
        case "custom click", "custom clicks", "set up clicks", "new clicks": return [.clickPicker]
        case "turn off", "turn yourself off", "shut yourself down", "quit lily", "close lily": return [.quitSelf]
        case "close everything", "close all apps", "close all", "quit everything", "quit all apps": return [.closeAll]
        default: break
        }
        // "Restart Safari" and "Safari is frozen", only for names that fit an app well.
        if let g = Interpreter.groups("(?:restart|relaunch|reboot|quit and reopen|close and reopen) (?:the )?(.+?)(?: app)?", text), let app = matches(g[1], in: apps, atLeast: 90).first?.0 { return [.tool(.ability(.relaunch(app)))] }
        if let g = Interpreter.groups("(?:the )?(.+?)(?: app)? (?:is|has|isn't|is not|won't|keeps) (?:frozen|frozen up|stuck|not responding|responding|crashed|hanging|hung|hanging up|close|quit)(?: again)?", text.replacingOccurrences(of: "\u{2019}", with: "'")),
           text.range(of: "is responding|has close|has quit|keeps (?:close|quit)|is close|is quit", options: [.regularExpression, .caseInsensitive]) == nil, let app = matches(g[1], in: running, atLeast: 90).first?.0 { return [.forceQuit(app)] }
        // Taking the wrong one out would be worse than none, so the name has to fit exactly.
        if let g = Interpreter.groups("(?:delete|remove) (?:the |my )?command (?:called |named )?(.+)|(?:delete|remove) (?:the |my )?(.+) command", text) {
            let name = g[1].isEmpty ? g[2] : g[1], key = Interpreter.squash(name)
            let c = commands.first { Interpreter.squash($0.command.name) == key } ?? commands.first { $0.command.phrases.contains { Interpreter.squash($0) == key } }
            return [c.map { .tool(.deleteCommand($0)) } ?? .notFound(name)]
        }
        if let q = Interpreter.groups("(?:get |show (?:me )?)?directions to (.+)|navigate (?:me )?to (.+)|how do i get to (.+)", text)?.dropFirst().first(where: { !$0.isEmpty }),
           let u = Interpreter.fill("https://www.google.com/maps/dir/?api=1&destination={query}", q) { return [.openURL(u)] }
        if let action = systemAction(text) { return [action] }
        if let tool = toolAction(text) { return [.tool(tool)] }
        if let topic = Interpreter.videoTopic(text) { return [.showVideos(topic)] }
        // "play Hades" with that game on the Mac starts it. Otherwise it is music.
        let played = Interpreter.groups("(?:play|put on|listen to) (?:me |some |the (?:song|album|game) |the )?(.+)", text)?[1]
        if let played, let game = matches(played, in: apps, atLeast: 85).first?.0 { return [.openApp(game)] }
        // "search Spotify" with nothing to look for opens it.
        if let g = Interpreter.groups("(?:search|look) (?:on |in |up )?(.+)", text), let place = engines.first(where: { $0.said == g[1].lowercased() })?.key {
            if let app = matches(place, in: apps, atLeast: 100).first?.0 { return [.openApp(app)] }
            if let u = settings.websites[place].flatMap({ URL(string: $0) }) ?? searchURL("", engine: place).flatMap({ URL(string: "https://\($0.host ?? "")") }) { return [.openURL(u)] }
        }
        if let s = parseSearch(text), let a = search(s.query, in: s.engine) { return [a] }
        if let played, settings.usesAppleMusic { return [.tool(.ability(.music(MusicJob.plain(played))))] }
        if let played { return [settings.searches["spotify"] == nil ? .showVideos(played) : .tool(.spotify(played))] }
        if let plan = ClickParser.parse(text) { return [.click(plan)] }
        if let cut = Interpreter.firstJoin(text), let plan = ClickParser.parse(String(text[..<cut.lowerBound])),
           let next = parse(String(text[cut.upperBound...])) { return [.click(plan)] + next }
        if let (words, kind) = ClickParser.parseText(text) {
            // "click Save and open OBS" is two things, but "click Save and Quit" is one button.
            if let cut = Interpreter.firstJoin(text), let (first, k) = ClickParser.parseText(String(text[..<cut.lowerBound])),
               let next = parse(String(text[cut.upperBound...])) { return [.clickText(first, k)] + next }
            return [.clickText(words, kind)]
        }
        if let g = Interpreter.groups("find (?:me )?(?:some )?(?:information|info|something|out) (?:about|on) (.+)", text), let a = search(g[1], in: settings.defaultSearch) { return [a] }
        // "Find me a recipe" is for the web. A file would be "find my recipe".
        if let g = Interpreter.groups("(?:find|look up|search) (?:me|us) (?!(?:a |the |my |any )?(?:files?|documents?|folders?) )((?:a |an |some |the best |the cheapest |good )?.+)", text), let a = search(g[1], in: settings.defaultSearch) { return [a] }
        guard let (verb, rest) = Interpreter.leadingVerb(text) else {
            let key = Interpreter.squash(text)
            return settings.snippets.first { !key.isEmpty && Interpreter.squash($0.keyword) == key }.map { [.tool(.copy($0.text, $0.keyword))] }
        }
        if verb == .find { return [.findFiles(Interpreter.groups("(?:me )?(?:a |the |my |any )?(?:files?|documents?|folders?) (?:called|named) (.+)", rest)?[1] ?? rest)] }
        return parseList(verb, rest)
    }

    /// Handles "OBS, Discord and close Safari": later parts keep the verb until a new one appears.
    private func parseList(_ verb: Verb, _ rest: String) -> [Action] {
        let whole = resolve(verb, rest)
        if case .notFound = whole {} else { return [whole] }
        guard let cut = Interpreter.firstJoin(rest) else { return [whole] }
        let first = String(rest[..<cut.lowerBound]), next = String(rest[cut.upperBound...])
        let head = [resolve(verb, first)]
        if next.isEmpty { return head }
        return head + (parse(next) ?? parseList(verb, next))
    }

    static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let re = Patterns.whole(pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }

    /// "volume up", "mute", "next song", "lock my mac", "hide Safari", "timer 5 minutes"
    func systemAction(_ text: String) -> Action? {
        func said(_ pattern: String) -> Bool { Interpreter.groups(pattern, text) != nil }
        if said("(?:turn )?(?:the )?volume up|turn up(?: the)? volume|turn it up|louder") { return .system(.changeVolume(10)) }
        if said("(?:turn )?(?:the )?volume down|turn down(?: the)? volume|turn it down|quieter") { return .system(.changeVolume(-10)) }
        if let g = Interpreter.groups("(?:set |turn )?(?:the )?volume (?:to |at )?([0-9]{1,3}) ?(?:%|percent)?", text), let n = Int(g[1]) {
            return .system(.setVolume(min(n, 100)))
        }
        if let g = Interpreter.groups("volume (up|down) (?:by )?([0-9]{1,3}) ?(?:%|percent)?", text), let n = Int(g[2]), n > 0 { return .system(.changeVolume((g[1].lowercased() == "up" ? 1 : -1) * min(n, 100))) }
        if said("mute(?: (?:the )?(?:sound|volume|mac))?") { return .system(.mute(true)) }
        if said("unmute(?: (?:the )?(?:sound|volume|mac))?") { return .system(.mute(false)) }
        let track = "(?: (?:the )?(?:song|track|music|video))?"
        if said("play (?:the |my )?next(?: song| track| one| video)?") { return .system(.media(.next)) }
        if said("play (?:the |my )?(?:previous|last)(?: song| track| one| video)") { return .system(.media(.previous)) }
        if said("(?:play ?/? ?pause|play|pause|resume|continue|stop)" + track + "|play some music") && !said("continue|stop") { return .system(.media(.playPause)) }
        if said("(?:next|skip)" + track) { return .system(.media(.next)) }
        if said("previous" + track) { return .system(.media(.previous)) }
        if said("(?:take (?:a )?)?screen ?shot") { return .system(.screenshot) }
        if said("lock(?: (?:the |my )?(?:screen|mac|computer|laptop))?") { return .system(.lock) }
        if said("(?:go to )?sleep|(?:put (?:the |my )?(?:mac|computer|laptop) to )sleep|sleep (?:the |my )?(?:mac|computer|laptop)") { return .system(.sleep) }
        if said("(?:turn )?(?:the |my )?(?:screen )?brightness up|turn up (?:the |my )?(?:screen )?brightness|(?:make (?:the |my )?screen )?brighter") { return .system(.brightness(true)) }
        if said("(?:turn )?(?:the |my )?(?:screen )?brightness down|turn down (?:the |my )?(?:screen )?brightness|(?:make (?:the |my )?screen )?dimmer|dim (?:the |my )?screen") { return .system(.brightness(false)) }
        if said("hide (?:everything|all(?: (?:the |my )?(?:apps|windows))?)|show (?:me )?(?:the |my )?desktop") { return .system(.hideAll) }
        if said("scroll up") { return .system(.scroll(1)) }
        if said("scroll(?: down)?") { return .system(.scroll(-1)) }
        for (word, on) in [("on", true), ("off", false)] {
            if !on, said("stop listening(?: to me)?") { return .system(.mic(false)) }
            if said("(?:turn )?(?:the )?(?:mic|microphone) \(word)|turn \(word) (?:the |my )?(?:mic|microphone)") { return .system(.mic(on)) }
        }
        if said("pin(?: (?:it|this|the interface))?") { return .system(.pin(true)) }
        if said("unpin(?: (?:it|this|the interface))?") { return .system(.pin(false)) }
        if let g = Interpreter.groups("(hide|minimi[sz]e)(?: (.+))?", text) {
            let hides = g[1].lowercased() == "hide", name = g[2]
            if ["", "this", "it", "window", "this window", "this app", "the window"].contains(name.lowercased()) {
                return hides && name.isEmpty ? nil : .system(hides ? .hideApp(nil) : .minimize(nil))
            }
            guard let app = matches(name, in: running, atLeast: 60).first?.0 else { return nil }
            return .system(hides ? .hideApp(app) : .minimize(app))
        }
        return nil
    }

    /// "terminal ls ~/Desktop" and "large type Hello!", in which punctuation matters.
    func verbatim(_ raw: String) -> Tool? {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only a name at the very front is taken off. The rest may mention it.
        if t.lowercased().hasPrefix("hey ") { t = String(t.dropFirst(4)) }
        let parts = t.split(separator: " "), called = Interpreter.spellings(of: settings.names)
        if let n = (1..<4).first(where: { $0 < parts.count && called.contains(Interpreter.squash(parts[..<$0].joined())) }) { t = String(t[parts[n].startIndex...]) }
        if let q = Interpreter.groups("terminal[:,]? (.+)", t)?[1] { return .terminal(q) }
        // "translate this to French" and "write a note saying hello" aren't about those very words.
        let plain = Interpreter.clean(t)
        if SelectionJob.parse(plain) != nil || ListRequest.parse(plain) != nil || WriteJob.parse(plain) != nil { return nil }
        // "Type my address" is about the snippet of that name, if there is one.
        if let q = Interpreter.groups("(?:type|insert|paste)(?: out| in)? (?:my |the )?(.+?)(?: snippet)?", plain)?[1], let s = settings.snippets.first(where: { !Interpreter.squash(q).isEmpty && Interpreter.squash($0.keyword) == Interpreter.squash(q) }) { return .ability(.type(s.text)) }
        if let q = Interpreter.groups("(?:type|write)(?: out)?[:,]? (.+)", t)?[1], !["what i say", "everything i say"].contains(Interpreter.clean(q).lowercased()) { return .ability(.type(q)) }
        if let q = Interpreter.groups("large type[:,]? (.+)", t)?[1] ?? Interpreter.groups("show (.+) in large type", t)?[1] { return .largeType(q) }
        return nil
    }

    /// "clipboard", "emoji heart", "left half", "translate hello to Spanish", "12 km to miles", "days until 1 March"
    func toolAction(_ text: String, now: Date = Date()) -> Tool? {
        func said(_ pattern: String) -> Bool { Interpreter.groups(pattern, text) != nil }
        func rest(_ pattern: String) -> String? { Interpreter.groups(pattern, text)?[1] }

        if let a = Ability.parse(text, self, now: now) { return .ability(a) }
        if said("(?:show |my )?snippets") { return .snippets }
        if said("clear (?:the |my )?clipboard(?: history)?") { return .clearClipboard }
        if said("(?:show |my )?(?:the )?clipboard(?: history)?") { return .clipboard("") }
        for (word, on) in [("on", true), ("off", false)] where said("turn \(word) (?:the |my )?clipboard(?: history)?|(?:turn )?(?:the |my )?clipboard(?: history)? \(word)") { return .clipboardSwitch(on) }
        if let q = rest("(?:search )?clipboard (?:for )?(.+)") { return .clipboard(q) }
        if said("(?:end|stop|cancel)(?: the| my)? focus(?: session)?") { return .endFocus }
        if said("(?:start )?(?:a )?focus(?: session)?") { return .focus(1500) }
        if let g = Interpreter.groups("(?:start )?(?:a )?focus(?: session)? (?:for )?([0-9.]+|[a-z]+) ?(minutes?|mins?|m|hours?|h)", text),
           let n = Double(g[1]) ?? ClickParser.numbers[g[1].lowercased()] {
            let seconds = n * (g[2].lowercased().hasPrefix("m") ? 60 : 3600)
            return seconds >= 60 && seconds <= 43200 ? .focus(seconds) : nil
        }
        if let g = Interpreter.groups("translate (.+) (?:to|into) ([\\p{L} ()]+)", text) { return .translate(g[1], g[2]) }
        if let q = rest("(?:emoji|symbol)s? (?:for |of )?(.+)") { return .emoji(q) }
        if said("(?:my |today'?s |upcoming |show (?:my )?)?(?:events|agenda|meetings)|my (?:day|calendar)|what'?s (?:next|on today)|next meeting") { return .calendar }
        if said("(?:show |open )?(?:my |the |recent |latest )*screen ?shots") { return .screenshots }
        if let q = rest("(?:search )?bookmarks? (?:for )?(.+)") { return .bookmarks(q) }
        if said("(?:show |my )?bookmarks") { return .bookmarks("") }
        if said("(?:show |switch |list )?(?:all |open |my )*windows") { return .windows("") }
        if let q = rest("(?:switch|find) windows? (?:to |for )?(.+)") { return .windows(q) }
        if let q = rest("(?:define|definition of|meaning of|look up the word) (.+)") ?? rest("what does (.+) mean") { return .define(q) }
        if said("(?:search|open|go to|show|launch) (?:on )?spotify") { return nil }
        for (word, key) in [("(?:play|pause|play pause|resume|continue|stop)(?: (?:the |my )?(?:music|song|playback))?", MediaKey.playPause), ("(?:next|skip)(?: song| track)?", .next), ("(?:previous|back|last)(?: song| track)?", .previous)] where said("spotify \(word)|\(word) (?:on|in) spotify") { return .spotifyApp(key) }
        if let q = rest("(?:play|search for|search|look for|look up|find|listen to|put on) (.+) (?:on|in) spotify") ?? rest("(?:search (?:on )?)?spotify (?:search )?(?:for |play )?(.+)") { return .spotify(q) }
        if let g = Interpreter.groups("(?:search )?(?:1 ?password|one password)(?: (?:for )?(.+))?", text) { return .passwords(g[1]) }
        if said("(?:show |my )?(?:command )?history") { return .history }
        if said("clear (?:my |the )?(?:command )?history") { return .clearHistory }
        if said("(?:my |the )?(?:morning |daily )?briefing|brief me|good morning") { return .briefing }
        if said("(?:copy|grab|read|get) (?:the |some )?text (?:from|on|off) (?:the |my )?screen|(?:copy|grab) screen text") { return .screenText }
        if said("(?:show |my |missed )*routines") { return .routines }
        for (word, on) in [("on", true), ("off", false)] where said("(?:turn )?(?:spoken )?replies \(word)|turn \(word) (?:spoken )?replies") { return .speakReplies(on) }
        if said("stop (?:talking|speaking|reading)|be quiet|shut up|hush") { return .stopSpeaking }
        if said("(?:what(?:'s| is|s) the time|what time is it|tell me the time|the time|time)(?: now)?") { return .tellTime }
        if said("(?:what(?:'s| is|s) (?:the date|today'?s date|the day)|what (?:day|date) is it|today'?s date|tell me the date|the date)(?: today)?") { return .tellDate }
        if said("(?:check |show |what(?:'s| is|s) )?(?:the |my )?battery(?: level| percentage| life)?|how much (?:battery|charge)(?: (?:do i have|is))?(?: left)?") { return .battery }
        if said("(?:flip|toss) a coin|coin (?:flip|toss)|heads or tails") { return .chance(.coin) }
        if said("(?:roll|throw) (?:a |the )?(?:dice|die)|dice roll") { return .chance(.dice) }
        if let g = Interpreter.groups("(?:pick |give me |choose )?(?:a )?(?:random )?number (?:between |from )([0-9]{1,9}) (?:and|to) ([0-9]{1,9})", text), let a = Int(g[1]), let b = Int(g[2]) { return .chance(.number(min(a, b), max(a, b))) }
        if said("(?:teach|train|learn|set up)(?: you)? (?:my |the )?(?:voice|name|activation word|wake word)(?: again)?|voice (?:training|setup)|learn how i say (?:your|its) name") { return .teachVoice }
        if said("(?:show |lily )?versions|(?:older|previous|earlier) versions?|go back to an? (?:older|previous|earlier) version") { return .versions }
        if let q = rest("(?:open |show )?(?:the |my )?(.+?) (?:settings|preferences)"), let p = Interpreter.panes.first(where: { $0.0.contains(q.lowercased()) }) { return .pane(p.1, p.2) }
        if let r = Reminder.parse(text, now: now) { return .remind(r) }
        if let place = Interpreter.windowPlace(text) { return .window(place) }
        if let sum = Answers.answer(text, now: now) { return .copy(sum, sum) }
        return nil
    }

    /// Pages of System Settings: what they are called, how that is written, and their address.
    static let panes: [([String], String, String)] = [
        (["wifi", "wi-fi", "wi fi"], "Wi-Fi", "com.apple.wifi-settings-extension"), (["bluetooth"], "Bluetooth", "com.apple.BluetoothSettings"),
        (["network", "internet"], "Network", "com.apple.Network-Settings.extension"), (["sound", "audio", "volume"], "Sound", "com.apple.Sound-Settings.extension"),
        (["display", "displays", "screen", "monitor"], "Displays", "com.apple.Displays-Settings.extension"), (["battery", "power"], "Battery", "com.apple.Battery-Settings.extension"),
        (["wallpaper", "background"], "Wallpaper", "com.apple.Wallpaper-Settings.extension"), (["notification", "notifications"], "Notifications", "com.apple.Notifications-Settings.extension"),
        (["keyboard"], "Keyboard", "com.apple.Keyboard-Settings.extension"), (["trackpad"], "Trackpad", "com.apple.Trackpad-Settings.extension"), (["mouse"], "Mouse", "com.apple.Mouse-Settings.extension"),
        (["appearance", "dark mode"], "Appearance", "com.apple.Appearance-Settings.extension"), (["dock"], "Dock", "com.apple.Desktop-Settings.extension"),
        (["privacy", "security", "permission", "permissions"], "Privacy & Security", "com.apple.settings.PrivacySecurity.extension"),
        (["focus", "do not disturb"], "Focus", "com.apple.Focus-Settings.extension"), (["storage"], "Storage", "com.apple.settings.Storage"), (["update", "software update"], "Software Update", "com.apple.Software-Update-Settings.extension"),
        (["accessibility"], "Accessibility", "com.apple.Accessibility-Settings.extension")]

    static func windowPlace(_ text: String) -> WindowPlace? {
        guard let t = groups("(?:(?:move|put|snap)(?: (?:the|this|my))?(?: window)? (?:to )?(?:the )?|(?:the |this )?window (?:to )?(?:the )?)?(.+?)", text)?[1].lowercased() else { return nil }
        let moved = t != text.lowercased()
        func said(_ pattern: String) -> Bool { groups(pattern, t) != nil }
        let tail = moved ? "(?: half| quarter| corner| side)?" : "(?: half| quarter)"
        for (words, place) in [("top left", WindowPlace.topLeft), ("top right", .topRight), ("bottom left", .bottomLeft), ("bottom right", .bottomRight),
                               ("left", .left), ("right", .right)] where said(words + tail) { return place }
        for (words, place) in [("(?:left|first) two[- ]thirds?|two[- ]thirds? (?:on the )?left", WindowPlace.leftTwoThirds), ("(?:right|last) two[- ]thirds?|two[- ]thirds? (?:on the )?right", .rightTwoThirds),
                               ("(?:left|first) third", .leftThird), ("(?:middle|cent(?:er|re)|second) third", .middleThird), ("(?:right|last|third) third", .rightThird),
                               ("top(?: half)" + (moved ? "?" : ""), .top), ("bottom(?: half)" + (moved ? "?" : ""), .bottom),
                               ("(?:make )?(?:the |this |my )?(?:window )?(?:a (?:bit|little) )?(?:bigger|larger)(?: window)?", .larger), ("(?:make )?(?:the |this |my )?(?:window )?(?:a (?:bit|little) )?smaller(?: window)?", .smaller)] where said(words) { return place }
        if said("maximi[sz]e(?: (?:the |this |my )?window)?") { return .maximize }
        if said("cent(?:er|re) (?:the |this |my )?window") || moved && said("(?:cent(?:er|re)|middle)") { return .center }
        if said("(?:next|other) (?:display|screen|monitor)") { return .nextDisplay }
        return nil
    }

    func describe(_ s: Snippet) -> Suggestion {
        Suggestion(title: s.keyword, detail: String(s.text.split(whereSeparator: \.isNewline).first ?? "").prefix(60).description, symbol: "text.quote",
                   actions: [.tool(.copy(s.text, s.keyword))], key: s.text)
    }
    private func describe(_ e: Emoji.Found) -> Suggestion {
        Suggestion(title: "\(e.text)  \(e.name)", detail: "Return copies it", symbol: "face.smiling", actions: [.tool(.copy(e.text, e.text))])
    }

    static func title(_ t: Tool) -> String {
        switch t {
        case .copy(let text, let name): return text == name ? "= \(text)" : "Copy \(name)"
        case .snippets: return "Show your snippets"
        case .clipboard(let q): return q.isEmpty ? "Show clipboard history" : "Search the clipboard for \u{201C}\(q)\u{201D}"
        case .clearClipboard: return "Clear clipboard history"
        case .clipboardSwitch(let on): return on ? "Turn on clipboard history" : "Turn off clipboard history"
        case .pinClip(_, let on): return on ? "Pin it, which saves it on this Mac" : "Unpin it"
        case .forgetClip: return "Remove it from the history"
        case .focus(let s): return "Focus for \(clock(s))"
        case .endFocus: return "End the focus session"
        case .translate(let t, let l): return "Translate \u{201C}\(t)\u{201D} to \(l.capitalized)"
        case .emoji(let q): return "Look for \(q) emoji and symbols"
        case .calendar: return "Show what's coming up"
        case .screenshots: return "Show recent screenshots"
        case .window(let p): return p.label
        case .windows(let q): return q.isEmpty ? "Show open windows" : "Find the window \u{201C}\(q)\u{201D}"
        case .raise(_, _, let t): return "Switch to \(t)"
        case .file(.preview, _): return "Look at it (Space)"
        case .file(.open, _): return "Open it"
        case .file(.reveal, _): return "Show it in Finder"
        case .file(.copy, _): return "Copy the file"
        case .file(.copyPath, _): return "Copy its path"
        case .file(.trash, _): return "Move it to the Trash"
        case .bookmarks(let q): return q.isEmpty ? "Show bookmarks" : "Search bookmarks for \u{201C}\(q)\u{201D}"
        case .define(let w): return "Define \u{201C}\(w)\u{201D}"
        case .spotify(let q): return "Find \u{201C}\(q)\u{201D} on Spotify"
        case .spotifyApp(let k): return k == .next ? "Next song in the Spotify app" : k == .previous ? "Previous song in the Spotify app" : "Play or pause the Spotify app"
        case .passwords(let q): return q.isEmpty ? "Open 1Password" : "Search 1Password for \u{201C}\(q)\u{201D}"
        case .terminal(let c): return "Run in the terminal: \(c)"
        case .largeType(let t): return "Show in large type: \(t)"
        case .history: return "Show command history"
        case .clearHistory: return "Clear command history"
        case .remind(let r): return "Remind you: \(r.title)"
        case .briefing: return "Show your briefing"
        case .screenText: return "Copy text from the screen"
        case .routines: return "Show your routines"
        case .speakReplies(let on): return on ? "Turn on spoken replies" : "Turn off spoken replies"
        case .stopSpeaking: return "Stop talking"
        case .tellTime: return "Tell the time"
        case .tellDate: return "Tell the date"
        case .battery: return "Check the battery"
        case .chance(.coin): return "Flip a coin"
        case .chance(.dice): return "Roll a die"
        case .chance(.number(let a, let b)): return "Pick a number from \(a) to \(b)"
        case .pane(let name, _): return "Open \(name) settings"
        case .teachVoice: return "Teach it how you say its name"
        case .versions: return "Show Lily's versions on GitHub"
        case .deleteCommand(let c): return "Delete the command \u{201C}\(c.command.name)\u{201D}"
        case .ability(let a): return a.title
        }
    }

    static func detail(_ t: Tool) -> String {
        switch t {
        case .copy: return "Return copies it"
        case .ability(let a): return a.detail
        case .focus: return "Hides the apps you chose"
        case .file(.trash, _), .deleteCommand: return "Asks first"
        case .pane: return "System Settings"
        case .tellTime, .tellDate, .battery: return "This Mac"
        case .file: return ""
        case .translate: return "On this Mac"
        case .bookmarks: return "Your browsers"
        case .remind(let r): return r.when()
        case .define: return "The Mac's dictionary"
        case .spotify, .spotifyApp: return "Spotify"
        case .terminal(let c): return ShellCheck.of(c) == .fine ? "Return runs it" : "Asks first"
        case .screenText: return "Drag a box"
        default: return "Lily"
        }
    }

    static func symbol(_ t: Tool) -> String {
        switch t {
        case .copy(let a, let b): return a == b ? "equal.circle.fill" : "doc.on.doc.fill"
        case .snippets: return "text.quote"
        case .clipboard, .clearClipboard, .clipboardSwitch, .forgetClip: return "clipboard.fill"
        case .pinClip: return "pin.fill"
        case .focus, .endFocus: return "moon.fill"
        case .translate: return "character.bubble.fill"
        case .emoji: return "face.smiling"
        case .calendar: return "calendar"
        case .screenshots: return "photo.on.rectangle"
        case .window, .windows, .raise: return "macwindow"
        case .file(.preview, _): return "eye.fill"
        case .file(.open, _): return "doc.fill"
        case .file(.reveal, _): return "folder.fill"
        case .file(.copy, _), .file(.copyPath, _): return "doc.on.doc.fill"
        case .file(.trash, _): return "trash.fill"
        case .bookmarks: return "bookmark.fill"
        case .define: return "character.book.closed.fill"
        case .spotify, .spotifyApp: return "music.note"
        case .passwords: return "key.fill"
        case .terminal: return "terminal.fill"
        case .largeType: return "textformat.size"
        case .history, .clearHistory: return "clock.arrow.circlepath"
        case .remind: return "checklist"
        case .briefing: return "sun.max.fill"
        case .screenText: return "text.viewfinder"
        case .routines: return "calendar.badge.clock"
        case .speakReplies, .stopSpeaking: return "speaker.wave.2.fill"
        case .tellTime: return "clock.fill"
        case .tellDate: return "calendar"
        case .battery: return "battery.75percent"
        case .chance: return "dice.fill"
        case .pane: return "gearshape.fill"
        case .teachVoice: return "waveform"
        case .versions: return "clock.arrow.2.circlepath"
        case .deleteCommand: return "trash.fill"
        case .ability(let a): return a.symbol
        }
    }

    /// The video call in an event's address, place or notes.
    static func meetingLink(_ texts: [String?]) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com", "meet.jit.si", "discord.gg", "facetime.apple.com"]
        guard let re = try? NSRegularExpression(pattern: "https://[^\\s<>\"')\\]]+") else { return nil }
        for t in texts.compactMap({ $0 }) {
            for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
                guard let r = Range(m.range, in: t), let u = URL(string: String(t[r])), let h = u.host?.lowercased() else { continue }
                if hosts.contains(where: { h == $0 || h.hasSuffix("." + $0) }) { return u }
            }
        }
        return nil
    }

    static func isProtected(_ app: String, by list: [String]) -> Bool { let name = squash(app); return list.contains { !squash($0).isEmpty && name.hasPrefix(squash($0)) } }

    static func title(_ c: SystemCommand) -> String {
        switch c {
        case .changeVolume(let n): return n > 0 ? "Turn the volume up" : "Turn the volume down"
        case .setVolume(let n): return "Set the volume to \(n)%"
        case .mute(let on): return on ? "Mute the sound" : "Unmute the sound"
        case .media(.playPause): return "Play or pause"
        case .media(.next): return "Next track"
        case .media(.previous): return "Previous track"
        case .screenshot: return "Take a screenshot"
        case .lock: return "Lock the screen"
        case .sleep: return "Put the Mac to sleep"
        case .brightness(let up): return up ? "Make the screen brighter" : "Make the screen dimmer"
        case .hideAll: return "Hide every app"
        case .scroll(let n): return n > 0 ? "Scroll up" : "Scroll down"
        case .hideApp(let a): return "Hide \(a?.name ?? "the app in front")"
        case .minimize(let a): return "Minimize \(a?.name ?? "the window in front")"
        case .mic(let on): return on ? "Turn the microphone on" : "Turn the microphone off"
        case .pin(let on): return on ? "Pin the interface" : "Unpin the interface"
        }
    }

    static func clock(_ seconds: Double) -> String {
        let s = Int(max(seconds, 0).rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func symbol(_ c: SystemCommand) -> String {
        switch c {
        case .changeVolume, .setVolume: return "speaker.wave.2.fill"
        case .mute(let on): return on ? "speaker.slash.fill" : "speaker.wave.2.fill"
        case .media: return "playpause.fill"
        case .screenshot: return "camera.viewfinder"
        case .lock: return "lock.fill"
        case .sleep: return "moon.zzz.fill"
        case .brightness: return "sun.max.fill"
        case .hideAll: return "menubar.dock.rectangle"
        case .scroll: return "arrow.up.and.down"
        case .hideApp, .minimize: return "rectangle.bottomthird.inset.filled"
        case .mic(let on): return on ? "mic.fill" : "mic.slash.fill"
        case .pin(let on): return on ? "pin.fill" : "pin.slash.fill"
        }
    }

    private static func firstJoin(_ s: String) -> Range<String.Index>? {
        [", and then ", ", and ", ", then ", ", ", " and then ", " and ", " then ", " & "]
            .compactMap { s.range(of: $0, options: .caseInsensitive) }
            .min { ($0.lowerBound, $1.upperBound) < ($1.lowerBound, $0.upperBound) }
    }

    private func resolve(_ verb: Verb, _ rawName: String) -> Action {
        var name = Interpreter.clean(rawName)
        for lead in ["the ", "my "] where name.lowercased().hasPrefix(lead) { name = String(name.dropFirst(lead.count)) }
        for tail in [" app", " folder"] where name.lowercased().hasSuffix(tail) { name = String(name.dropLast(tail.count)) }
        switch verb {
        case .close, .force:
            // Closing the wrong app is worse than closing none, so near-misses in spelling don't count here.
            guard let app = matches(name, in: running, atLeast: 60).first?.0
                    ?? matches(name, in: apps, atLeast: 60).first?.0 else { return .notFound(name) }
            return verb == .close ? .closeApp(app) : .forceQuit(app)
        case .visit:
            if let u = savedSite(name) ?? Interpreter.website(name) { return .openURL(u) }
            return resolve(.open, name)
        case .open, .find:
            let best = matches(name, in: apps).first
            if let b = best, b.1 >= 100 { return .openApp(b.0) }
            if let (c, q) = customMatch(name) { return .runCommand(c, query: q) }
            if let u = savedSite(name) { return .openURL(u) }
            if let f = Interpreter.folders[name.lowercased()] { return .openPath(home + "/" + f) }
            if let u = Interpreter.website(name) { return .openURL(u) }
            if let b = best { return .openApp(b.0) }
            return .notFound(name)
        }
    }

    /// What to list under the box. The first entry is what Return (or finishing a spoken sentence) does.
    func suggestions(_ raw: String) -> [Suggestion] {
        Interpreter.remembering { suggest(raw) }
    }

    private func suggest(_ raw: String) -> [Suggestion] {
        let text = prepare(raw)
        if text.isEmpty {
            return commands.prefix(6).map(describe)
        }
        // These lists are quick to make, so they show while typing.
        if case .tool(let t)? = parse(text)?.first {
            if case .emoji(let q) = t { let found = Emoji.find(q); if !found.isEmpty { return found.map(describe) } }
            // A slip of an arrow key must not send these to a search engine.
            switch t { case .terminal, .passwords, .remind: return [describe([.tool(t)])]; default: break }
            if case .snippets = t, !settings.snippets.isEmpty { return settings.snippets.prefix(10).map(describe) }
        }
        var out: [Suggestion] = []
        func add(_ s: Suggestion) { if !out.contains(where: { $0.actions == s.actions }) { out.append(s) } }

        if let actions = parse(text) {
            add(describe(actions))
            if let (verb, rest) = Interpreter.leadingVerb(text), verb == .open || verb == .close, actions.count == 1 {
                let list = verb == .open ? apps : running
                for (app, _) in matches(rest, in: list, atLeast: 60).prefix(5) {
                    add(describe([verb == .open ? .openApp(app) : .closeApp(app)]))
                }
            }
        } else {
            for (app, _) in matches(text, in: apps, atLeast: 60).prefix(4) { add(describe([.openApp(app)])) }
            if let u = savedSite(text) ?? Interpreter.website(text) { add(describe([.openURL(u)])) }
        }
        let key = Interpreter.squash(text)
        for s in settings.snippets where !key.isEmpty && Interpreter.squash(s.keyword).hasPrefix(key) { add(describe(s)) }
        for c in commands where !key.isEmpty {
            if (c.command.phrases + [c.command.name]).contains(where: { Interpreter.squash($0).hasPrefix(key) }) {
                add(describe(c))
            }
        }
        // Words that aren't an instruction can be looked up in several places. After one that is, only the first two are offered.
        if parseSearch(text) == nil, Interpreter.videoTopic(text) == nil {
            let missing = missingThing(text), known = parse(text) != nil && missing == nil
            for p in places(for: missing ?? text).prefix(known ? 2 : 7) { add(p) }
        }
        return Array(out.prefix(9))
    }

    func describe(_ c: StoredCommand) -> Suggestion {
        Suggestion(title: c.command.name,
                   detail: "Say \u{201C}\(c.command.phrases.first ?? c.command.name)\u{201D}",
                   symbol: "bolt.fill", actions: [.runCommand(c, query: "")])
    }

    func describe(_ actions: [Action]) -> Suggestion {
        let titles = actions.map(Interpreter.title)
        let joined = titles.enumerated()
            .map { $0.offset == 0 ? $0.element : $0.element.prefix(1).lowercased() + $0.element.dropFirst() }
            .joined(separator: ", ")
        return Suggestion(title: joined, detail: actions.count > 1 ? "\(actions.count) actions" : Interpreter.detail(actions[0]),
                          symbol: actions.count > 1 ? "square.stack.3d.up.fill" : Interpreter.symbol(actions[0]), actions: actions)
    }

    static func title(_ a: Action) -> String {
        switch a {
        case .system(let c): return title(c)
        case .tool(let t): return title(t)
        case .openApp(let app): return "Open \(app.name)"
        case .closeApp(let app): return "Close \(app.name)"
        case .forceQuit(let app): return "Force quit \(app.name)"
        case .closeAll: return "Close all apps"
        case .openURL(let u): return "Go to \(u.host ?? u.absoluteString)"
        case .openPath(let p): return "Open \((p as NSString).lastPathComponent)"
        case .click(let p): return Interpreter.clickTitle(p)
        case .clickText(let t, let k): return "\(k.label) \u{201C}\(t)\u{201D}"
        case .clickPicker: return "Set up custom clicks"
        case .quitSelf: return "Quit Lily"
        case .showVideos(let q): return "Show YouTube videos about \u{201C}\(q)\u{201D}"
        case .findFiles(let q): return "Find files named \u{201C}\(q)\u{201D}"
        case .runCommand(let c, let q): return q.isEmpty ? c.command.name : "\(c.command.name): \(q)"
        case .runFilled(let c, _, _): return c.command.name
        case .manage: return "Edit commands and settings"
        case .newCommand: return "Add a new command"
        case .notFound(let n): return "Nothing called \u{201C}\(n)\u{201D}"
        }
    }

    private static func clickTitle(_ plan: ClickPlan) -> String {
        guard plan.points.count == 1, let p = plan.points.first else { return "Click \(plan.points.count) places" }
        var place = "where the pointer is"
        if let x = p.x, let y = p.y {
            let across = x < 0.34 ? "left" : x > 0.66 ? "right" : "", down = y < 0.34 ? "top" : y > 0.66 ? "bottom" : ""
            let name = [down, across].filter { !$0.isEmpty }.joined(separator: " ")
            place = name.isEmpty ? "in the middle" : "at the \(name)"
        }
        return "\(p.kind.label) \(place)" + (p.count > 1 ? ", \(p.count) times" : "")
    }

    static func detail(_ a: Action) -> String {
        switch a {
        case .system: return "This Mac"
        case .tool(let t): return detail(t)
        case .openApp, .closeApp: return "App"
        case .forceQuit: return "Unsaved work is lost. Asks first"
        case .closeAll: return "Asks first"
        case .openURL(let u): return u.absoluteString.removingPercentEncoding ?? u.absoluteString
        case .openPath(let p): return p
        case .findFiles: return "On this Mac"
        case .showVideos: return "YouTube"
        case .runCommand, .runFilled: return "Your command"
        case .manage, .newCommand, .clickPicker: return "Lily"
        case .clickText: return "Finds it on your screen"
        case .quitSelf: return "Frees its memory and the microphone"
        case .click(let p): return p.startDelay > 0 ? "Starts after \(ClickPlan.short(p.startDelay)) s" : p.summary
        case .notFound: return "Add it as a command or nickname"
        }
    }

    static func symbol(_ a: Action) -> String {
        switch a {
        case .system(let c): return symbol(c)
        case .tool(let t): return symbol(t)
        case .openApp: return "app.fill"
        case .closeApp, .closeAll: return "xmark.circle.fill"
        case .forceQuit: return "exclamationmark.octagon.fill"
        case .openURL: return "globe"
        case .openPath: return "folder.fill"
        case .findFiles: return "doc.text.magnifyingglass"
        case .showVideos: return "play.rectangle.fill"
        case .runCommand, .runFilled: return "bolt.fill"
        case .clickText: return "text.viewfinder"
        case .click, .clickPicker: return "cursorarrow.click.2"
        case .quitSelf: return "power"
        case .manage: return "slider.horizontal.3"
        case .newCommand: return "plus.circle.fill"
        case .notFound: return "questionmark.circle"
        }
    }
}

// MARK: - Colors

enum TextSize: String, Codable, CaseIterable {
    case small, normal, large
    var scale: Double { self == .small ? 0.88 : self == .large ? 1.18 : 1 }
}

enum Drift: String, CaseIterable {
    case petals, leaves, snow, none
    var label: String { self == .none ? "Nothing" : rawValue.capitalized }
}

enum Season: String, CaseIterable {
    case spring, summer, autumn, winter

    /// By whole months: March to May is spring in the north and autumn in the south.
    static func on(_ date: Date, southern: Bool) -> Season {
        let month = Calendar(identifier: .gregorian).component(.month, from: date)
        return allCases[((month + 9) % 12 / 3 + (southern ? 2 : 0)) % 4]
    }
}

enum Flower: String, CaseIterable {
    case lily, aster, cherry, rose, sunflower, lotus, daisy, hibiscus, poinsettia

    var label: String { self == .cherry ? "Cherry blossom" : rawValue.capitalized }
    /// Its own colors, from the outer petals to the inner ones, and the middle. An aster takes the theme's color instead.
    var petals: (String, String)? {
        switch self {
        case .lily: return ("#FFF4F8", "#F2A0C0")
        case .aster: return nil
        case .cherry: return ("#F9BCD0", "#EE8DAF")
        case .rose: return ("#C7294C", "#EE6A83")
        case .sunflower: return ("#F2A71B", "#FFD24A")
        case .lotus: return ("#EC86B4", "#FBC9DD")
        case .daisy: return ("#FFFFFF", "#E9ECF5")
        case .hibiscus: return ("#E63E62", "#FF8D8A")
        case .poinsettia: return ("#C41E31", "#EC4A4E")
        }
    }
    var middle: String {
        switch self {
        case .lily: return "#E77BA6"
        case .aster: return "#FFFFFF"
        case .cherry: return "#B63A66"
        case .rose: return "#8F1535"
        case .sunflower: return "#5A3416"
        default: return "#F6C443"
        }
    }
}

struct Theme: Hashable, Identifiable {
    var id: String
    var name: String
    var surface: String
    var text: String
    var accent: String
    var isDark: Bool
    /// A second color for lines and rings. The same as the accent unless a season has one.
    var second: String
    var flower: Flower
    var drift: Drift
    var season: Season?

    init(id: String, name: String, surface: String, text: String, accent: String, isDark: Bool, second: String? = nil,
         flower: Flower = .lily, drift: Drift = .petals, season: Season? = nil) {
        self.id = id; self.name = name; self.surface = surface; self.text = text; self.accent = accent; self.isDark = isDark
        self.second = second ?? accent; self.flower = flower; self.drift = drift; self.season = season
    }

    static let seasons = [
        Theme(id: "spring", name: "Spring", surface: "#FDF1F5", text: "#3B1F2E", accent: "#C2477F", isDark: false, second: "#5E9F62", flower: .cherry, season: .spring),
        Theme(id: "summer", name: "Summer", surface: "#EEF8FF", text: "#12324A", accent: "#F2B01E", isDark: false, second: "#2F9BD8", flower: .sunflower, season: .summer),
        Theme(id: "autumn", name: "Autumn", surface: "#FCF3E6", text: "#3D2314", accent: "#B4521B", isDark: false, second: "#D9902F", flower: .daisy, drift: .leaves, season: .autumn),
        Theme(id: "winter", name: "Winter", surface: "#F2F8FD", text: "#14294A", accent: "#2F74B5", isDark: false, second: "#7FB6DE", flower: .poinsettia, drift: .snow, season: .winter),
        Theme(id: "spring-night", name: "Spring Night", surface: "#16281D", text: "#F9EAF0", accent: "#F5A3C4", isDark: true, second: "#8FD39A", flower: .cherry, season: .spring),
        Theme(id: "summer-night", name: "Summer Night", surface: "#0F2C44", text: "#FFF6DC", accent: "#FFCB3D", isDark: true, second: "#7CCBF5", flower: .sunflower, season: .summer),
        Theme(id: "autumn-night", name: "Autumn Night", surface: "#2A1810", text: "#FCEBD6", accent: "#F0A045", isDark: true, second: "#D2673A", flower: .daisy, drift: .leaves, season: .autumn),
        Theme(id: "winter-night", name: "Winter Night", surface: "#0D1B36", text: "#EAF5FF", accent: "#9CD3F8", isDark: true, second: "#FFFFFF", flower: .poinsettia, drift: .snow, season: .winter)]

    static let plain = [
        Theme(id: "lily", name: "Lily", surface: "#10231D", text: "#F1FBF5", accent: "#F6A9C6", isDark: true, second: "#8ED6AC"),
        Theme(id: "lily-light", name: "Lily Light", surface: "#FDF5F8", text: "#23352C", accent: "#C24A7E", isDark: false, second: "#4F9A70"),
        Theme(id: "ocean", name: "Ocean", surface: "#0E2433", text: "#E8F6FF", accent: "#6CC7F0", isDark: true, flower: .aster),
        Theme(id: "forest", name: "Forest", surface: "#15251A", text: "#ECF7EC", accent: "#8CCB8A", isDark: true, flower: .aster),
        Theme(id: "ember", name: "Ember", surface: "#2A1613", text: "#FFEFE8", accent: "#FF9C73", isDark: true, flower: .aster),
        Theme(id: "graphite", name: "Graphite", surface: "#1E1F22", text: "#F2F2F4", accent: "#A9B4C4", isDark: true, flower: .aster),
        Theme(id: "paper", name: "Paper", surface: "#FBFAF7", text: "#2B2A27", accent: "#6F6A5E", isDark: false, flower: .aster),
        Theme(id: "lilac", name: "Lilac", surface: "#F8F0FB", text: "#3A2142", accent: "#A05BB9", isDark: false),
        Theme(id: "wisteria", name: "Wisteria", surface: "#EDEBFB", text: "#231F47", accent: "#6A60D0", isDark: false),
        Theme(id: "periwinkle", name: "Periwinkle", surface: "#ECF0FE", text: "#1D2747", accent: "#4F6BD0", isDark: false),
        Theme(id: "mauve", name: "Mauve", surface: "#F8EFF4", text: "#3F2233", accent: "#A05684", isDark: false),
        Theme(id: "mist", name: "Mist", surface: "#FAF9FD", text: "#2E2A38", accent: "#756B96", isDark: false),
        Theme(id: "violet-night", name: "Violet Night", surface: "#211A33", text: "#EFE9FB", accent: "#B79CF5", isDark: true),
        Theme(id: "plum", name: "Plum", surface: "#2C1830", text: "#F7E9F8", accent: "#DB9AE6", isDark: true),
        Theme(id: "midnight", name: "Midnight", surface: "#171A30", text: "#E8EAFB", accent: "#9AA5F7", isDark: true)]
    static let all = plain + seasons

    static func named(_ id: String, custom: String) -> Theme {
        if id == "custom", let c = rgb(custom) {
            return Theme(id: "custom", name: "Custom", surface: mix(c, (1, 1, 1), 0.9), text: mix(c, (0, 0, 0), 0.75), accent: custom, isDark: false)
        }
        return all.first { $0.id == id } ?? all[0]
    }

    static func rgb(_ hex: String) -> (Double, Double, Double)? {
        let h = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard h.count == 6, let n = UInt32(h, radix: 16) else { return nil }
        return (Double(n >> 16 & 255) / 255, Double(n >> 8 & 255) / 255, Double(n & 255) / 255)
    }

    static func hex(_ r: Double, _ g: Double, _ b: Double) -> String {
        "#" + [r, g, b].map { v -> String in
            let s = String(Int((min(max(v, 0), 1) * 255).rounded()), radix: 16, uppercase: true)
            return s.count == 1 ? "0" + s : s
        }.joined()
    }

    private static func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> String {
        hex(a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
    }
    static func mix(_ a: String, _ b: String, _ t: Double) -> String { mix(rgb(a) ?? (0, 0, 0), rgb(b) ?? (0, 0, 0), t) }

    // MARK: Readable text

    /// How far two colors stand apart, from 1 to 21, as web accessibility rules measure it. Text needs 4.5.
    static func contrast(_ a: String, _ b: String) -> Double {
        func light(_ hex: String) -> Double {
            func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            let (r, g, b) = rgb(hex) ?? (0, 0, 0)
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        let x = light(a), y = light(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// The most see-through a window may be, chosen so that text stays readable over anything.
    static let clearest = 0.8
    /// The surface over the worst thing that can be behind it: white for a dark theme, black for a light one.
    var thinSurface: String { Theme.mix(surface, isDark ? "#FFFFFF" : "#000000", 1 - Theme.clearest) }

    /// The first step from a color toward the theme's text color that can be read on everything text sits on.
    private func readable(_ color: String) -> String {
        for i in 0...20 {
            let c = Theme.mix(color, text, Double(i) / 20)
            if [surface, field, button, thinSurface].allSatisfy({ Theme.contrast(c, $0) >= 4.5 }) { return c }
        }
        return text
    }
    /// The accent for words and symbols, which some accents are too pale or dark for.
    var accentText: String { readable(accent) }
    /// Quieter text.
    var quiet: String { readable(Theme.mix(text, surface, 0.35)) }
    var error: String { readable(isDark ? "#FFA3A3" : "#B3261E") }
    /// Solid, so that text being edited never has something showing through.
    var field: String { isDark ? Theme.mix(surface, "#000000", 0.3) : Theme.mix(surface, "#FFFFFF", 0.7) }
    var button: String { Theme.mix(surface, accent, isDark ? 0.2 : 0.14) }
    /// Text on a patch of the accent color. Black or white always reaches 4.5.
    var onAccent: String {
        ["#FFFFFF", isDark ? surface : text].first { Theme.contrast($0, accent) >= 4.5 } ?? (Theme.contrast("#000000", accent) >= 4.5 ? "#000000" : "#FFFFFF")
    }
}

// MARK: - Answers

/// Sums, unit conversions and dates typed into the command bar.
enum Answers {
    static func answer(_ raw: String, now: Date = Date()) -> String? {
        var t = raw.lowercased()
        for lead in ["what is ", "what's ", "whats ", "how much is ", "calculate ", "convert "] where t.hasPrefix(lead) { t = String(t.dropFirst(lead.count)) }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " =?"))
        return days(t, now: now) ?? zone(t, now: now) ?? conversion(t) ?? sum(t) ?? Sums.answer(raw, now: now) ?? Sums.following(raw, now: now) ?? Moon.answer(raw, now: now)
    }

    /// Abbreviations clash around the world. IST here is India, CST is Chicago, and EST and EDT both follow New York.
    private static let zones = ["utc": "UTC", "gmt": "UTC", "ist": "Asia/Kolkata", "india": "Asia/Kolkata", "delhi": "Asia/Kolkata", "mumbai": "Asia/Kolkata", "est": "America/New_York", "edt": "America/New_York", "et": "America/New_York",
                                "new york": "America/New_York", "cst": "America/Chicago", "cdt": "America/Chicago", "mst": "America/Denver", "pst": "America/Los_Angeles", "pdt": "America/Los_Angeles",
                                "pt": "America/Los_Angeles", "bst": "Europe/London", "london": "Europe/London", "uk": "Europe/London", "cet": "Europe/Paris", "cest": "Europe/Paris", "jst": "Asia/Tokyo",
                                "tokyo": "Asia/Tokyo", "japan": "Asia/Tokyo", "aest": "Australia/Sydney", "sydney": "Australia/Sydney", "sgt": "Asia/Singapore", "singapore": "Asia/Singapore", "dubai": "Asia/Dubai", "paris": "Europe/Paris", "berlin": "Europe/Berlin", "madrid": "Europe/Madrid", "rome": "Europe/Rome", "chicago": "America/Chicago", "denver": "America/Denver", "los angeles": "America/Los_Angeles", "california": "America/Los_Angeles", "toronto": "America/Toronto", "sao paulo": "America/Sao_Paulo", "mexico city": "America/Mexico_City", "hong kong": "Asia/Hong_Kong", "beijing": "Asia/Shanghai", "shanghai": "Asia/Shanghai", "seoul": "Asia/Seoul", "kst": "Asia/Seoul", "bangkok": "Asia/Bangkok", "jakarta": "Asia/Jakarta", "karachi": "Asia/Karachi", "istanbul": "Europe/Istanbul", "moscow": "Europe/Moscow", "cairo": "Africa/Cairo", "lagos": "Africa/Lagos", "nairobi": "Africa/Nairobi", "johannesburg": "Africa/Johannesburg", "auckland": "Pacific/Auckland", "nzst": "Pacific/Auckland", "melbourne": "Australia/Melbourne", "honolulu": "Pacific/Honolulu", "hawaii": "Pacific/Honolulu"]

    /// "16 utc in ist", "4:30 pm pst to india"
    private static func zone(_ t: String, now: Date) -> String? {
        guard let g = Interpreter.groups("([0-9]{1,2})(?::?([0-9]{2}))? ?(am|pm)? ?([a-z ]+?) (?:in|to|into) ([a-z ]+)", t), let from = zones[g[4]].flatMap({ TimeZone(identifier: $0) }), let to = zones[g[5]].flatMap({ TimeZone(identifier: $0) }),
              var hour = Int(g[1]), let minute = Int(g[2].isEmpty ? "0" : g[2]), minute < 60, g[3].isEmpty ? hour < 24 : (1...12).contains(hour) else { return nil }
        if !g[3].isEmpty { hour = hour % 12 + (g[3] == "pm" ? 12 : 0) }
        var there = Calendar(identifier: .gregorian), here = there
        there.timeZone = from; here.timeZone = to
        guard let moment = there.date(bySettingHour: hour, minute: minute, second: 0, of: now) else { return nil }
        let a = there.dateComponents([.year, .month, .day], from: moment), b = here.dateComponents([.year, .month, .day, .hour, .minute], from: moment)
        let day = (b.year!, b.month!, b.day!) == (a.year!, a.month!, a.day!) ? "" : (b.year!, b.month!, b.day!) > (a.year!, a.month!, a.day!) ? " the next day" : " the day before"
        return String(format: "%d:%02d %@", b.hour! % 12 == 0 ? 12 : b.hour! % 12, b.minute!, b.hour! < 12 ? "AM" : "PM") + day
    }

    private static func sum(_ t: String) -> String? {
        var t = t
        if let r = t.range(of: "% of ") { t.replaceSubrange(r, with: "% * ") }
        for (word, sign) in [(" plus ", "+"), (" minus ", "-"), (" times ", "*"), (" divided by ", "/")] { t = t.replacingOccurrences(of: word, with: sign) }
        // A plain number, a date or a phone number isn't a sum.
        guard t.contains(where: \.isNumber), t.dropFirst().contains(where: { "+-*/^%x\u{00D7}\u{00F7}".contains($0) }),
              t.range(of: #"^[0-9]{2,4}-[0-9]{1,4}-[0-9]{1,4}$"#, options: .regularExpression) == nil, let v = Calculator.result(t) else { return nil }
        return Calculator.show(v)
    }

    private enum Kind { case length, mass, volume, speed, data, time, area, heat }
    /// Names, kind, size in the base unit, and how to write it. Heat is worked out separately.
    private static let units: [(names: [String], kind: Kind, size: Double, sign: String)] = [
        (["mm", "millimeter", "millimetre"], .length, 0.001, "mm"), (["cm", "centimeter", "centimetre"], .length, 0.01, "cm"),
        (["m", "meter", "metre"], .length, 1, "m"), (["km", "kilometer", "kilometre"], .length, 1000, "km"),
        (["in", "inch", "inches"], .length, 0.0254, "in"), (["ft", "foot", "feet"], .length, 0.3048, "ft"),
        (["yd", "yard"], .length, 0.9144, "yd"), (["mi", "mile"], .length, 1609.344, "mi"),
        (["mg", "milligram"], .mass, 0.000001, "mg"), (["g", "gram"], .mass, 0.001, "g"), (["kg", "kilo", "kilogram"], .mass, 1, "kg"),
        (["t", "tonne"], .mass, 1000, "t"), (["oz", "ounce"], .mass, 0.028349523125, "oz"), (["lb", "lbs", "pound"], .mass, 0.45359237, "lb"),
        (["st", "stone"], .mass, 6.35029318, "st"),
        (["ml", "milliliter", "millilitre"], .volume, 0.001, "ml"), (["l", "liter", "litre"], .volume, 1, "l"),
        (["tsp", "teaspoon"], .volume, 0.00492892159375, "tsp"), (["tbsp", "tablespoon"], .volume, 0.01478676478125, "tbsp"),
        (["cup"], .volume, 0.2365882365, "cups"), (["pt", "pint"], .volume, 0.473176473, "pt"), (["gal", "gallon"], .volume, 3.785411784, "gal"),
        (["km/h", "kmh", "kph"], .speed, 1 / 3.6, "km/h"), (["mph"], .speed, 0.44704, "mph"), (["m/s"], .speed, 1, "m/s"), (["knot", "kn"], .speed, 0.514444444444, "kn"),
        (["byte"], .data, 1, "bytes"), (["kb", "kilobyte"], .data, 1e3, "KB"), (["mb", "megabyte"], .data, 1e6, "MB"), (["gb", "gigabyte"], .data, 1e9, "GB"),
        (["tb", "terabyte"], .data, 1e12, "TB"), (["mib"], .data, 1_048_576, "MiB"), (["gib"], .data, 1_073_741_824, "GiB"),
        (["s", "sec", "second"], .time, 1, "s"), (["min", "minute"], .time, 60, "min"), (["h", "hr", "hour"], .time, 3600, "h"),
        (["day"], .time, 86400, "days"), (["week"], .time, 604800, "weeks"),
        (["m2", "sqm", "square meter", "square metre"], .area, 1, "m\u{00B2}"), (["ft2", "sqft", "square foot", "square feet"], .area, 0.09290304, "ft\u{00B2}"),
        (["acre"], .area, 4046.8564224, "acres"), (["ha", "hectare"], .area, 10000, "ha"),
        (["c", "\u{00B0}c", "celsius"], .heat, 0, "\u{00B0}C"), (["f", "\u{00B0}f", "fahrenheit"], .heat, 0, "\u{00B0}F"), (["k", "kelvin"], .heat, 0, "K")]

    private static func unit(_ raw: String) -> (names: [String], kind: Kind, size: Double, sign: String)? {
        var name = raw.trimmingCharacters(in: .whitespaces)
        if name.hasPrefix("degrees ") { name = String(name.dropFirst(8)) }
        return units.first { $0.names.contains(name) } ?? units.first { u in name.count > 3 && u.names.contains { $0.count > 2 && $0 + "s" == name } }
    }

    private static func conversion(_ t: String) -> String? {
        // "5 foot 10 in cm", "6'2 to cm", and back again.
        if let g = Interpreter.groups("([0-9]{1,2}) ?(?:'|\u{2019}|ft|foot|feet)(?: and)? ?([0-9]{1,2}(?:\\.[0-9])?) ?(?:\"|\u{201D}|''|in|inch|inches)? (?:to|in|into|as) (cm|centimet(?:er|re)s?|m|met(?:er|re)s?)", t), let f = Double(g[1]), let n = Double(g[2]), n < 12 {
            let cm: Double = (f * 12 + n) * 2.54
            return g[3].hasPrefix("c") ? String(format: "%.0f cm", cm) : String(format: "%.2f m", cm / 100)
        }
        if let g = Interpreter.groups("([0-9.]+) ?(cm|centimet(?:er|re)s?|m|met(?:er|re)s?) (?:to|in|into|as) (?:feet|foot|ft) and (?:inches|in)", t), let v = Double(g[1]) {
            let inches = ((g[2].hasPrefix("c") ? v : v * 100) / 2.54).rounded()
            return inches > 0 && inches < 100_000 ? "\(Int(inches) / 12) feet \(Int(inches) % 12)" : nil
        }
        guard let re = try? NSRegularExpression(pattern: #"^(-?[0-9][0-9,]*\.?[0-9]*|-?\.[0-9]+) ?(.+?) (?:to|in|into|as) (.+)$"#),
              let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
        let g = (1...3).map { String(t[Range(m.range(at: $0), in: t)!]) }
        guard let v = Double(g[0].replacingOccurrences(of: ",", with: "")), let from = unit(g[1]), let to = unit(g[2]), from.kind == to.kind else { return nil }
        var out = v * from.size / (to.size == 0 ? 1 : to.size)
        if from.kind == .heat {
            let c = from.sign.hasSuffix("F") ? (v - 32) / 1.8 : from.sign == "K" ? v - 273.15 : v
            out = to.sign.hasSuffix("F") ? c * 1.8 + 32 : to.sign == "K" ? c + 273.15 : c
        }
        return "\(String(format: "%.6g", out == 0 ? 0 : out).contains("e") ? Calculator.show(out) : String(format: "%.6g", out == 0 ? 0 : out)) \(to.sign)"
    }

    /// Holidays that fall on another day every year.
    static func moving(_ t: String, now: Date, past: Bool) -> Date? {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        let today = c.startOfDay(for: now), year = c.component(.year, from: now)
        func day(_ y: Int) -> Date? {
            switch t {
            case "easter", "easter sunday", "good friday", "easter monday":
                let a = y % 19, b = y / 100, d = y % 100, e = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30
                let f = (32 + 2 * (b % 4) + 2 * (d / 4) - e - d % 4) % 7, g = (a + 11 * e + 22 * f) / 451, n = e + f - 7 * g + 114
                return c.date(from: DateComponents(year: y, month: n / 31, day: n % 31 + 1)).flatMap { c.date(byAdding: .day, value: t == "good friday" ? -2 : t == "easter monday" ? 1 : 0, to: $0) }
            case "thanksgiving": return c.date(from: DateComponents(year: y, month: 11, weekday: 5, weekdayOrdinal: 4))
            default: return nil
            }
        }
        return (past ? [year, year - 1] : [year, year + 1]).lazy.compactMap(day).first { past ? $0 <= today : $0 >= today }
    }

    static func place(_ s: String) -> TimeZone? {
        let t = s.trimmingCharacters(in: .whitespaces).lowercased()
        if ["here", "me", "us", "my time", "home"].contains(t) { return .current }
        let key = t.replacingOccurrences(of: " ", with: "_")
        return (zones[t] ?? TimeZone.knownTimeZoneIdentifiers.first { $0.lowercased().hasSuffix("/" + key) }).flatMap { TimeZone(identifier: $0) }
    }

    static func date(_ raw: String, now: Date, past: Bool) -> Date? {
        var t = raw.trimmingCharacters(in: .whitespaces)
        t = ["christmas": "25 december", "christmas day": "25 december", "christmas eve": "24 december", "new year": "1 january", "new year's": "1 january",
             "new year's day": "1 january", "new year's eve": "31 december", "halloween": "31 october", "valentine's day": "14 february", "new years": "1 january", "new years eve": "31 december", "boxing day": "26 december"][t] ?? t
        if let d = moving(t, now: now, past: past) { return d }
        t = t.replacingOccurrences(of: "([0-9])(?:st|nd|rd|th)\\b", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: " of ", with: " ").replacingOccurrences(of: ",", with: "")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let today = calendar.startOfDay(for: now), f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.isLenient = false
        for format in ["yyyy-MM-dd", "d MMMM yyyy", "MMMM d yyyy", "d MMM yyyy", "MMM d yyyy"] {
            f.dateFormat = format
            if let d = f.date(from: t) { return d }
        }
        let year = calendar.component(.year, from: now)
        // Without a year, it is the next one to come, or the last one gone. Eight years reaches a 29 February.
        for y in past ? Array((year - 8...year).reversed()) : Array(year...year + 8) {
            for format in ["d MMMM yyyy", "MMMM d yyyy", "d MMM yyyy", "MMM d yyyy"] {
                f.dateFormat = format
                if let d = f.date(from: "\(t) \(y)"), past ? d <= today : d >= today { return d }
            }
        }
        return nil
    }

    private static func days(_ t: String, now: Date) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        func count(_ a: Date, _ b: Date) -> Int { calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? 0 }
        func words(_ n: Int) -> String { "\(n) day\(abs(n) == 1 ? "" : "s")" }
        // "What day is Christmas"
        if let g = Interpreter.groups("(?:what|which) (?:day|weekday)(?: of the week)? (?:is|was|will be|does|will) (?:the )?(.+?)(?: (?:on|be on|fall on|be|this year))?", t), !["it", "today", "it today"].contains(g[1]), let d = date(g[1], now: now, past: t.contains(" was ")) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = calendar; f.dateFormat = "EEEE, d MMMM yyyy"
            return f.string(from: d)
        }
        for lead in ["how many ", "how ", ""] where t.hasPrefix(lead) {
            let q = t.dropFirst(lead.count)
            // "how long until 5 pm" is hours and minutes, not days.
            for start in ["long until ", "long till ", "long is it until ", "long is it till "] where q.hasPrefix(start) {
                let rest = String(q.dropFirst(start.count))
                if let g = Interpreter.groups("(?:at )?([0-9]{1,2})(?::([0-9]{2}))? ?(am|pm|a\\.m\\.?|p\\.m\\.?|o'clock)?|(noon|midday|midnight)", rest) {
                    var h = Int(g[1]) ?? (g[4] == "midnight" ? 0 : 12)
                    let m = Int(g[2]) ?? 0, half = g[3].prefix(1)
                    guard h < 24, m < 60, g[1].isEmpty || half.isEmpty || half == "o" || (1...12).contains(h) else { return nil }
                    if half == "p", h < 12 { h += 12 } else if half == "a", h == 12 { h = 0 }
                    func next(_ h: Int) -> Date? { calendar.nextDate(after: now, matching: DateComponents(hour: h, minute: m), matchingPolicy: .nextTime) }
                    // "Until 5" is whichever 5 comes first.
                    let times = [next(h), !g[1].isEmpty && (half.isEmpty || half == "o") && h < 12 ? next(h + 12) : nil].compactMap { $0 }
                    guard let at = times.min() else { return nil }
                    let left = Int((at.timeIntervalSince(now) / 60).rounded(.up)), hours = left / 60, minutes = left % 60
                    return [hours > 0 ? "\(hours) hour\(hours == 1 ? "" : "s")" : "", minutes > 0 ? "\(minutes) minute\(minutes == 1 ? "" : "s")" : ""].filter { !$0.isEmpty }.joined(separator: " and ")
                }
                guard let d = date(rest, now: now, past: false) else { return nil }
                return words(count(now, d))
            }
            for (start, past) in [("days until ", false), ("days till ", false), ("days to ", false), ("days since ", true)] where q.hasPrefix(start) {
                guard let d = date(String(q.dropFirst(start.count)), now: now, past: past) else { return nil }
                return words(past ? count(d, now) : count(now, d))
            }
            if q.hasPrefix("days between "), let r = q.range(of: " and "),
               let a = date(String(q[q.index(q.startIndex, offsetBy: 13)..<r.lowerBound]), now: now, past: false), let b = date(String(q[r.upperBound...]), now: now, past: false) {
                return words(abs(count(a, b)))
            }
        }
        return nil
    }
}

// MARK: - Emoji

/// Finds emoji and symbols by the names Unicode gives them, which macOS already knows.
enum Emoji {
    struct Found: Hashable { var text: String; var name: String }

    private static let all: [(found: Found, words: [String], emoji: Bool)] = {
        var list: [(Found, [String], Bool)] = []
        for n in Array(0xA1...0xFF) + Array(0x2010...0x2BFF) + Array(0x1F300...0x1FAFF) as [UInt32] {
            guard let u = Unicode.Scalar(n), let name = u.properties.name?.lowercased() else { continue }
            let p = u.properties, emoji = p.isEmoji && n > 0xFF
            if p.isEmojiModifier || name.contains("box drawings") || name.contains("braille") { continue }
            guard emoji || [.mathSymbol, .currencySymbol, .otherSymbol, .otherPunctuation, .dashPunctuation].contains(p.generalCategory) else { continue }
            list.append((Found(text: String(Character(u)) + (emoji && !p.isEmojiPresentation ? "\u{FE0F}" : ""), name: name.prefix(1).uppercased() + name.dropFirst()),
                         name.split { !$0.isLetter && !$0.isNumber }.map(String.init), emoji))
        }
        return list
    }()
    /// Everyday words for things Unicode calls something else.
    private static let alias = ["lol": "tears of joy", "laugh": "tears of joy", "laughing": "tears of joy", "love": "heart", "sad": "disappointed", "happy": "smiling",
                                "cool": "sunglasses", "party": "party popper", "yes": "thumbs up", "no": "thumbs down", "like": "thumbs up", "cry": "crying", "angry": "angry",
                                "tick": "check mark", "checkmark": "check mark", "poop": "pile of poo", "think": "thinking", "celebrate": "party popper", "hundred": "hundred points", "clap": "clapping"]

    static func find(_ query: String) -> [Found] {
        let q = query.lowercased(), wanted = (alias[q] ?? q).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !wanted.isEmpty else { return [] }
        return all.compactMap { e -> (Found, Int)? in
            guard wanted.allSatisfy({ w in e.words.contains { $0.hasPrefix(w) } }) else { return nil }
            let exact = wanted.allSatisfy { e.words.contains($0) }
            return (e.found, (e.emoji ? 0 : 1000) + (exact ? 0 : 500) + e.words.count * 10)
        }
        .enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.prefix(10).map(\.element.0)
    }
}

// MARK: - Bookmarks

struct Bookmark: Hashable {
    var name: String
    var url: String

    /// Reads the file that Chrome and the browsers built on it keep.
    static func chromium(_ data: Data) -> [Bookmark] {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let roots = top["roots"] as? [String: Any] else { return [] }
        var found: [Bookmark] = []
        var waiting = roots.keys.sorted().reversed().compactMap { roots[$0] as? [String: Any] }
        while let node = waiting.popLast(), found.count < 20000 {
            if let u = node["url"] as? String { found.append(Bookmark(name: node["name"] as? String ?? "", url: u)) }
            waiting += (node["children"] as? [[String: Any]] ?? []).reversed()
        }
        return found
    }

    /// Bookmarks with every word in their name or address, names first.
    static func search(_ list: [Bookmark], _ query: String) -> [Bookmark] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        var seen: Set<String> = []
        return list.filter { b in
            guard let u = URL(string: b.url), u.host != nil, u.scheme == "https" || u.scheme == "http" else { return false }
            let text = (b.name + " " + b.url).lowercased()
            return words.allSatisfy(text.contains) && seen.insert(b.url).inserted
        }
        .enumerated().sorted { a, b in
            func rank(_ x: Bookmark) -> Int { words.allSatisfy(x.name.lowercased().contains) ? 0 : 1 }
            return (rank(a.element), a.offset) < (rank(b.element), b.offset)
        }
        .map(\.element)
    }
}

/// Copied texts, newest first. Lives in memory; only pinned texts are saved, in the settings.
struct ClipList {
    private(set) var items: [String] = []
    static let limit = 200

    mutating func add(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= 200_000 else { return }
        items.removeAll { $0 == text }
        items.insert(text, at: 0)
        if items.count > ClipList.limit { items.removeLast(items.count - ClipList.limit) }
    }
    mutating func remove(_ text: String) { items.removeAll { $0 == text } }
    mutating func clear() { items = [] }
    func search(_ query: String, pinned: [String]) -> [String] {
        let q = query.lowercased()
        return (pinned + items.filter { !pinned.contains($0) }).filter { q.isEmpty || $0.lowercased().contains(q) }
    }
    /// Password managers mark what they copy, and those marks are respected.
    static func isPrivate(_ types: [String]) -> Bool {
        types.contains { ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"].contains($0) }
    }
}

// MARK: - Reminders

struct Reminder: Hashable {
    var title: String
    var date: Date?
    var hasTime = true

    /// "tomorrow at 6:00 PM", to show what was understood before anything is saved.
    func when(now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date else { return "No date" }
        let f = DateFormatter()
        f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: "en_US_POSIX")
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        f.dateFormat = days > 300 ? "EEEE d MMMM yyyy" : "EEEE d MMMM"
        let day = days == 0 ? "Today" : days == 1 ? "Tomorrow" : f.string(from: date)
        f.dateFormat = "h:mm a"
        return hasTime ? "\(day) at \(f.string(from: date))" : day
    }

    static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> Reminder? {
        guard var t = Interpreter.groups("(?:please )?(?:remind me|set a reminder|add a reminder|new reminder)(?: |: ?)(.+)", raw)?[1] else { return nil }
        t = " " + t.split(separator: " ").joined(separator: " ") + " "
        let number = "([0-9]+|an?|one|two|three|four|five|six|seven|eight|nine|ten|fifteen|twenty|thirty|forty|sixty|half an)"
        func take(_ pattern: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
            // The last mention is the date: "read the friday report on monday".
            guard let m = re.matches(in: t, range: NSRange(t.startIndex..., in: t)).last, let r = Range(m.range, in: t) else { return nil }
            let g = (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: t).map { String(t[$0]).lowercased() } ?? "" }
            t.replaceSubrange(r, with: " ")
            return g
        }
        func finish(_ date: Date?, _ hasTime: Bool) -> Reminder? {
            var title = t.split(separator: " ").joined(separator: " ")
            for lead in ["to ", "that ", "about "] where title.lowercased().hasPrefix(lead) { title = String(title.dropFirst(lead.count)); break }
            title = title.trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
            guard !title.isEmpty else { return nil }
            return Reminder(title: title.prefix(1).uppercased() + title.dropFirst(), date: date, hasTime: hasTime)
        }
        var day: Date?, evening = false
        if let g = take(" in \(number) ?(minutes?|mins?|hours?|hrs?|days?|weeks?) ") {
            let n = Double(g[1]) ?? (g[1] == "half an" ? 0.5 : g[1].hasPrefix("a") ? 1 : ClickParser.numbers[g[1]] ?? ["fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "sixty": 60][g[1]] ?? 1)
            if g[2].hasPrefix("m") || g[2].hasPrefix("h") { return finish(now.addingTimeInterval(n * (g[2].hasPrefix("m") ? 60 : 3600)), true) }
            guard let day = calendar.date(byAdding: .day, value: Int(n) * (g[2].hasPrefix("w") ? 7 : 1), to: calendar.startOfDay(for: now)) else { return nil }
            return at(day, given: true)
        }
        if take(" tonight ") != nil { day = calendar.startOfDay(for: now); evening = true }
        else if take(" today ") != nil { day = calendar.startOfDay(for: now) }
        else if take(" (?:the )?day after tomorrow ") != nil { day = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) }
        else if take(" tomorrow ") != nil { day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) }
        else if let g = take(" (?:on |this |next )+(sunday|monday|tuesday|wednesday|thursday|friday|saturday) ") {
            let wanted = (["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"].firstIndex(of: g[1]) ?? 0) + 1
            var ahead = (wanted - calendar.component(.weekday, from: now) + 7) % 7
            if ahead == 0 { ahead = 7 }
            day = calendar.date(byAdding: .day, value: ahead, to: calendar.startOfDay(for: now))
        } else {
            let months = "(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec|january|february|march|april|june|july|august|september|october|november|december)"
            let before = t
            if let g = take(" on (?:the )?([0-9]{1,2}(?:st|nd|rd|th)?(?: of)? \(months)(?: [0-9]{4})?|\(months) [0-9]{1,2}(?:st|nd|rd|th)?(?:,? [0-9]{4})?|[0-9]{4}-[0-9]{2}-[0-9]{2}) ") {
                if let d = Answers.date(g[1], now: now, past: false) { day = d } else { t = before }
            }
        }
        return at(day, given: day != nil)

        func at(_ day: Date?, given: Bool) -> Reminder? {
            var hour: Int?, minute = 0
            if take(" at (?:noon|midday) ") != nil { hour = 12 }
            else if take(" at midnight ") != nil { hour = 0 }
            else if let g = take(" (?:at |by )?([0-9]{1,2})(?:[:.]([0-9]{2}))? ?([ap])\\.?m\\.? ") , let h = Int(g[1]), (1...12).contains(h), (Int(g[2]) ?? 0) < 60 {
                hour = h % 12 + (g[3] == "p" ? 12 : 0); minute = Int(g[2]) ?? 0
            } else if let g = take(" at ([0-9]{1,2})(?::([0-9]{2}))?(?: o'?clock)? "), let h = Int(g[1]), h < 24, (Int(g[2]) ?? 0) < 60 {
                minute = Int(g[2]) ?? 0
                // "at 6" is more likely the evening than before dawn.
                hour = h >= 1 && h < 7 && g[2].isEmpty || evening && h < 12 ? h + 12 : h
            } else if take(" (?:in the )?morning ") != nil { hour = 9 }
            else if take(" (?:in the )?afternoon ") != nil { hour = 15 }
            else if take(" (?:in the )?evening ") != nil { hour = 19 }
            else if evening { hour = 20 }
            guard let hour else { return finish(day, false) }
            guard var d = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day ?? now) else { return nil }
            if !given, d <= now { d = calendar.date(byAdding: .day, value: 1, to: d) ?? d }
            return finish(d, true)
        }
    }
}

// MARK: - Terminal

/// Looks for what deserves a question before a typed command or script runs. It catches the obvious cases, not every one.
enum ShellCheck: Equatable {
    case fine
    case risky(String)

    static func of(_ command: String) -> ShellCheck {
        let t = command.lowercased()
        func has(_ pattern: String) -> Bool { t.range(of: pattern, options: .regularExpression) != nil }
        // Where a program's name can stand: at the start, after a separator, or after words that only pass it on.
        let start = #"(?:^|[;&|(`\n{]|\$\(|\b(?:sudo|doas|env|exec|command|nohup|time|xargs|npx|bunx|eval|then|do|else)\s)\s*(?:-[a-z-]+\s+|[a-z_][a-z0-9_]*=\S*\s+)*["'\\]?(?:[~a-z0-9_./$-]*/)?"#
        for (pattern, why) in [
            (start + #"(?:sudo|doas)\b"#, "It runs as the administrator of this Mac"),
            (start + #"(?:rm|rmdir|srm|shred|unlink)\b"#, "It deletes files without using the Trash"),
            (#"\bfind\b.*\s-(?:delete|exec\s+rm)\b|\bgit\s+(?:clean|reset\s+--hard)\b"#, "It deletes files without using the Trash"),
            (start + #"(?:diskutil|dd|fdisk|gpt|asr|newfs\w*|mkfs\S*|hdiutil)\b"#, "It can erase or change disks"),
            (#"(?:curl|wget)\b[^;\n]*\|\s*(?:sudo\s+)?(?:\S*/)?(?:(?:ba|z|da|fi)?sh|python3?|perl|ruby|node|osascript)\b"#, "It runs something it downloads"),
            (#"(?:sh|source|eval|\.)\s+(?:-c\s+)?["']?(?:<\(|\$\(|`)\s*(?:curl|wget)\b"#, "It runs something it downloads"),
            (#"\b(?:chmod|chown)\s+-\w*r"#, "It changes who may use many files at once"),
            (#">\s*/dev/(?:r?disk|sd)"#, "It can erase or change disks"),
            (start + #"(?:shutdown|reboot|halt)\b"#, "It turns off the Mac"),
            (#":\(\)\s*\{"#, "It can freeze the Mac")] where has(pattern) { return .risky(why) }
        return .fine
    }
}

/// Text as a terminal would show it, without color codes.
func plainTerminalText(_ s: String) -> String {
    s.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]|\u{1B}\\][^\u{07}]*\u{07}", with: "", options: .regularExpression).replacingOccurrences(of: "\r\n", with: "\n")
}

/// Pages that ask someone to sign in or sign up. Those belong in the browser, where passwords are saved.
enum SignIn {
    static func isPage(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        let path = url.path.lowercased()
        if path.contains("logout") { return false }
        if ["accounts.spotify.com", "accounts.google.com", "appleid.apple.com"].contains(host) { return true }
        return host == "www.spotify.com" && path.contains("signup") || (host == "facebook.com" || host.hasSuffix(".facebook.com")) && (path.contains("login") || path.contains("oauth"))
    }
}

// MARK: - Microphones

struct Mic: Equatable {
    static let builtIn = "", system = "system"
    var id: String
    var name: String
    var isBuiltIn: Bool

    /// The one to listen through, or nil when it isn't there. Never quietly another one.
    static func pick(_ choice: String, from all: [Mic], system: String?) -> Mic? {
        switch choice {
        case builtIn: return all.first(where: \.isBuiltIn)
        case Mic.system: return all.first { $0.id == system }
        default: return all.first { $0.id == choice }
        }
    }
}

// MARK: - Spotify

enum Spotify {
    /// The same music as an address the Spotify app opens.
    static func appLink(_ raw: String) -> URL? {
        guard let p = embed(raw)?.pathComponents, p.count == 4 else { return nil }
        return URL(string: "spotify:\(p[2]):\(p[3])")
    }
    static func isPlayer(_ url: URL) -> Bool { url.path.hasPrefix("/embed/") }
    static func page(_ raw: String) -> URL? {
        guard let p = embed(raw)?.pathComponents, p.count == 4 else { return nil }
        return URL(string: "https://open.spotify.com/\(p[2])/\(p[3])")
    }
    /// The player page for a link copied from Spotify, or nothing if it isn't one.
    static func embed(_ raw: String) -> URL? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines), kinds = "(track|album|playlist|artist|show|episode)"
        for p in ["https?://open\\.spotify\\.com/(?:intl-[a-z]+/)?(?:embed/)?\(kinds)/([A-Za-z0-9]{10,40})(?:[/?#].*)?", "spotify:\(kinds):([A-Za-z0-9]{10,40})"] {
            if let g = Interpreter.groups(p, t) { return URL(string: "https://open.spotify.com/embed/\(g[1].lowercased())/\(g[2])") }
        }
        return nil
    }
    static func search(_ query: String) -> URL? { Interpreter.fill(query.isEmpty ? "https://open.spotify.com/search" : "https://open.spotify.com/search/results/{query}", query) }
}

/// What the Spotify app is playing.
struct NowPlaying: Equatable {
    var playing: Bool
    var title: String
    var artist: String
    var length: Double
    var position: Double
    /// When the position was right.
    var at: Date
    var track = ""

    func position(on date: Date) -> Double { min(max(playing ? position + date.timeIntervalSince(at) : position, 0), max(length, 0)) }

    /// From the message the Spotify app sends out whenever something changes. Nil when it stopped.
    init?(_ info: [AnyHashable: Any], at: Date = Date()) {
        guard let state = info["Player State"] as? String, state != "Stopped", let title = info["Name"] as? String else { return nil }
        self.init(playing: state == "Playing", title: title, artist: info["Artist"] as? String ?? "", length: ((info["Duration"] as? NSNumber)?.doubleValue ?? 0) / 1000,
                  position: (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0, at: at, track: info["Track ID"] as? String ?? "")
    }
    init(playing: Bool, title: String, artist: String, length: Double, position: Double, at: Date, track: String = "") {
        self.playing = playing; self.title = title; self.artist = artist; self.length = length; self.position = position; self.at = at; self.track = track
    }
}

// MARK: - History

/// What was typed, newest first.
struct CommandHistory: Codable, Equatable {
    private(set) var items: [String] = []
    mutating func add(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 300 else { return }
        items.removeAll { $0 == t }
        items.insert(t, at: 0)
        if items.count > 200 { items.removeLast(items.count - 200) }
    }
    mutating func clear() { items = [] }

    /// Terminal commands, texts to translate and password searches are left out.
    static func keeps(_ actions: [Action]) -> Bool {
        !actions.contains {
            guard case .tool(let t) = $0 else { return false }
            switch t {
            case .terminal, .translate, .passwords, .history, .clearHistory, .ability(.type), .ability(.edit), .ability(.write), .ability(.people), .ability(.keep): return true
            default: return false
            }
        }
    }
}

extension Action {
    /// Whether it could do harm with nobody watching.
    var isPowerful: Bool {
        switch self {
        case .click, .clickText, .tool(.terminal), .tool(.deleteCommand): return true
        case .tool(.ability(let a)): return a.isPowerful
        case .runCommand(let c, _), .runFilled(let c, _, _): return c.command.isPowerful
        default: return false
        }
    }
}

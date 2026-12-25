import Foundation

/// Things Lily can do that came after 1.0. Each says how it is asked for, what it is called and which picture it has, so that
/// adding one means adding it here and in AbilityRunner.swift.
enum Ability: Hashable {
    case showNumbers
    case showGrid
    case followUp(Bool)
    case small(Bool)
    /// The end of a conversation. Nothing is done.
    case thanks
    case type(String)
    /// The keys, how often, and what that is called if it has a name.
    case press(KeyChord, Int, String)
    case scratch
    case dictate(Bool)
    case menu(String)
    case menuPath([String], Int32)
    case teach(Teaching)
    case money(MoneyQuestion)
    case weather(WeatherQuestion)
    case homeCity(String)
    case timer(TimerRequest)

    var title: String {
        switch self {
        case .showNumbers: return "Number everything that can be clicked"
        case .showGrid: return "Show a grid to click anywhere"
        case .followUp(let on): return on ? "Listen on after a command" : "Stop listening after each command"
        case .small(let on): return on ? "Show a small bar when called" : "Show the whole interface when called"
        case .thanks: return "You're welcome"
        case .type(let t): return "Type \u{201C}\(t)\u{201D}"
        case .press(let k, let n, let name): return (name.isEmpty ? "Press \(k.label)" : name) + (n > 1 ? ", \(n) times" : "")
        case .scratch: return "Take back what was just typed"
        case .dictate(let on): return on ? "Type everything you say" : "Stop dictating"
        case .menu(let q): return "Choose \u{201C}\(q)\u{201D} in the menus"
        case .menuPath(let p, _): return p.last ?? ""
        case .money(let m): return "Convert \(Currency.show(m.amount, m.from))\(m.to.map { " to \(Currency.name($0))" } ?? "")"
        case .weather(let w): return (w.kind == .rain ? "Check for rain" : "Show the weather") + (w.city.map { " in \($0)" } ?? "") + (w.day == 1 ? " tomorrow" : "")
        case .homeCity(let c): return "Remember that your city is \(c)"
        case .timer(let t): return t.title
        case .teach(let t): return "Learn \u{201C}\(t.phrase)\u{201D}"
        }
    }

    var detail: String {
        switch self {
        case .showNumbers, .showGrid: return "Then say or type a number"
        case .followUp: return "The next command needs no name"
        case .small, .thanks: return "Lily"
        case .press(let k, _, let name): return name.isEmpty ? "In the app in front" : k.label
        case .type, .scratch, .menu, .menuPath: return "In the app in front"
        case .teach(let t): return t.meaning
        case .money: return "From frankfurter.dev"
        case .weather: return "From open-meteo.com"
        case .homeCity: return "For the weather"
        case .timer(let t): if case .alarm = t { return "This Mac has to be awake then" }; return ""
        case .dictate: return "Say \u{201C}stop dictating\u{201D} to end"
        }
    }

    var symbol: String {
        switch self {
        case .showNumbers: return "number.circle.fill"
        case .showGrid: return "square.grid.3x3.fill"
        case .followUp: return "bubble.left.and.bubble.right.fill"
        case .small: return "capsule.fill"
        case .thanks: return "heart.fill"
        case .type, .dictate: return "character.cursor.ibeam"
        case .press: return "keyboard.fill"
        case .scratch: return "delete.left.fill"
        case .menu, .menuPath: return "filemenu.and.selection"
        case .teach: return "graduationcap.fill"
        case .money: return "dollarsign.arrow.circlepath"
        case .weather: return "cloud.sun.fill"
        case .homeCity: return "house.fill"
        case .timer(let t): return t.symbol
        }
    }

    /// Whether it may only run by itself when "Let it run scripts and clicks without me" is on.
    var isPowerful: Bool {
        switch self { case .type, .press, .scratch, .dictate, .menu, .menuPath, .teach: return true; default: return false }
    }

    static func parse(_ text: String, _ i: Interpreter, now: Date) -> Ability? {
        func said(_ pattern: String) -> Bool { Interpreter.groups(pattern, text) != nil }
        if said("(?:show|display|give me|turn on)(?: me)? (?:the |all )?(?:numbers|labels|hints)|number (?:everything|the buttons|the screen)|what can i click") { return .showNumbers }
        if said("(?:show|display|give me|turn on)(?: me)? (?:the |a |mouse )*grid|mouse grid") { return .showGrid }
        for (word, on) in [("on", true), ("off", false)] {
            if said("(?:turn )?(?:the )?(?:follow[ -]?ups?|conversation)(?: mode)? \(word)|turn \(word) (?:the )?(?:follow[ -]?ups?|conversation)(?: mode)?") { return .followUp(on) }
            if said("(?:turn )?(?:the )?(?:small|compact|mini)(?: mode| bar)? \(word)|turn \(word) (?:the )?(?:small|compact|mini)(?: mode| bar)?") { return .small(on) }
        }
        if said("(?:go |be |stay )(?:small|compact)|(?:small|compact|mini) mode") { return .small(true) }
        if said("(?:go |be |stay )(?:big|full)|full mode") { return .small(false) }
        if said("(?:start |begin )?(?:dictating|dictation|dictate)(?: mode)?|take (?:a )?dictation|type (?:what|everything) i say") { return .dictate(true) }
        if said("(?:stop|end|finish) (?:dictating|dictation|typing)|dictation off") { return .dictate(false) }
        if let m = MoneyQuestion.parse(text) { return .money(m) }
        if let t = TimerRequest.parse(text) { return .timer(t) }
        if let c = Interpreter.groups("(?:my|set my|set the|remember my) (?:home )?(?:city|town|location) (?:is|to|as) (.+)|i live in (.+)", text)?.dropFirst().first(where: { !$0.isEmpty }) { return .homeCity(c) }
        if let w = WeatherQuestion.parse(text) { return .weather(w) }
        if let g = Interpreter.groups("(?:search |look in )?(?:the )?menus?(?: item| command| bar)? (?:for )?(.+)", text) { return .menu(g[1]) }
        if let g = Interpreter.groups("(?:choose|pick|select|click|press) (.+?) (?:from|in|on) (?:the )?(?:(.+?) )?menu(?: bar)?", text) { return .menu((g[2].isEmpty ? "" : g[2] + " ") + g[1]) }
        if let g = Interpreter.groups("(?:open |show |click )?(?:the )?(file|edit|view|window|help|format|insert|tools|history|bookmarks|go|layout|arrange|image|select|filter|selection|terminal|run|develop) menu", text) { return .menu(g[1]) }
        if said("scratch that|delete that|take that back|erase that") { return .scratch }
        for e in KeyChord.everyday where said(e.said) { return .press(e.chord, 1, e.title) }
        if said("(?:insert |add )?(?:a )?new line") { return .press(KeyChord(key: .named(36, "Return")), 1, "New line") }
        if said("enter|return|escape") { return KeyChord.parse(text).map { .press($0, 1, "") } }
        if let g = Interpreter.groups("(?:press|hit|push|use)(?: the)? (?:keys? )?(.+?)(?: key)?(?: (once|twice|[a-z0-9-]+ times))?", text), let k = KeyChord.parse(g[1]) {
            let n = g[2].isEmpty || g[2].lowercased() == "once" ? 1 : g[2].lowercased() == "twice" ? 2 : SpokenNumber.parse(String(g[2].dropLast(6))) ?? 1
            return .press(k, min(max(n, 1), 50), "")
        }
        if said(Ability.polite) { return .thanks }
        return nil
    }

    private static let polite = "(?:no |ok |okay )?(?:thanks|thank you|thankyou|cheers)(?: (?:so much|very much|a lot|lily|you))?|(?:no,? )?that'?s (?:all|it|everything)(?: thanks| for now)?"
    /// Whether this ends a conversation, as an answer to "Anything else?".
    static func isGoodbye(_ words: String) -> Bool { Interpreter.groups(polite + "|(?:no,? )?(?:nothing(?: else)?|nope|no)|stop(?: listening)?|(?:good ?)?bye|cancel|never ?mind", Interpreter.clean(words)) != nil }
}

/// Numbers as people say them.
enum SpokenNumber {
    private static let small = ["zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13,
                                "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19]
    private static let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fourty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
    /// What the recognizer writes for a number said by itself.
    private static let alike = ["won": 1, "to": 2, "too": 2, "tree": 3, "for": 4, "fore": 4, "ate": 8, "tin": 10]

    /// "14", "fourteen", "twenty-three", "one hundred and five", "2 0" for twenty said digit by digit.
    static func parse(_ raw: String) -> Int? {
        let words = raw.lowercased().replacingOccurrences(of: "-", with: " ").split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0 != "and" }
        guard !words.isEmpty, words.count <= 6 else { return nil }
        if words.count == 1 { return Int(words[0]) ?? small[words[0]] ?? tens[words[0]] ?? alike[words[0]] ?? (words[0] == "hundred" ? 100 : nil) }
        if words.allSatisfy({ $0.count == 1 && Int($0) != nil }) { return Int(words.joined()) }
        var total = 0, part = 0, last = Int.max
        for w in words {
            if w == "hundred" { guard part < 10, last != 100 else { return nil }; part = max(part, 1) * 100; last = 100 }
            else if w == "thousand" { guard part > 0 || total == 0 else { return nil }; total += max(part, 1) * 1000; part = 0; last = Int.max }
            else if let t = tens[w] { guard last >= 100 else { return nil }; part += t; last = 10 }
            else if let s = small[w] ?? Int(w).flatMap({ $0 < 1000 ? $0 : nil }) ?? (w == "a" ? 0 : nil) {
                guard last > 10 || (last == 10 && s < 10 && s > 0) else { return nil }
                part += s; last = 1
            } else { return nil }
        }
        return total + part
    }
}

/// What is said while numbers lie over the screen.
enum OverlayAnswer: Equatable {
    case pick(Int, ClickKind)
    /// Click where the grid is now.
    case here(ClickKind)
    case back, close

    static func parse(_ raw: String) -> OverlayAnswer? {
        let t = Interpreter.clean(raw)
        if Interpreter.groups("(?:hide|close|remove|stop)(?: the)?(?: numbers| labels| grid)?|cancel|never ?mind|escape|done|go away", t) != nil { return .close }
        if Interpreter.groups("(?:go )?back|undo|zoom out|bigger", t) != nil { return .back }
        guard let g = Interpreter.groups("(?:(double|right|left)[ -]?)?(?:(click|press|tap|choose|pick|open|select|hit)(?: on)?)? ?(?:(?:the )?(?:number|button|option) )?(.*?)", t) else { return nil }
        let kind: ClickKind = g[1].lowercased() == "double" ? .double : g[1].lowercased() == "right" ? .right : .left
        if g[3].isEmpty || ["here", "there", "it", "this", "that"].contains(g[3].lowercased()) { return g[1].isEmpty && g[2].isEmpty ? nil : .here(kind) }
        return SpokenNumber.parse(g[3]).flatMap { $0 > 0 ? .pick($0, kind) : nil }
    }
}

/// The part of the screen a grid covers, cut into nine each time one is chosen.
struct GridPlace: Equatable {
    private(set) var steps: [CGRect]
    var area: CGRect { steps[steps.count - 1] }
    init(_ area: CGRect) { steps = [area] }
    /// Reading order: 1 is the top left, 9 the bottom right.
    static func cell(_ n: Int, of r: CGRect) -> CGRect {
        CGRect(x: r.minX + CGFloat((n - 1) % 3) * r.width / 3, y: r.minY + CGFloat((n - 1) / 3) * r.height / 3, width: r.width / 3, height: r.height / 3)
    }
    /// False once the parts would be too small to matter.
    var canZoom: Bool { min(area.width, area.height) > 12 }
    mutating func zoom(_ n: Int) { if (1...9).contains(n), canZoom { steps.append(GridPlace.cell(n, of: area)) } }
    mutating func back() -> Bool { if steps.count > 1 { steps.removeLast(); return true }; return false }
}

/// A key with the ones held down with it, as in "command shift T".
struct KeyChord: Hashable {
    enum Key: Hashable { case letter(Character), named(Int, String) }
    struct Modifiers: OptionSet, Hashable {
        let rawValue: Int
        static let control = Modifiers(rawValue: 1), option = Modifiers(rawValue: 2), shift = Modifiers(rawValue: 4), command = Modifiers(rawValue: 8)
    }
    var key: Key
    var modifiers: Modifiers = []

    var label: String {
        var parts: [String] = []
        for (m, name) in [(Modifiers.control, "Control"), (.option, "Option"), (.shift, "Shift"), (.command, "Command")] where modifiers.contains(m) { parts.append(name) }
        switch key { case .letter(let c): parts.append(String(c).uppercased()); case .named(_, let n): parts.append(n) }
        return parts.joined(separator: " + ")
    }

    private static let held: [String: Modifiers] = ["command": .command, "cmd": .command, "shift": .shift, "option": .option, "alt": .option, "control": .control, "ctrl": .control]
    /// Key codes are the same on every Mac for these.
    private static let names: [String: (Int, String)] = {
        var all: [String: (Int, String)] = [
            "return": (36, "Return"), "enter": (36, "Return"), "tab": (48, "Tab"), "space": (49, "Space"), "spacebar": (49, "Space"), "space bar": (49, "Space"), "escape": (53, "Escape"), "esc": (53, "Escape"),
            "delete": (51, "Delete"), "backspace": (51, "Delete"), "forward delete": (117, "Forward Delete"), "up": (126, "Up"), "down": (125, "Down"), "left": (123, "Left"), "right": (124, "Right"),
            "up arrow": (126, "Up"), "down arrow": (125, "Down"), "left arrow": (123, "Left"), "right arrow": (124, "Right"), "arrow up": (126, "Up"), "arrow down": (125, "Down"), "arrow left": (123, "Left"), "arrow right": (124, "Right"),
            "home": (115, "Home"), "end": (119, "End"), "page up": (116, "Page Up"), "page down": (121, "Page Down")]
        for (n, code) in [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].enumerated() { all["f\(n + 1)"] = (code, "F\(n + 1)"); all["f \(n + 1)"] = (code, "F\(n + 1)") }
        return all
    }()
    private static let signs: [String: Character] = ["comma": ",", "period": ".", "dot": ".", "slash": "/", "minus": "-", "plus": "=", "equals": "=", "semicolon": ";"]

    /// "command shift T", "cmd+s", "enter". Nil if any word isn't a key.
    static func parse(_ raw: String) -> KeyChord? {
        var words = raw.lowercased().replacingOccurrences(of: "+", with: " ").split(separator: " ").map(String.init).filter { $0 != "and" && $0 != "key" && $0 != "the" }
        var modifiers: Modifiers = []
        while let w = words.first, let m = held[w] { modifiers.insert(m); words.removeFirst() }
        let last = words.joined(separator: " ")
        if let n = names[last] { return KeyChord(key: .named(n.0, n.1), modifiers: modifiers) }
        if let c = signs[last] { return KeyChord(key: .letter(c), modifiers: modifiers) }
        guard last.count == 1, let c = last.first, c.isASCII, c.isLetter || c.isNumber || ",.-=/;".contains(c) else { return nil }
        return KeyChord(key: .letter(c), modifiers: modifiers)
    }

    static func command(_ c: Character, _ more: Modifiers = []) -> KeyChord { KeyChord(key: .letter(c), modifiers: more.union(.command)) }

    /// What people call the everyday shortcuts, which are the same in nearly every Mac app.
    static let everyday: [(said: String, title: String, chord: KeyChord)] = [
        ("copy(?: (?:that|this|it))?", "Copy", command("c")), ("cut(?: (?:that|this|it))?", "Cut", command("x")), ("paste(?: (?:that|this|it|here))?", "Paste", command("v")),
        ("(?:select|highlight) (?:all|everything)", "Select everything", command("a")), ("undo(?: (?:that|this|it))?", "Undo", command("z")), ("redo(?: (?:that|this|it))?", "Redo", command("z", .shift)),
        ("save(?: (?:that|this|it|the file|the document))?", "Save", command("s")), ("print(?: (?:this|it|the page|the document))?", "Print", command("p")),
        ("(?:open )?(?:a )?new tab", "New tab", command("t")), ("close (?:the |this )?tab", "Close the tab", command("w")), ("(?:reopen|bring back|restore) (?:the |my )?(?:last |closed )*tab", "Reopen the last tab", command("t", .shift)),
        ("(?:go to )?(?:the )?next tab", "Next tab", KeyChord(key: .named(48, "Tab"), modifiers: .control)), ("(?:go to )?(?:the )?(?:previous|last) tab", "Previous tab", KeyChord(key: .named(48, "Tab"), modifiers: [.control, .shift])),
        ("(?:open )?(?:a )?new window", "New window", command("n")), ("close (?:the |this )?window", "Close the window", command("w")),
        ("(?:refresh|reload)(?: (?:the |this )?(?:page|tab|site))?", "Reload", command("r")), ("(?:go )?back(?: a page)?|previous page", "Go back", command("[")), ("(?:go )?forward(?: a page)?", "Go forward", command("]")),
        ("zoom in|(?:make (?:it|the text) )bigger", "Zoom in", command("=")), ("zoom out|(?:make (?:it|the text) )smaller", "Zoom out", command("-")), ("(?:actual|normal|reset) (?:size|zoom)", "Actual size", command("0")),
        ("(?:go |make it |enter |exit |leave |toggle )?full ?screen", "Full screen", command("f", .control)), ("find on (?:the |this )?page|search (?:the |this )page", "Find on the page", command("f")),
        ("(?:go to |scroll to )?(?:the )?top(?: of (?:the |this )?page)?", "Go to the top", KeyChord(key: .named(126, "Up"), modifiers: .command)), ("(?:go to |scroll to )(?:the )?(?:bottom|end)(?: of (?:the |this )?page)?", "Go to the bottom", KeyChord(key: .named(125, "Down"), modifiers: .command)),
    ]
}

/// One sentence said while dictating.
enum Dictation: Equatable {
    case text(String), scratch, stop, nothing

    static func parse(_ raw: String) -> Dictation {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines), plain = Interpreter.clean(t)
        if plain.isEmpty { return .nothing }
        if Interpreter.groups("(?:stop|end|finish) (?:dictating|dictation|typing)|stop listening|that's (?:all|it)", plain) != nil { return .stop }
        if Interpreter.groups("(?:scratch|delete|erase) that|take that back|undo that", plain) != nil { return .scratch }
        // "new line" and "new paragraph" can stand anywhere.
        var out = t
        for (said, sign) in [("[,.]? *new paragraph[,.]? *", "\n\n"), ("[,.]? *new line[,.]? *", "\n")] { out = out.replacingOccurrences(of: said, with: sign, options: [.regularExpression, .caseInsensitive]) }
        return .text(out.hasSuffix("\n") ? out : out + " ")
    }
}

/// How well words fit a menu command.
enum MenuMatch {
    /// From here on it is what was meant, and it is chosen without asking.
    static let sure = 90

    static func find(_ query: String, in all: [[String]]) -> [(path: [String], score: Int)] {
        all.compactMap { p in let s = score(query, p); return s > 0 ? (p, s) : nil }.sorted { ($1.score, $0.path.count, $0.path.joined()) < ($0.score, $1.path.count, $1.path.joined()) }
    }

    static func score(_ query: String, _ path: [String]) -> Int {
        guard let title = path.last else { return 0 }
        let q = Interpreter.squash(query), t = Interpreter.squash(title), whole = Interpreter.squash(path.joined())
        if q.isEmpty || t.isEmpty { return 0 }
        if q == t { return 100 }
        if q == whole || path.count > 1 && q == Interpreter.squash(path[0] + title) { return 98 }
        // "zoom out" for "Zoom Out", and "export pdf" for "File > Export as PDF\u{2026}"
        if t.hasPrefix(q) { return 80 }
        let words = query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init), last = title.lowercased(), all = path.joined(separator: " ").lowercased()
        if words.allSatisfy({ last.contains($0) }) { return 70 }
        if words.allSatisfy({ all.contains($0) }) { return 60 }
        return q.count > 4 && Interpreter.distance(q, t) <= 1 ? 50 : 0
    }
}

/// "When I say work mode, open Notes and Calendar"
struct Teaching: Hashable {
    var phrase: String
    var steps: [Step]
    /// What it will do, to show before it is learned.
    var meaning: String

    static func parse(_ text: String, _ i: Interpreter) -> Teaching? {
        if let g = Interpreter.groups("(?:when(?:ever)?|if|every time) i say (.+)", text) { return cut(g[1], i) }
        if let g = Interpreter.groups("(?:make|create|add|new) (?:me )?(?:a )?(?:new )?command (?:called |named |for )?(.+?) (?:that|which|to) (.+)", text) { return make(g[1], g[2], i) }
        if let g = Interpreter.groups("(?:learn|remember) that (.+?) means (.+)", text) { return make(g[1], g[2], i) }
        return nil
    }

    /// Speech has no comma to go by, so the first place after which the rest is an instruction is where the keyword ends.
    private static func cut(_ t: String, _ i: Interpreter) -> Teaching? {
        for mark in [", then ", ", you should ", ", please ", ", ", ": ", " then ", " you should ", " i want you to ", " do "] {
            if let r = t.range(of: mark, options: .caseInsensitive), let made = make(String(t[..<r.lowerBound]), String(t[r.upperBound...]), i) { return made }
        }
        let words = t.split(separator: " ")
        for n in 1..<max(words.count, 2) where n <= 6 && n < words.count {
            if let made = make(words[..<n].joined(separator: " "), words[n...].joined(separator: " "), i) { return made }
        }
        return nil
    }

    private static func make(_ rawPhrase: String, _ rawWork: String, _ i: Interpreter) -> Teaching? {
        let phrase = rawPhrase.trimmingCharacters(in: CharacterSet(charactersIn: " ,.:\"'\u{201C}\u{201D}\u{2018}\u{2019}")), work = Interpreter.clean(rawWork)
        guard Interpreter.squash(phrase).count >= 2, phrase.count <= 60, !phrase.contains("{"), !phrase.lowercased().contains(" i say "), let actions = i.parse(work), !actions.isEmpty else { return nil }
        for a in actions {
            switch a {
            case .notFound, .tool(.ability(.teach)), .tool(.ability(.thanks)): return nil
            case .runCommand(let c, _): if c.command.phrases.contains(where: { Interpreter.squash($0) == Interpreter.squash(phrase) }) { return nil }
            default: break
            }
        }
        let simple = actions.compactMap(step)
        return Teaching(phrase: phrase, steps: simple.count == actions.count ? simple : [Step(kind: .lily, value: work)], meaning: i.describe(actions).title)
    }

    private static func step(_ a: Action) -> Step? {
        switch a {
        case .openApp(let app): return Step(kind: .openApp, value: app.name)
        case .closeApp(let app): return Step(kind: .closeApp, value: app.name)
        case .openURL(let u): return Step(kind: .openURL, value: u.absoluteString)
        case .openPath(let p): return Step(kind: .openPath, value: p)
        case .showVideos(let q): return Step(kind: .showVideos, value: q)
        default: return nil
        }
    }

    var command: Command { Command(name: phrase.prefix(1).uppercased() + phrase.dropFirst(), phrases: [phrase], steps: steps) }
}

/// "100 dollars in euros"
struct MoneyQuestion: Hashable {
    var amount: Double
    var from: String
    /// Nothing means the money used where this Mac is.
    var to: String?

    static func parse(_ text: String) -> MoneyQuestion? {
        let t = text.replacingOccurrences(of: ",", with: "")
        guard let g = Interpreter.groups("(convert |change |exchange |what(?:'s| is|s) |how much (?:is|are) )?([$\u{20AC}\u{00A3}\u{00A5}\u{20B9}])? ?([0-9]*\\.?[0-9]+|an?|one)? ?((?!in |into |to |as )[a-z ]+?)??(?: (?:in|into|to|as|worth in) ([a-z ]+|[$\u{20AC}\u{00A3}\u{00A5}\u{20B9}]))?(?: worth)?", t) else { return nil }
        let asked = g[1].lowercased(), sign = g[2], number = g[3], from = Currency.code(sign.isEmpty ? g[4] : sign)
        guard let from, sign.isEmpty || g[4].isEmpty || Currency.code(g[4]) != nil, !number.isEmpty || !g[5].isEmpty else { return nil }
        if g[5].isEmpty { return asked.hasPrefix("how much") && !number.isEmpty ? MoneyQuestion(amount: Double(number) ?? 1, from: from, to: nil) : nil }
        guard let to = Currency.code(g[5]), to != from else { return nil }
        return MoneyQuestion(amount: Double(number) ?? 1, from: from, to: to)
    }
}

enum Currency {
    private static let names: [(String, String, [String])] = [
        ("USD", "US dollars", ["$", "dollar", "us dollar", "american dollar", "buck"]), ("EUR", "euros", ["\u{20AC}", "euro"]), ("GBP", "pounds", ["\u{00A3}", "pound", "british pound", "pound sterling", "quid"]),
        ("INR", "rupees", ["\u{20B9}", "rupee", "indian rupee", "rs"]), ("JPY", "yen", ["\u{00A5}", "yen", "japanese yen"]), ("CNY", "yuan", ["yuan", "renminbi", "rmb", "chinese yuan"]), ("CHF", "Swiss francs", ["swiss franc", "franc"]),
        ("CAD", "Canadian dollars", ["canadian dollar"]), ("AUD", "Australian dollars", ["australian dollar", "aussie dollar"]), ("NZD", "New Zealand dollars", ["new zealand dollar", "kiwi dollar"]), ("SGD", "Singapore dollars", ["singapore dollar"]),
        ("HKD", "Hong Kong dollars", ["hong kong dollar"]), ("KRW", "Korean won", ["korean won", "south korean won"]), ("AED", "dirhams", ["dirham", "uae dirham"]), ("SAR", "Saudi riyals", ["riyal", "saudi riyal"]), ("SEK", "Swedish kronor", ["swedish krona", "swedish kronor"]),
        ("NOK", "Norwegian kroner", ["norwegian krone", "norwegian kroner"]), ("DKK", "Danish kroner", ["danish krone", "danish kroner"]), ("PLN", "zloty", ["zloty", "polish zloty"]), ("MXN", "Mexican pesos", ["mexican peso", "peso"]), ("BRL", "Brazilian reais", ["real", "reais", "brazilian real"]),
        ("ZAR", "rand", ["rand", "south african rand"]), ("TRY", "Turkish lira", ["lira", "turkish lira"]), ("THB", "baht", ["baht", "thai baht"]), ("IDR", "Indonesian rupiah", ["rupiah"]), ("MYR", "ringgit", ["ringgit"]), ("PHP", "Philippine pesos", ["philippine peso"]),
        ("ILS", "shekels", ["shekel"]), ("CZK", "Czech koruna", ["czech koruna", "koruna"]), ("HUF", "forints", ["forint"]), ("PKR", "Pakistani rupees", ["pakistani rupee"]), ("BDT", "taka", ["taka"]), ("LKR", "Sri Lankan rupees", ["sri lankan rupee"]), ("NPR", "Nepalese rupees", ["nepalese rupee"]),
        ("VND", "dong", ["dong", "vietnamese dong"]), ("EGP", "Egyptian pounds", ["egyptian pound"]), ("NGN", "naira", ["naira"]), ("KES", "Kenyan shillings", ["kenyan shilling"])]
    static func code(_ raw: String) -> String? {
        let t = raw.lowercased().trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        // "try" and "all" are words before they are money.
        return names.first { c in (t == c.0.lowercased() && t != "try") || c.2.contains(t) || (t.hasSuffix("s") && c.2.contains(String(t.dropLast()))) }?.0
    }
    static func name(_ code: String) -> String { names.first { $0.0 == code }?.1 ?? code }
    static func show(_ n: Double, _ code: String) -> String {
        let places = n == n.rounded() && n < 1e12 ? 0 : abs(n) < 0.1 ? 4 : 2
        return n.formatted(.number.precision(.fractionLength(places)).locale(Locale(identifier: "en_US"))) + " " + name(code)
    }
}

/// "weather in Paris tomorrow", "will it rain", "how cold is it"
struct WeatherQuestion: Hashable {
    enum Kind: Hashable { case general, rain }
    var kind = Kind.general
    var city: String?
    /// 0 is today.
    var day = 0

    static func parse(_ text: String) -> WeatherQuestion? {
        var t = text, q = WeatherQuestion()
        for (word, day) in [(" the day after tomorrow", 2), (" tomorrow", 1), (" today", 0), (" right now", 0), (" now", 0), (" tonight", 0), (" this week", 0), (" outside", 0)] {
            if let r = t.range(of: word, options: .caseInsensitive), r.upperBound == t.endIndex || t[r.upperBound] == " " { t.removeSubrange(r); q.day = max(q.day, day) }
        }
        if t.lowercased().hasPrefix("tomorrow's ") { t = String(t.dropFirst(11)); q.day = 1 } else if t.lowercased().hasPrefix("today's ") { t = String(t.dropFirst(8)) }
        let place = "(?: (?:in|for|at) (.+))?"
        if let g = Interpreter.groups("(?:is it going to rain|is it raining|will it rain|will there be rain|do i need (?:an umbrella|a raincoat|a jacket)|should i (?:take|bring) an umbrella|(?:what(?:'s| is) the )?chance of rain)" + place, t) {
            q.kind = .rain; q.city = g[1].isEmpty ? nil : g[1]; return q
        }
        if let g = Interpreter.groups("(?:show (?:me )?|check |tell me |get )?(?:the |my )?(?:(?:what(?:'s| is|s|ll| will) )?(?:the )?(?:weather|forecast|temperature)(?: forecast| report)?(?: (?:be )?like| be| going to be)?|how(?:'s| is) the weather|how (?:hot|cold|warm) (?:is it|will it be)|is it (?:hot|cold|warm|sunny))" + place, t) {
            q.city = g[1].isEmpty ? nil : g[1]; return q
        }
        return nil
    }
}

/// "an hour and 20 minutes", in seconds.
enum Span {
    static let one = "(?:[0-9]+(?:\\.[0-9]+)?|half an?|an?|[a-z]+(?:[ -][a-z]+)?)[ -]?(?:hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)(?: and a half)?"
    /// For use inside other patterns.
    static let pattern = "\(one)(?:(?:,? and |, | )\(one))*"

    static func parse(_ raw: String) -> Double? {
        guard let re = try? NSRegularExpression(pattern: "([0-9]+(?:\\.[0-9]+)?|half an?|[a-z]+(?:[ -][a-z]+)??)[ -]?(hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)( and a half)?(?![a-z])", options: .caseInsensitive) else { return nil }
        let text = raw.replacingOccurrences(of: ", and ", with: ", ")
        var total = 0.0, rest = text
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let g = (0...3).map { n in Range(m.range(at: n), in: text).map { String(text[$0]).lowercased() } ?? "" }
            var word = g[1]
            if word.hasPrefix("and ") { word = String(word.dropFirst(4)) }
            guard let n = Double(word) ?? (word.hasPrefix("half a") ? 0.5 : word == "a" || word == "an" ? 1 : SpokenNumber.parse(word).map(Double.init)) else { return nil }
            total += (n + (g[3].isEmpty ? 0 : 0.5)) * (g[2].hasPrefix("h") ? 3600 : g[2].hasPrefix("m") ? 60 : 1)
            rest = rest.replacingOccurrences(of: g[0], with: "", options: .caseInsensitive)
        }
        let left = rest.lowercased().replacingOccurrences(of: "and", with: "").filter(\.isLetter)
        return left.isEmpty && total >= 1 && total <= 86400 ? total : nil
    }

    static func words(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.up)), parts = [(s / 3600, "hour"), (s / 60 % 60, "minute"), (s % 60, "second")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return parts.isEmpty ? "0 seconds" : parts.count < 2 ? parts[0] : parts.dropLast().joined(separator: ", ") + " and " + parts.last!
    }
}

/// Timers, alarms and the stopwatch.
enum TimerRequest: Hashable {
    case start(Double, name: String)
    case alarm(Int, Int, name: String)
    /// An empty name means whichever is running.
    case left(String), add(Double, name: String), pause(String), resume(String), stop(String), stopAll
    case watch(Watch)
    enum Watch: Hashable { case start, stop, read }

    static func parse(_ text: String) -> TimerRequest? {
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        func name(_ s: String) -> String {
            var n = s.trimmingCharacters(in: CharacterSet(charactersIn: " ,.\"'\u{201C}\u{201D}")).lowercased()
            for w in ["the ", "my ", "a ", "an ", "new "] where n.hasPrefix(w) { n = String(n.dropFirst(w.count)) }
            return ["the", "my", "a", "an", "new", "another"].contains(n) ? "" : n
        }
        let span = "(\(Span.pattern))"
        // "10 minute pasta timer", "pasta timer for 10 minutes", "timer for 10 minutes for the pasta"
        if let g = groups("(?:(?:please )?(?:set|start|create|make|give me|begin|run) )?(?:up )?(?:a |an |the |another )?(?:new )?\(span) (?:(.+?) )?timer"), let s = Span.parse(g[1]) { return .start(s, name: name(g[2])) }
        if let g = groups("(?:(?:set|start|create|make|give me|begin|run) )?(?:up )?(?:(.+?) )??timer (?:for |of |to )?\(span)(?:,? (?:for|called|named|to) (.+))?"), let s = Span.parse(g[2]) { return .start(s, name: name(g[3].isEmpty ? g[1] : g[3])) }
        if let g = groups("(?:set |start )?(?:a |the )?timer (?:called|named|for) (.+?) (?:for|of) \(span)"), let s = Span.parse(g[2]) { return .start(s, name: name(g[1])) }
        if let g = groups("(?:count down|countdown)(?: from| for)? \(span)"), let s = Span.parse(g[1]) { return .start(s, name: "") }

        if let g = groups("(?:set|create|make|add)(?: up)? (?:an? |the |my )?(?:(.+?) )??alarm (?:for|at|to) (.+?)(?: (?:called|named|to) (.+))?"), let (h, m) = time(g[2], morning: false) { return .alarm(h, m, name: name(g[3].isEmpty ? g[1] : g[3])) }
        if let g = groups("(wake me(?: up)?|alarm) (?:at |for )?(.+)"), let (h, m) = time(g[2], morning: g[1].lowercased() != "alarm") { return .alarm(h, m, name: g[1].lowercased() == "alarm" ? "" : "wake up") }

        if groups("(?:cancel|stop|clear|delete|end|turn off|remove) (?:all|every)(?: (?:of )?(?:the|my))? (?:timers?|alarms?)(?: and (?:timers?|alarms?))?|(?:cancel|stop|clear) (?:the |my )?(?:timers|alarms)") != nil { return .stopAll }
        if let g = groups("(?:how much (?:time|longer)|how long|what(?:'s| is))(?: is)? (?:left|remaining|to go)(?: (?:on|for|in|of) (?:the |my )?(?:(.+?) )??(?:timers?|alarms?))?") { return .left(name(g[1])) }
        if let g = groups("(?:check|show(?: me)?|list|what are|how(?:'s| is| are)) (?:the |my )?(?:(.+?) )??(?:timers?|alarms?)(?: doing)?|(?:my |the )?timers") { return .left(name(g[1])) }
        if let g = groups("(?:add|give me|put) (?:another )?\(span)(?: more)?(?: (?:to|on) (?:the |my )?(?:(.+?) )??timer)?"), let s = Span.parse(g[1]), text.lowercased().contains("timer") || text.lowercased().contains("more") || text.lowercased().contains("another") { return .add(s, name: name(g[2])) }
        if let g = groups("(?:give me |add )?(.+?) (?:more|extra) (minutes?|mins?|seconds?|secs?|hours?)(?: please)?"), let s = Span.parse(g[1] + " " + g[2]) { return .add(s, name: "") }
        if let g = groups("(\(Span.pattern)) (?:more|longer)"), let s = Span.parse(g[1]) { return .add(s, name: "") }
        if let g = groups("pause (?:the |my )?(?:(.+?) )??timer") { return .pause(name(g[1])) }
        if let g = groups("(?:resume|continue|unpause|restart) (?:the |my )?(?:(.+?) )??timer") { return .resume(name(g[1])) }
        if let g = groups("(?:start|begin|run|reset|restart)(?: (?:the|a|my))? stop ?watch|(stop|end|pause)(?: the| my)? stop ?watch|(stop ?watch|(?:check|read|show(?: me)?|what does)(?: the| my)? stop ?watch(?: say)?|how long has it been)") {
            return .watch(!g[1].isEmpty ? .stop : !g[2].isEmpty ? .read : .start)
        }
        if let g = groups("(?:cancel|stop|clear|delete|end|turn off|remove) (?:the |my )?(?:(.+?) )??(?:timer|alarm)") { return .stop(name(g[1])) }
        return nil
    }

    private static func time(_ t: String, morning: Bool) -> (Int, Int)? {
        let day = "(?: (?:in the )?(morning|afternoon|evening)| (?:tonight|tomorrow|today)| tomorrow morning)?"
        if Interpreter.groups("(?:noon|midday)", t) != nil { return (12, 0) }
        if Interpreter.groups("midnight", t) != nil { return (0, 0) }
        guard let g = Interpreter.groups("([0-9]{1,2}|[a-z]+)(?:[:. ]([0-9]{2}))?(?: o'?clock)? ?(?:([ap])\\.?m\\.?)?" + day, t), let h = Int(g[1]) ?? SpokenNumber.parse(g[1]), h < 24, let m = g[2].isEmpty ? 0 : Int(g[2]), m < 60 else { return nil }
        let half = !g[3].isEmpty ? g[3].lowercased() : g[4].isEmpty ? (t.lowercased().contains("morning") ? "a" : t.lowercased().contains("tonight") ? "p" : morning ? "a" : "") : g[4].lowercased() == "morning" ? "a" : "p"
        if h > 12 || h == 0 { return (h, m) }
        // 24 and more means the half of the day wasn't said.
        return half.isEmpty ? (h % 12 + 24, m) : (h % 12 + (half == "p" ? 12 : 0), m)
    }

    /// The next time a clock shows this. An hour from 24 on fits either half of the day.
    static func next(_ hour: Int, _ minute: Int, after now: Date, calendar: Calendar = .current) -> Date? {
        (hour >= 24 ? [hour - 24, hour - 12] : [hour]).compactMap { calendar.nextDate(after: now, matching: DateComponents(hour: $0, minute: minute, second: 0), matchingPolicy: .nextTime) }.min()
    }

    var title: String {
        func the(_ n: String, _ kind: String = "timer") -> String { n.isEmpty ? "the \(kind)" : "the \(n) \(kind)" }
        switch self {
        case .start(let s, let n): return "Start a \(n.isEmpty ? "" : n + " ")timer for \(Span.words(s))"
        case .alarm(let h, let m, _):
            let t = TimerRequest.next(h, m, after: Date()).map { Reminder(title: "", date: $0).when() } ?? ""
            return "Set an alarm for \(t.prefix(1).lowercased() + t.dropFirst())"
        case .left(let n): return n.isEmpty ? "Show the time left" : "Show the time left on \(the(n))"
        case .add(let s, let n): return "Add \(Span.words(s)) to \(the(n))"
        case .pause(let n): return "Pause \(the(n))"
        case .resume(let n): return "Continue \(the(n))"
        case .stop(let n): return "Stop \(the(n))"
        case .stopAll: return "Stop all timers and alarms"
        case .watch(.start): return "Start the stopwatch"
        case .watch(.stop): return "Stop the stopwatch"
        case .watch(.read): return "Check the stopwatch"
        }
    }
    var symbol: String {
        switch self {
        case .alarm: return "alarm.fill"
        case .watch: return "stopwatch.fill"
        default: return "timer"
        }
    }
}

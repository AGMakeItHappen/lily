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
        }
    }

    var detail: String {
        switch self {
        case .showNumbers, .showGrid: return "Then say or type a number"
        case .followUp: return "The next command needs no name"
        case .small, .thanks: return "Lily"
        case .press(let k, _, let name): return name.isEmpty ? "In the app in front" : k.label
        case .type, .scratch: return "In the app in front"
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
        }
    }

    /// Whether it may only run by itself when "Let it run scripts and clicks without me" is on.
    var isPowerful: Bool {
        switch self { case .type, .press, .scratch, .dictate: return true; default: return false }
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

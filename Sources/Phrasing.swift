import Foundation

/// People say one thing in many ways. When a sentence means nothing as it is, these turn it into the plainest way to say it.
/// Only words around the request and well-known synonyms are changed, never names or what to search for.
enum Phrasing {
    /// Other ways to say it, the closest first.
    static func others(_ text: String) -> [String] {
        var out: [String] = []
        func add(_ t: String) { if !t.isEmpty, t != text, !out.contains(t) { out.append(t) } }
        let bare = strip(text)
        add(bare)
        add(plain(bare) ?? "")
        let counted = digits(bare)
        add(counted)
        add(plain(counted) ?? "")
        return out
    }

    private static let leads = ["please", "kindly", "ok", "okay", "alright", "all right", "so", "um", "uh", "now", "then", "and", "just", "quickly", "go ahead and", "try to", "let's", "lets", "let us", "help me", "help me to",
        "can you", "could you", "would you", "will you", "can we", "could we", "can i", "could i", "may i", "would you mind", "do you mind", "do me a favor and", "do me a favour and", "be a dear and", "i want you to", "i need you to", "i'd like you to", "i would like you to",
        "i want to", "i wanna", "i need to", "i'd like to", "i would like to", "i'd love to", "i'm going to", "i want", "i need", "i'd like", "you can", "you should", "is it possible to", "it's time to", "time to", "how about", "how about you", "why don't you", "mind"]
    private static let trails = ["please", "for me", "for us", "now", "right now", "right away", "immediately", "thanks", "thank you", "if you can", "if you could", "if possible", "real quick", "really quick", "quickly", "again please", "would you", "will you", "can you", "could you", "a bit", "a little", "a little bit", "slightly", "a tad", "then", "already", "ok", "okay", "on my mac", "on my computer", "on this mac"]

    static func strip(_ raw: String) -> String {
        var t = raw, changed = true
        while changed {
            changed = false
            t = t.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?"))
            let low = t.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            guard low.count == t.count else { return t }
            if let l = leads.filter({ low.hasPrefix($0 + " ") || low.hasPrefix($0 + ", ") }).max(by: { $0.count < $1.count }) { t = String(t.dropFirst(l.count)); changed = true; continue }
            if let l = trails.filter({ low.hasSuffix(" " + $0) }).max(by: { $0.count < $1.count }) { t = String(t.dropLast(l.count)); changed = true }
        }
        return t
    }

    /// The first pattern that fits the whole sentence wins. $1 and $2 are what stood in the brackets.
    private static let rules: [(String, String)] = {
        let the = "(?:the |my |this |that )?", sound = "(?:volume|sound|audio|music|it)", more = "(?: up| down)?"
        return [
            // Sound
            ("(?:turn|crank|pump|bring|put) \(the)\(sound) up|(?:turn|crank|pump) up \(the)\(sound)|(?:make|have) \(the)\(sound) (?:louder|higher)|(?:increase|raise|boost) \(the)(?:volume|sound|audio)|(?:i can't|i can not|can't) hear (?:it|that|this|anything|you)|(?:it's|that's|this is|it is) too quiet|speak up", "volume up"),
            ("(?:turn|bring|put) \(the)\(sound) down|(?:turn|bring) down \(the)\(sound)|(?:make|have) \(the)\(sound) (?:quieter|softer|lower)|(?:decrease|lower|reduce) \(the)(?:volume|sound|audio)|(?:it's|that's|this is|it is) too loud|softer", "volume down"),
            ("(?:turn|crank|bring) \(the)(?:volume|sound) (up|down) by ([0-9]+)(?: ?%| percent)?|turn (up|down) \(the)(?:volume|sound) by ([0-9]+)(?: ?%| percent)?", "volume $1$3 $2$4"),
            ("(?:increase|raise|boost) \(the)(?:volume|sound) by ([0-9]+)(?: ?%| percent)?", "volume up $1"),
            ("(?:decrease|lower|reduce) \(the)(?:volume|sound) by ([0-9]+)(?: ?%| percent)?", "volume down $1"),
            ("(?:set|turn|put|bring|raise|lower|increase|decrease|change)?(?: up| down)? ?\(the)(?:volume|sound)\(more) (?:to|at) ([0-9]+)(?: ?%| percent)?", "volume $1"),
            ("(?:set |turn |put )?\(the)(?:volume|sound)\(more)(?: to| at)? (?:the )?(?:max|maximum|full|all the way up|highest)|(?:full|max|maximum) volume", "volume 100"),
            ("(?:set |turn |put )?\(the)(?:volume|sound)\(more)(?: to| at)? (?:half|the middle)|half volume", "volume 50"),
            ("(?:set |turn |put )?\(the)(?:volume|sound)\(more)(?: to| at)? (?:min|minimum|the lowest)", "volume 5"),
            ("turn \(the)(?:sound|volume|audio) off|turn off \(the)(?:sound|volume|audio)|(?:make it |be )?(?:silent|quiet)|silence(?: \(the)(?:mac|computer|sound))?|shush|no sound", "mute"),
            ("turn \(the)(?:sound|volume|audio) (?:back )?on|turn on \(the)(?:sound|volume|audio)|sound on", "unmute"),
            ("(?:set |turn |put )?\(the)(?:screen )?brightness(?: up| down)?(?: to| at)? (?:the )?(?:max|maximum|full|all the way up|highest|100(?: ?%| percent)?)|(?:full|max|maximum) brightness|(?:make )?\(the)screen as bright as possible", "brightness up 16 times"),
            ("(?:set |turn |put )?\(the)(?:screen )?brightness(?: up| down)?(?: to| at)? (?:the )?(?:min|minimum|lowest|all the way down)|(?:lowest|minimum) brightness", "brightness down 14 times"),
            ("(?:turn off|silence|mute|stop|pause|hide|no)(?: all)?(?: \(the))? ?notifications|notifications off", "turn on do not disturb"),
            // Files
            ("(?:find|look for|search for|locate|show me) (?:a |the |my )?(?:files?|documents?|folders?) (?:called|named) (.+)|(?:where(?:'s| is)|where did i (?:put|save)) (?:the |my )(?:files?|documents?) (?:called |named )?(.+)|(?:where(?:'s| is)|where did i (?:put|save)) (?:the |my )(.+?) (?:files?|documents?|folder)", "find $1$2$3"),
            // Chance
            ("(?:give me |pick |choose |say )?(?:a |any )?random number", "pick a number between 1 and 100"),
            ("(?:roll|throw) (two|2|three|3|four|4|five|5|six|6) (?:dice|dices|die)", "roll a die $1 times"),
            // Playing
            ("(?:play|go to|skip to|put on) the next (?:song|track|video|one)|(?:skip|change) (?:this|the|that) (?:song|track|one|video)|i don't like this(?: song)?|next one", "next song"),
            ("(?:play|go to|go back to) the (?:previous|last) (?:song|track|one)|go back (?:a|one) (?:song|track)|last song", "previous song"),
            ("(?:start|resume|continue|unpause|keep) (?:playing|the music|the song|the video|music)|(?:pause|stop|halt) (?:playing|this|that|it|the playback)", "play pause"),
            // Screen
            ("(?:make|turn) \(the)(?:screen|display) (?:up|brighter)|(?:increase|raise|turn up) \(the)(?:screen )?brightness|it's too dark|(?:the screen is|it is) too dark", "brightness up"),
            ("(?:make|turn) \(the)(?:screen|display) (?:down|darker|dimmer)|(?:decrease|lower|reduce|turn down) \(the)(?:screen )?brightness|(?:it's|the screen is|it is) too bright", "brightness down"),
            ("(?:capture|grab|screenshot|snap) (?:the |my |this )?(?:screen|display)|(?:take|grab|get) a (?:picture|photo|capture) of (?:the |my )?screen", "screenshot"),
            ("(?:clear|get out of) (?:the |my )?(?:way|screen)|minimi[sz]e (?:everything|all(?: windows)?)|show (?:me )?(?:the |my )?desktop", "show desktop"),
            // Windows
            ("(?:put|snap|send|push|move) (?:this|it|the window|this window)(?: over)? (?:to|on|onto) (?:the )?(left|right)(?: side| half)?", "$1 half"),
            ("(?:make|get) (?:this|it|the window|this window) (?:as big as possible|fill the screen|full size)|fill the screen", "maximize"),
            ("(?:make|get) (?:this|it) (bigger|larger|smaller)", "make the window $1"), ("(?:grow|enlarge) (?:the |this )?window", "make the window larger"), ("shrink (?:the |this )?window", "make the window smaller"),
            ("scroll (up|down) (?:some )?(?:more|further)|(?:go|move|page) (up|down)", "scroll $1$2"),
            // This Mac
            ("(?:turn|switch) (?:on|off) (?:the |my )?bluetooth|(?:the |my )?bluetooth (?:on|off)", "bluetooth settings"),
            ("(?:turn|switch) (?:on|off) (?:the |my )?(?:do not disturb|dnd|focus mode)|do not disturb(?: on| off)?", "focus settings"),
            // Asking
            ("(?:tell me|do you know|give me|show me) (?:what )?(?:the )?time(?: is it| it is)?|what time do we have", "what time is it"),
            ("(?:tell me|do you know) (?:what )?(?:the )?(?:date|day)(?: is it| it is)?", "what's the date"),
            ("(?:what's|what is|do i have anything) (?:on )?(?:my )?(?:schedule|calendar|agenda)(?: today| for today| like)?|what do i have (?:on )?today|(?:what's|what is) happening today|do i have any (?:meetings|events)(?: today)?", "events"),
            ("(?:show|find|get|give)(?: me)? (?:some )?(?:pictures|photos|images|pics) of (.+)|what does an? (.+) look like", "images of $1$2"),
            ("(?:open|show)(?: me)? \(the)(downloads?|desktop|documents|pictures|movies)(?: folder)?", "open $1"),
            // Apps
            ("(?:kill|shut down|shut|end|terminate|get rid of|stop|turn off|exit out of|get out of|close out|close down|leave|be done with|i'm done with|i am done with) (?:the |my )?(.+)|(?:close|quit|exit) (?:the )?(.+?) (?:app|application|program)|(?:shut|close) (.+) (?:down|up)", "close $1$2$3"),
            ("(?:opening|launching|starting) (.+)", "open $1"), ("(?:closing|quitting|exiting|killing) (.+)", "close $1"), ("(?:playing|hearing|to hear|hear) (.+)", "play $1"), ("searching (?:for )?(.+)", "search $1"), ("typing (.+)", "type $1"),
            ("(?:look for|find me|look into|find out about|find information (?:on|about)|show me information about|get information (?:on|about)|browse for|look on the web for) (.+)", "search $1"),
            ("(?:set|give me|put) (?:a |an )?reminder (.+)|don't let me forget (.+)", "remind me $1$2"),
            ("(?:what(?:'s| is) )?(?:the )?square root of ([0-9.]+)", "$1^0.5"), ("(?:what(?:'s| is) )?([0-9.]+) squared", "$1^2"), ("(?:what(?:'s| is) )?([0-9.]+) cubed", "$1^3"), ("(?:what(?:'s| is) )?([0-9.]+) to the power of ([0-9.]+)", "$1^$2"),
            ("how many ([a-z]+) (?:are |is |are there |is there )?in (?:a|an|one) (.+)", "1 $2 to $1"), ("how many ([a-z]+) (?:are |is |are there |is there )?in ([0-9.]+ .+)", "$2 to $1"),
            ("(?:show|give|tell|read)(?: me)? (?:my |the )?(?:upcoming )?(?:events|agenda|meetings|calendar|appointments)|what are my (?:events|meetings|appointments)", "events"), ("(?:start|resume) listening(?: again)?|listen again", "mic on"), ("what year is it|what month is it|what week is it", "what's the date"), ("(?:show|open|look in|see)(?: me)? (?:the |my )?(?:trash|bin)", "open trash"),
            ("(?:buy|shop for|order) (?:some |a |an |the )?(.+)", "search amazon for $1"), ("(?:what(?:'s| is) )?(?:on )?(?:my |the )?clipboard|what did i copy", "clipboard"),
            ("(?:what(?:'s| is) )?(?:a |another )?(?:synonym|another word|meaning|definition) (?:for|of) (.+)", "define $1"), ("(?:how do (?:you|i) |how to )?say (.+) in ([a-z]+)", "translate $1 to $2"),
            ("(?:read|show|tell|give|open)(?: me)? (?:the |some |today's )?(?:news|headlines)|(?:what(?:'s| is) )?(?:in )?(?:the |today's )?(?:news|headlines)(?: today)?", "open news.google.com"),
            ("(?:take a )?selfie|take (?:a )?(?:photo|picture)(?: of me| with (?:the |my )?(?:camera|webcam))?|(?:open|start|turn on) (?:the |my )?(?:camera|webcam)", "open Photo Booth"), ("(?:record|start recording)(?: (?:my |the )?screen)?|screen recording|take a screenshot of (?:this |a |the )?(?:window|selection|area|part)", "screenshot"),
            ("([0-9.]+) (?:percent|per cent) of ([0-9.]+)|what(?:'s| is) ([0-9.]+) (?:percent|per cent) of ([0-9.]+)", "$1$3% of $2$4"),
            ("(?:what(?:'s| is) )?(?:a |the )?([0-9.]+) ?(?:%|percent|per cent) (?:tip )(?:on|for|of) [$\u{20AC}\u{A3}]?([0-9.]+)(?: ?(?:dollars|euros|pounds|bucks))?|(?:what(?:'s| is) )?(?:a |the )?tip (?:on|for) [$\u{20AC}\u{A3}]?([0-9.]+)(?: ?(?:dollars|euros|pounds|bucks))? at ([0-9.]+) ?(?:%|percent|per cent)", "$1$4% of $2$3"), ("(?:what(?:'s| is) )?(?:a |the )?tip of ([0-9.]+) ?(?:%|percent) (?:on|for) [$\u{20AC}\u{A3}]?([0-9.]+)(?: ?(?:dollars|euros|pounds|bucks))?", "$1% of $2"),
            ("(?:split|divide) [$\u{20AC}\u{A3}]?([0-9.]+)(?: ?(?:dollars|euros|pounds|bucks))? (?:between|among|by|into|with) ([0-9]+)(?: (?:people|of us|friends|ways))?|split [$\u{20AC}\u{A3}]?([0-9.]+) ([0-9]+) ways", "$1$3 / $2$4"),
            ("(?:remember|don't forget|do not forget) to (.+)", "remind me to $1"), ("what(?:'s| is) (?:my|the) (.+) list", "what's on my $1 list"),
            ("(.+) again", "$1"),
            ("(?:put|move|send|throw) \(the)(?:window|app)? ?(?:on|to|onto) (?:the |my )?(?:other|second|next|external) (?:screen|display|monitor)", "next display"),
            ("make \(the)(?:window |app )?full ?screen|go full ?screen", "full screen"), ("(?:clear|clean up|tidy) \(the)(?:desktop|screen)|minimi[sz]e (?:everything|all)(?: windows)?", "show desktop"),
            ("(?:turn|bring|put) \(the)\(sound) all the way down", "volume 0"), ("(?:turn|bring|put|crank) \(the)\(sound) all the way up", "volume 100"),
            ("(?:turn|switch) (?:the |my )?(wi-?fi|bluetooth) back (on|off)|(?:turn|switch) back (on|off) (?:the |my )?(wi-?fi|bluetooth)", "$1$4 $2$3"),
            ("(?:(?:which|what) (?:windows|apps) (?:are|do i have) open|how many (?:windows|apps) (?:are|do i have) open)(?: right now)?", "windows"), ("(?:switch|go) to (?:the|my) other window", "next window"),
            ("(?:turn|switch) (?:on|off) (?:the )?night ?shift|night ?shift(?: on| off)?|(?:make )?(?:the )?(?:screen|colors|colours) (?:warmer|cooler)|warmer (?:colors|colours)", "display settings"),
            ("(?:turn|switch) (?:on|off) (?:voice ?over|zoom|gr[ae]y ?scale|reduce motion|high contrast|sticky keys|live captions)|(?:increase|reduce) (?:contrast|motion|transparency)|invert (?:the )?colou?rs|make (?:the |my )?(?:pointer|cursor|mouse) (?:bigger|larger|smaller)", "accessibility settings"),
            ("(?:my |the |this )(?:mac|macbook|computer|laptop) (?:is|feels|seems)(?: being| running)? (?:so |really |very |too |a bit )?(?:slow|sluggish|laggy)(?: today| again| now)?", "why is my mac slow"),
            ("(?:change|set|pick|choose) (?:the |my )?(?:wallpaper|desktop (?:picture|background)|background)", "wallpaper settings"), ("lock (?:it|up)", "lock my mac"), ("how do (?:you|i) pronounce (.+)|pronounce (.+)", "say $1$2"),
            ("show me how to (.+)", "search youtube for how to $1"), ("(?:do i have|have i got|are there|is there) (?:any |some )?(?:new |unread )?(?:e-?mails?|mail)", "open mail"), ("reopen (.+)", "open $1"),
            ("make (?:it|this)(?: window)? half (?:of )?the screen", "left half"),
            ("(mute|unmute|pin|unpin|duplicate) (?:this |the )?tab", "menu $1 tab"), ("close (?:all )?(?:the |my )?other tabs", "menu close other tabs"), ("(?:show|open|see) (?:me )?(?:my |the )?bookmarks", "menu show bookmarks"),
            ("move (?:this|the) tab (?:to|into) (?:a |its own )?(?:new )?window", "menu move tab to new window"), ("(?:how much (?:is|are|does|do)|compare (?:the )?prices? (?:of|for)) (.+?)(?: cost)?", "search google for $1 price"),
            ("(?:how long does it take to (?:drive|get)|how far is it|how's the traffic|how is the traffic|traffic) to (.+)", "directions to $1"),
            ("(?:start )?(?:a |my )?pomodoro(?: timer| session)?|(?:let me |i (?:want|need) to )(?:focus|concentrate)", "focus"), ("(?:take|start) (?:a |my )?(?:short |quick )?break|break time", "set a 5 minute break timer"), ("(?:take|start) a (.+?) break", "set a $1 break timer"),
            ("where did i (?:save|store|download) (?:my |the |that |a )?(.+?)(?: files?| documents?)?", "find file $1"),
            ("skip (two|three|four|five|[2-9]) (?:songs|tracks)", "next song $1 times"), ("(?:just )?(?:a )?(?:little|bit|tad|touch) (?:bit )?louder", "volume up"), ("(?:just )?(?:a )?(?:little|bit|tad|touch) (?:bit )?quieter", "volume down"), ("(?:much|way|a lot) louder", "volume up 3 times"), ("(?:much|way|a lot) quieter", "volume down 3 times"),
            ("(?:go to |jump to |scroll to )?(?:the )?(?:very )?end of the (?:document|file|text|list)", "go to the bottom"), ("(?:go to |jump to |scroll to )?(?:the )?(?:very )?(?:start|beginning) of the (?:document|file|text|list)", "go to the top"),
            ("(?:open |show )?launch ?pad", "open Apps"),
            ("((?:capital|population|president|prime minister|king|queen|currency|flag|area|height|size|birthday|founder|owner|author|inventor) of .+)", "search for $1"), ("(?:hide|close) yourself", "go away"), ("speak (?:a (?:bit|little) )?(?:louder|up)", "volume up"),
            ("(?:don't|do not) disturb me(?: .+)?", "focus settings"), ("time me|time this", "start the stopwatch"), ("wake me(?: up)? in (.+)", "timer $1"),
            ("what (?:do|should) (?:i|we) (?:need to |have to )?(?:buy|get)(?: (?:at|from) the (?:shop|store|supermarket))?", "what's on my shopping list"),
            ("(?:what(?:'s| is) )?(?:the )?weather (?:like )?(?:this |on the |at the )?weekend|will it be nice this weekend", "weather on Saturday"),
            ("(?:is|are) (?:my |the |this )?(?:mac|macbook|laptop|computer|battery) (?:charging|charged|plugged in)|is (?:my |the )?battery full", "battery"),
            ("(?:where(?:'s| is| are) )?(?:the |a )?(?:nearest|closest) (.+)|(?:where(?:'s| is| are) )?(?:the |any |some |good )?(.+) (?:near|close to|around) (?:me|here)|(?:.+ )?(.+) nearby", "search google maps for $1$2$3 near me"),
            ("(?:book|find|look for) (?:a |some |me a )?(flights?|hotels?|train|tickets?)(?: (.+))?", "search $1 $2"),
            ("(?:read|say) (?:the |my )?(?:screen|page)(?: to me| out loud| aloud)?", "read this page"), ("(?:start |begin )?(?:a )?new paragraph", "press return twice"),
            ("synonyms? (?:for|of) (.+)", "define $1"), ("make it brighter|brighter", "brightness up"), ("make it (?:darker|dimmer)|dimmer", "brightness down"),
            ("(?:open |make |create |start )?(?:a )?(?:new |blank )(?:document|file)", "new window"),
            // The widest one, so it has to stay last.
            ("(?:fire|boot|load|start|bring|pull|pop) up (?:the |my )?(.+)|(?:bring|take|get) me (?:to )?(?:the |my )?(.+)|(?:jump|head|change|move) (?:over )?to (?:the |my )?(.+)|(?:use|see|check|view) (?:the |my )?(.+)|(?:open|launch|start) (?:the )?(.+?) (?:app|application|program|website|site)|show(?: me)? (?:the |my )?(.+)", "open $1$2$3$4$5$6"),
        ]
    }()

    static func plain(_ text: String) -> String? {
        let t = text.replacingOccurrences(of: "\u{2019}", with: "'")
        for (pattern, to) in rules {
            guard let g = Interpreter.groups(pattern, t) else { continue }
            var out = to
            for n in stride(from: 6, through: 1, by: -1) { out = out.replacingOccurrences(of: "$\(n)", with: n < g.count ? g[n] : "") }
            return out
        }
        return nil
    }

    /// "fifty percent" becomes "50 percent".
    static func digits(_ text: String) -> String {
        let words = text.split(separator: " ").map(String.init)
        var out: [String] = [], at = 0
        while at < words.count {
            var took = 0
            for n in stride(from: min(4, words.count - at), through: 1, by: -1) {
                let w = words[at..<(at + n)].map { $0.lowercased() }
                if w[0].first?.isLetter == true, !["a", "an", "and", "to", "for", "for"].contains(w[0]), let v = SpokenNumber.parse(w.joined(separator: " ")) { out.append(String(v)); took = n; break }
            }
            if took == 0 { out.append(words[at]); took = 1 }
            at += took
        }
        return out.joined(separator: " ")
    }
}

extension Action {
    /// Whether doing it several times in a row makes sense.
    var repeats: Bool {
        switch self {
        case .system: return true
        case .tool(.ability(.press)), .tool(.ability(.speak)), .tool(.ability(.edit)), .tool(.chance), .tool(.spotifyApp): return true
        default: return false
        }
    }
}

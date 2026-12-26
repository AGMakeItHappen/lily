import Foundation

/// "Tell me when the battery is at 80%", "tell me when my download is finished".
enum WatchJob: Hashable {
    /// Percent, and whether it is on the way up. Nothing means it depends on where the battery is now.
    case battery(Int, rising: Bool?), download, stop, list

    static func parse(_ text: String) -> WatchJob? {
        let tell = "(?:tell|warn|alert|notify|let|remind)(?: me)?(?: know)? (?:when|if|once|as soon as|before)", battery = "(?:the |my )?(?:battery|mac|macbook|laptop|charge)"
        if Interpreter.groups("\(tell) \(battery) (?:is|gets|has|reaches)?(?: completely| fully)? ?(?:full|charged|done charging|finished charging|at (?:100|full))(?: ?%| percent)?", text) != nil { return .battery(100, rising: true) }
        if Interpreter.groups("\(tell) \(battery) (?:is |gets |is getting |runs |is running )(?:low|empty|nearly empty|almost empty|out)", text) != nil { return .battery(20, rising: false) }
        if let g = Interpreter.groups("\(tell) \(battery) (?:is |gets |has |goes |drops |falls |reaches |hits )*(at|to|under|below|above|over|down to|up to|less than|more than)? ?([a-z0-9 -]+?)(?: ?%| percent)?", text), let n = SpokenNumber.parse(g[2]), (1...100).contains(n) {
            let low = text.lowercased(), w = g[1].lowercased()
            return .battery(n, rising: ["under", "below", "down to", "less than"].contains(w) || low.contains("drops") || low.contains("falls") ? false : ["above", "over", "up to", "more than"].contains(w) ? true : nil)
        }
        if Interpreter.groups("\(tell) (?:the |my |this |all )?(?:downloads?|file)(?: (?:is|are|has|have))?(?: been)? ?(?:finished|done|complete|completed|ready|downloaded|finishes|completes)(?: downloading)?", text) != nil { return .download }
        if Interpreter.groups("(?:stop|cancel|forget) (?:watching|telling me|warning me|the (?:battery|download) (?:warning|alert))(?: .+)?", text) != nil { return .stop }
        if Interpreter.groups("what are you (?:watching|waiting for|looking out for)", text) != nil { return .list }
        return nil
    }

    var title: String {
        switch self {
        case .battery(let n, let r): return n == 100 ? "Tell you when the battery is full" : "Tell you when the battery is \(r == nil ? "at" : r! ? "above" : "below") \(n)%"
        case .download: return "Tell you when the download is finished"
        case .stop: return "Stop watching"
        case .list: return "Show what I'm watching"
        }
    }

    /// A battery stops charging at 99 now and then, and some Macs stop at 80 by themselves.
    static func reached(_ goal: Int, rising: Bool, now: Int) -> Bool { rising ? now >= min(goal, 99) : now <= goal }

    /// What browsers call a file while it is still coming in.
    static func unfinished(_ names: [String]) -> Set<String> { Set(names.filter { n in ["crdownload", "download", "part", "partial", "opdownload"].contains((n as NSString).pathExtension.lowercased()) }) }
}

/// Emoji by name.
enum SpokenEmoji {
    private static let names: [String: String] = {
        let list = """
        ❤️ heart,red heart,love|💔 broken heart|💜 purple heart|💙 blue heart|💚 green heart|💛 yellow heart|🧡 orange heart|🖤 black heart|🤍 white heart|🩷 pink heart|💕 hearts,two hearts|🥰 smiling with hearts,in love|😍 heart eyes|😘 kiss,kissing,blowing a kiss
        😀 grinning,happy,happy face|🙂 smile,smiley,smiley face,smiling,smiling face|😊 blushing,blush|😂 laughing,laugh,tears of joy,crying laughing,laughing crying|🤣 rolling on the floor laughing,rofl|😉 wink,winking,winky face|😎 cool,sunglasses|🤔 thinking,hmm|🙃 upside down,upside down face|😅 sweat smile,nervous laugh|😭 crying,sobbing,loudly crying|😢 sad,sad face,tear|😡 angry,angry face,mad|😱 scream,screaming,shocked|😴 sleeping,sleepy|🙄 eye roll,rolling eyes|😬 grimace,awkward|🤯 mind blown,exploding head|🥳 party face,partying|🤗 hug,hugging|😇 angel,innocent|🤷 shrug,shrugging|🤦 facepalm,face palm|😈 devil|💀 skull,dead|👻 ghost|🤖 robot|💩 poop,poo|👀 eyes,looking|🤓 nerd|🥺 pleading,puppy eyes|😋 yummy,delicious|🤢 sick,nauseated|🤮 vomiting,throwing up|🤐 zipper mouth|🤫 shush,shushing,quiet
        👍 thumbs up,thumb up,like|👎 thumbs down,thumb down,dislike|👏 clap,clapping,applause|🙏 pray,praying,please,thank you,folded hands,namaste|👋 wave,waving,hello,bye|💪 muscle,strong,flex,flexed arm|🤝 handshake|👌 ok,okay,ok hand|✌️ peace,victory|🤞 fingers crossed,crossed fingers|🙌 raised hands,hooray|👊 fist bump,fist|👉 pointing right,point right|👈 pointing left,point left|👆 pointing up,point up|👇 pointing down,point down|🫡 salute
        🔥 fire,flame,lit|🎉 party,party popper,celebration,tada,congratulations|🎂 birthday cake,birthday,cake|🎁 gift,present|🎈 balloon|⭐ star|✨ sparkles,sparkle|💯 hundred,one hundred,100|✅ check mark,checkmark,check,tick,done|❌ cross,cross mark,x|⚠️ warning|❓ question|❗ exclamation|💡 idea,light bulb,bulb|🚀 rocket|🏆 trophy|🥇 gold medal,medal|💰 money bag,money|📌 pin|📎 paper clip,paperclip|📅 calendar|⏰ alarm clock,alarm|📞 phone|📷 camera|💻 laptop,computer|🎮 video game,game controller,gaming|🎵 music,musical note,note|⚽ football,soccer,soccer ball|🏀 basketball|🏏 cricket|🎯 bullseye,target,dart|🔒 lock|🔑 key|🌹 rose|🌸 cherry blossom,blossom,flower|🌻 sunflower|🌈 rainbow|☀️ sun,sunny|🌙 moon|☁️ cloud|🌧️ rain|❄️ snowflake,snow|⚡ lightning,zap|🌍 earth,world,globe|🎄 christmas tree|☕ coffee|🍕 pizza|🍔 burger,hamburger|🍺 beer|🍷 wine|🥂 cheers,clinking glasses|🐶 dog|🐱 cat|🦄 unicorn|🐼 panda|🦋 butterfly|🚗 car|✈️ plane,airplane,aeroplane|🏠 house,home
        """
        var out: [String: String] = [:]
        for item in list.split(whereSeparator: { $0 == "|" || $0.isNewline }) {
            let p = item.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1)
            guard p.count == 2 else { continue }
            for n in p[1].split(separator: ",") { out[n.trimmingCharacters(in: .whitespaces)] = String(p[0]) }
        }
        return out
    }()

    /// Everything else goes by the name it has in Unicode, such as "octopus".
    private static let official: [String: String] = {
        var out: [String: String] = [:]
        for r in [0x1F300...0x1F64F, 0x1F680...0x1F6FF, 0x1F900...0x1F9FF, 0x1FA70...0x1FAFF] {
            for n in r { if let u = Unicode.Scalar(UInt32(n)), u.properties.isEmojiPresentation, let name = u.properties.name { out[name.lowercased().replacingOccurrences(of: "-", with: " ")] = String(u) } }
        }
        return out
    }()

    static func named(_ raw: String) -> String? {
        let n = raw.lowercased().replacingOccurrences(of: "-", with: " ").trimmingCharacters(in: .whitespaces)
        return names[n] ?? official[n] ?? official[n + " face"]
    }

    /// "Insert a thumbs up emoji".
    static func parse(_ text: String) -> String? {
        guard let g = Interpreter.groups("(?:(?:insert|type|add|write|put|send|give me|use)(?: in)? )?(?:a |an |the |some )?(.+?) emojis?|(?:insert|type|add|write|put)(?: in)? (?:a |an )(smiley(?: face)?)|(?:insert|type|add) emoji (.+)", text) else { return nil }
        return named(g[1] + g[2] + g[3])
    }

    /// Puts them into dictated text: "see you soon heart emoji".
    static func fill(_ text: String) -> String {
        guard text.range(of: "emoji", options: .caseInsensitive) != nil else { return text }
        var out: [String] = []
        for w in text.split(separator: " ", omittingEmptySubsequences: false).map(String.init) {
            let bare = w.lowercased().filter(\.isLetter)
            if bare == "emoji" || bare == "emojis" {
                var done = false
                for n in stride(from: min(4, out.count), through: 1, by: -1) {
                    let said = out.suffix(n).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",."))
                    if let e = named(said) {
                        out.removeLast(n)
                        if ["a", "an"].contains(out.last?.lowercased() ?? "") { out.removeLast() }
                        out.append(e); done = true; break
                    }
                }
                if done { continue }
            }
            out.append(w)
        }
        return out.joined(separator: " ")
    }
}

/// Pasting something other than the last thing as it is.
enum PasteJob: Hashable {
    case plain
    /// 2 is the one before the last.
    case older(Int)
    /// The last few things copied, in the order they were copied.
    case several(Int)
    /// What is selected joins what was copied already.
    case append, look

    static func parse(_ text: String) -> PasteJob? {
        if let g = Interpreter.groups("paste (?:the |my )?(?:last |latest )([a-z0-9]+) (?:things|copies|clips|items|texts|ones)(?: i copied| together| i've copied)?|paste (?:both|the last two)(?: things| copies| of them)?", text) {
            let n = g[1].isEmpty ? 2 : SpokenNumber.parse(g[1]) ?? 0
            return (2...20).contains(n) ? .several(n) : nil
        }
        if Interpreter.groups("(?:copy|add) (?:this|that|it) (?:too|as well|also)|also copy (?:this|that|it)|(?:add|append) (?:this|that|it|the selection) to (?:the |my )?(?:clipboard|copy|what i copied)|copy and add", text) != nil { return .append }
        if Interpreter.groups("(?:what(?:'s|\u{2019}s| is)|show(?: me)? what(?:'s|\u{2019}s| is)|show(?: me)?) (?:in )?(?:my |the )?clipboard|what did i (?:just |last )?copy(?: last)?", text) != nil { return .look }
        if Interpreter.groups("paste (?:(?:it|this|that) )?(?:as |in )?(?:plain|just the|only the)(?: text)?|paste (?:(?:it|this|that) )?(?:without|with no) (?:the )?(?:formatting|format|style|styles)|paste and match style|plain paste", text) != nil { return .plain }
        guard let g = Interpreter.groups("paste (?:the )?(?:(second|third|fourth|fifth) (?:to )?last|(?:one|thing|text|copy) (before)(?: (?:that|the last(?: one)?|this))?|(previous)|what i copied (before)(?: that)?)(?: (?:one|thing|text|copy|item|clip))?", text) else { return nil }
        return .older(["second": 2, "third": 3, "fourth": 4, "fifth": 5][g[1].lowercased()] ?? 2)
    }
}

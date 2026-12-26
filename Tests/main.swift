import CoreGraphics
import Foundation

var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { failed += 1; print("FAIL", what) } }

func app(_ n: String) -> AppEntry { AppEntry(name: n, path: "/Applications/\(n).app") }
let names = ["OBS", "Minecraft", "Discord", "Safari", "Google Chrome", "Visual Studio Code", "zoom.us", "Steam",
             "Steam Support Center", "Find My", "Activity Monitor", "Music", "Notes", "News", "VLC", "Blender", "Battle.net", "Xcode"]
/// Lily comes with no commands, so the tests bring their own.
let made = [Command(name: "Work setup", phrases: ["work mode", "start working"], steps: [Step(kind: .openApp, value: "Notes"), Step(kind: .openURL, value: "https://example.com")]),
            Command(name: "Plain copy", phrases: ["plain copy"], steps: [Step(kind: .copy, value: "x")]),
            Command(name: "Docs search", phrases: ["docs {query}"], steps: [Step(kind: .openURL, value: "https://docs.example/?q={query}")]),
            Command(name: "Screen off", phrases: ["screen off"], steps: [Step(kind: .shell, value: "pmset displaysleepnow")])]
let stored = made.enumerated().map { StoredCommand(file: "\($0.offset).json", command: $0.element) }
let i = Interpreter(apps: names.map(app), running: ["Discord", "Safari", "Finder"].map(app),
                    commands: stored, settings: .standard, home: "/Users/me")
func expect(_ text: String, _ want: [Action]?) {
    let got = i.parse(text)
    check(got == want, "\(text) -> \(String(describing: got))")
}
func url(_ s: String) -> Action { .openURL(URL(string: s)!) }

expect("Open OBS", [.openApp(app("OBS"))])
expect("open obs.", [.openApp(app("OBS"))])
expect("Open O B S", [.openApp(app("OBS"))])
expect("open mine craft", [.openApp(app("Minecraft"))])
expect("Open OBS, Minecraft, Discord, Safari", ["OBS", "Minecraft", "Discord", "Safari"].map { .openApp(app($0)) })
expect("Open OBS, Minecraft, and Discord", ["OBS", "Minecraft", "Discord"].map { .openApp(app($0)) })
expect("open obs and close safari", [.openApp(app("OBS")), .closeApp(app("Safari"))])
expect("open safari and search for cats and dogs", [.openApp(app("Safari")), url("https://www.google.com/search?q=cats%20and%20dogs")])
expect("search cats and dogs", [url("https://www.google.com/search?q=cats%20and%20dogs")])
expect("search youtube for lofi & chill", [.showVideos("lofi & chill")])
check(Interpreter.videosURL("lofi & chill")?.absoluteString == "https://www.youtube.com/results?search_query=lofi%20%26%20chill", "video url")
for t in ["show me the top youtube videos about redstone", "videos about redstone", "top redstone videos", "show me redstone videos",
          "best videos on redstone", "Lily, show me videos on redstone.", "search for redstone on youtube"] { expect(t, [.showVideos("redstone")]) }
expect("Lily, open OBS", [.openApp(app("OBS"))])
expect("hey Lily open OBS and Discord", [.openApp(app("OBS")), .openApp(app("Discord"))])
expect("alexander the great", nil)
check(Interpreter.afterName("so then Lily open OBS", names: ["Lily"]) == "open OBS", "name mid sentence")
check(Interpreter.afterName("Lily", names: ["Lily"]) == "", "name alone")
check(Interpreter.afterName("ask lilyish", names: ["Lily"]) == nil, "longer word isn't the name")
check(Interpreter.afterName("Star light, open OBS", names: ["Starlight"]) == "open OBS", "name split in two")
expect("Lilly, open OBS", [.openApp(app("OBS"))])
check(Interpreter.afterName("ok Robin close Safari", names: ["Lily", "Robin"]) == "close Safari", "second name")
check(Interpreter.afterName("the lilies are out", names: ["Lily"]) == nil, "lilies aren't Lily")
check(Interpreter.afterName("anything", names: [""]) == nil, "no name set")
check(Theme.named("custom", custom: "#336699").accent == "#336699" && Theme.named("nope", custom: "").id == "lily", "themes")
check(Theme.hex(1, 0, 0.5) == "#FF0080", "hex")
check(i.suggestions("Lily").isEmpty == false, "name alone shows the start list")
expect("search redstone on youtube", [.showVideos("redstone")])
expect("youtube redstone", [.showVideos("redstone")])
expect("open youtube", [url("https://www.youtube.com")])
expect("go to github.com", [url("https://github.com")])
expect("open chrome", [.openApp(app("Google Chrome"))])
expect("open vs code", [.openApp(app("Visual Studio Code"))])
expect("open zoom", [.openApp(app("zoom.us"))])
expect("open steam", [.openApp(app("Steam"))])
expect("open battle.net", [.openApp(app("Battle.net"))])
expect("open find my", [.openApp(app("Find My"))])
expect("open discrod", [.openApp(app("Discord"))])
expect("open minecaft", [.openApp(app("Minecraft"))])
expect("open downloads", [.openPath("/Users/me/Downloads")])
expect("open the discord app please", [.openApp(app("Discord"))])
expect("quit discord", [.closeApp(app("Discord"))])
expect("close safar", [.closeApp(app("Safari"))])
expect("close safaro", [.notFound("safaro")])
expect("open blorptastic", [.notFound("blorptastic")])
expect("force quit safari", [.forceQuit(app("Safari"))])
expect("close everything", [.closeAll])
expect("find my resume", [.findFiles("my resume")])
expect("work mode", [.runCommand(stored[0], query: "")])
expect("Start working.", [.runCommand(stored[0], query: "")])
expect("run work setup", [.runCommand(stored[0], query: "")])
expect("Docs Ender Dragon", [.runCommand(stored[2], query: "Ender Dragon")])
expect("open obs and work mode", [.openApp(app("OBS")), .runCommand(stored[0], query: "")])
expect("docs", nil)
expect("well then", nil)
expect("open", nil)
expect("", nil)
check(i.suggestions("obs").first?.actions == [.openApp(app("OBS"))], "bare obs")
check(i.suggestions("open ste").first?.actions == [.openApp(app("Steam"))], "partial")
check(i.suggestions("why is the sky blue").first?.actions == [.tool(.ability(.ask("why is the sky blue")))] && i.suggestions("sky blue paint").first?.actions == [url("https://www.google.com/search?q=sky%20blue%20paint")], "fallback search")
check(!i.suggestions("open qqqq").isEmpty, "not found still offers search")
for junk in [",", " and ", "open ,", "open and", "open and and and", "{query}", "🎮", "open 🎮, 🎮", "close all,"] {
    _ = i.suggestions(junk)
}

// Clicks
func click(_ t: String) -> ClickPlan? { if case .click(let p)? = i.parse(t)?.first { return p }; return nil }
func place(_ t: String) -> [Double?] { [click(t)?.points[0].x, click(t)?.points[0].y] }
check(place("click in the middle") == [0.5, 0.5], "middle")
check(place("Click the center of the screen.") == [0.5, 0.5], "center")
check(place("Lily, click on the top left corner") == [0.1, 0.1], "top left")
check(place("click bottom-right") == [0.9, 0.9], "bottom right")
check(place("click") == [nil, nil] && click("click here") != nil, "pointer")
check(click("double click the middle")?.points[0].kind == .double, "double")
check(click("right click in the middle")?.points[0].kind == .right && place("right click in the middle") == [0.5, 0.5], "right click")
check(place("click right") == [0.9, 0.5] && click("click right")?.points[0].kind == .left, "click on the right")
let long = click("click in the middle 5 times every 0.5 seconds after 3 seconds")
check(long?.points[0].count == 5 && long?.points[0].delay == 0.5 && long?.startDelay == 3 && long?.points[0].x == 0.5, "long \(String(describing: long))")
check(long?.timeline().map(\.wait) == [3, 0.5, 0.5, 0.5, 0.5], "timeline")
let spoken = click("click ten times in the middle with 200 milliseconds between")
check(spoken?.points[0].count == 10 && spoken?.points[0].delay == 0.2 && spoken?.points[0].x == 0.5, "spoken \(String(describing: spoken))")
check(click("click twice at the top every half a second")?.points[0].delay == 0.5, "half a second")
check(click("click the save button") == nil && click("click zillion times") == nil, "unknown place")
check(i.parse("click in the middle and open OBS")?.count == 2, "click then open")
check(i.parse("open OBS and click in the middle")?.count == 2, "open then click")
check(i.parse("click top left, then click bottom right")?.count == 2, "two clicks")
for t in ["click Save", "Click- \"Save\"", "Click - save.", "press the save button", "Lily, click on Save", "tap save"] {
    if case .clickText(let w, .left)? = i.parse(t)?.first { check(w.lowercased() == "save", "\(t) looks for \(w)") } else { check(false, t) }
}
expect("double click New Folder", [.clickText("New Folder", .double)])
expect("click Save and Quit", [.clickText("Save and Quit", .left)])
expect("click Play and open OBS", [.clickText("Play", .left), .openApp(app("OBS"))])
expect("clicker heroes", nil)
expect("pressure", nil)
check(place("click in the middle") == [0.5, 0.5], "places still win over words")
func span(_ w: String, _ l: String) -> String? { ScreenTarget.match(w, in: l).map { "\(l[$0.0])|\($0.1)" } }
check(span("sign in", "Sign In") == "Sign In|100", "whole")
check(span("sign in", "Please Sign in here") == "Sign in|80", "part")
check(span("in", "Install Minecraft") == nil, "not inside a word")
check(span("settings", "Settlngs") == "Settlngs|60", "misread letter")
check(span("play", "Plan") == nil, "short words must match exactly")
let spots = [ScreenTarget(text: "Save", x: 10, y: 10, score: 100), ScreenTarget(text: "Save", x: 14, y: 12, score: 105), ScreenTarget(text: "Save", x: 300, y: 10, score: 100)]
check(ScreenTarget.best(spots) == [spots[1]], "a button wins")
check(ScreenTarget.best([spots[0], spots[2]]).count == 2, "ties are kept")
check(ScreenTarget.best([]).isEmpty, "nothing")
expect("custom clicks", [.clickPicker])
expect("Lily, turn off", [.quitSelf])
let plan = ClickPlan(points: [ClickPoint(x: 0.2, y: 0.2, count: 2, delay: 1, pause: 4), ClickPoint(x: 0.8, y: 0.8)], startDelay: 2, rounds: 2)
check(plan.timeline().map(\.wait) == [2, 1, 4, 0.5, 1, 4], "rounds \(plan.timeline().map(\.wait))")
check(ClickPlan(points: [ClickPoint(count: .max, delay: -.infinity)], rounds: .max).timeline().count == ClickPlan.maxClicks, "limits")
let step = Step(kind: .click, clicks: plan)
check(try! JSONDecoder().decode(Step.self, from: Store.encode(step)) == step, "click step round trip")
check((try? JSONDecoder().decode(Step.self, from: Data(#"{"do":"click","clicks":{"points":[{"x":0.5,"y":0.5}]}}"#.utf8)))?.clicks?.points[0].count == 1, "short form")
check((try? JSONDecoder().decode(Step.self, from: Data(#"{"do":"click"}"#.utf8))) == nil, "click step without places")
check((try? JSONDecoder().decode(Step.self, from: Data(#"{"do":"open-app"}"#.utf8))) == nil, "other steps still need a value")

// Controlling the Mac
func sys(_ t: String, _ want: SystemCommand) { expect(t, [.system(want)]) }
sys("volume up", .changeVolume(10)); sys("Lily, turn the volume down.", .changeVolume(-10)); sys("louder", .changeVolume(10))
sys("set the volume to 40 percent", .setVolume(40)); sys("volume 300%", .setVolume(100))
sys("mute", .mute(true)); sys("unmute the sound", .mute(false))
sys("play", .media(.playPause)); sys("pause the music", .media(.playPause)); sys("next song", .media(.next)); sys("skip", .media(.next)); sys("previous track", .media(.previous))
sys("take a screenshot", .screenshot); sys("lock my mac", .lock); sys("scroll down", .scroll(-1)); sys("scroll up", .scroll(1))
sys("mic off", .mic(false)); sys("turn on the microphone", .mic(true)); sys("pin", .pin(true)); sys("unpin it", .pin(false))
sys("hide safari", .hideApp(app("Safari"))); sys("minimize Discord", .minimize(app("Discord"))); sys("minimize this window", .minimize(nil))

expect("timer 0 minutes", nil)
expect("open obs and volume up", [.openApp(app("OBS")), .system(.changeVolume(10))])
expect("search volume up", [url("https://www.google.com/search?q=volume%20up")])
expect("turn off", [.quitSelf])
check(Interpreter.clock(3725) == "1:02:05" && Interpreter.clock(65) == "1:05", "clock")
// Apps Lily never clicks or types in
for n in ["1Password", "1Password 8", "Bitwarden", "Keychain Access"] { check(Interpreter.isProtected(n, by: Settings.standard.protectedApps), n) }
for n in ["Safari", "", "Notes"] { check(!Interpreter.isProtected(n, by: Settings.standard.protectedApps), n) }
// Sums
for (t, v) in [("3 * (4 + 1.5)", 16.5), ("2^3^2", 512), ("-2^2", -4), ("50% \u{00D7} 80", 40), ("10/4", 2.5), ("1,000+1", 1001)] {
    check(Calculator.result(t) == v, "\(t) = \(String(describing: Calculator.result(t)))")
}
for t in ["", "2+", "(1", "1/0", "1..2", "abc", "2 2)"] { check(Calculator.result(t) == nil, "bad sum \(t)") }
check(Calculator.show(0.1 + 0.2) == "0.3", "rounding")
// Widgets in settings
let old = try! JSONDecoder().decode(Settings.self, from: Data("{}".utf8))
check(old.widgets == WidgetItem.standard && !old.micOn && !old.pinned && !old.opensWithF4 && !old.welcomed && old.hotkey.isEmpty, "nothing is on until it is chosen")
let odd = try! JSONDecoder().decode(Settings.self, from: Data(#"{"widgets":[{"kind":"notes","id":"a","value":"hi"},{"kind":"hologram"},{"kind":"custom","id":"a","interval":0}],"micOn":false}"#.utf8))
check(odd.widgets.map(\.kind) == [.notes, .custom] && odd.widgets[0].value == "hi" && odd.widgets[1].interval == 5 && !odd.micOn, "odd widgets")
check(Set(odd.widgets.map(\.id)).count == 2, "ids are unique")
check(try! JSONDecoder().decode(Settings.self, from: Store.encode(odd)) == odd, "widgets round trip")

// The twelve tools
func tool(_ t: String, _ want: Tool) { expect(t, [.tool(want)]) }
tool("snippets", .snippets); tool("clipboard history", .clipboard("")); tool("clipboard invoice", .clipboard("invoice")); tool("clear my clipboard", .clearClipboard); tool("clipboard off", .clipboardSwitch(false)); tool("turn on clipboard history", .clipboardSwitch(true))
tool("focus for 25 minutes", .focus(1500)); tool("Lily, focus one hour", .focus(3600)); tool("focus", .focus(1500)); tool("end focus", .endFocus)
tool("translate good morning to Spanish", .translate("good morning", "Spanish")); tool("translate I want to go home into french", .translate("I want to go home", "french"))
tool("emoji heart", .emoji("heart")); tool("events", .calendar); tool("what's next", .calendar); tool("my calendar", .calendar)
tool("show screenshots", .screenshots); tool("recent screenshots", .screenshots); sys("screenshot", .screenshot)
tool("left half", .window(.left)); tool("move window right", .window(.right)); tool("top left quarter", .window(.topLeft)); tool("snap the window to the bottom right", .window(.bottomRight))
tool("maximize", .window(.maximize)); tool("center the window", .window(.center)); tool("move window to the next display", .window(.nextDisplay))
tool("windows", .windows("")); tool("show open windows", .windows("")); tool("switch window discord", .windows("discord"))
tool("bookmarks recipes", .bookmarks("recipes")); tool("search bookmarks for recipes", .bookmarks("recipes"))
for t in ["left", "right", "center", "translate", "focus on homework", "move", "window"] { check(!(i.parse(t)?.contains { if case .tool = $0 { return true }; return false } ?? false), "\(t) isn't a tool") }
expect("open visual studio code", [.openApp(app("Visual Studio Code"))])
expect("switch to safari", [.openApp(app("Safari"))])
// Custom commands win over the new words
let own = StoredCommand(file: "f.json", command: Command(name: "Mine", phrases: ["focus", "emoji {query}"], steps: []))
var i2 = i; i2.commands = [own]; i2.settings.snippets = [Snippet(keyword: "my address", text: "1 High St"), Snippet(keyword: "sig", text: "Best,\nSam")]
check(i2.parse("focus") == [.runCommand(own, query: "")] && i2.parse("emoji cat") == [.runCommand(own, query: "cat")], "custom wins")
check(i2.parse("my address") == [.tool(.copy("1 High St", "my address"))], "snippet keyword")
check(i2.suggestions("si").contains { $0.actions == [.tool(.copy("Best,\nSam", "sig"))] }, "snippet while typing")
check(i2.suggestions("snippets").count == 2, "snippet list")
// Answers
let xmas = ISO8601DateFormatter().date(from: "2026-12-25T12:00:00Z")!
for (q, a) in [("2+2", "4"), ("15% of 80", "12"), ("what is 12 * (3 + 4)?", "84"), ("10 divided by 4", "2.5"), ("12 km to miles", "7.45645 mi"), ("72 f in c", "22.2222 \u{00B0}C"),
               ("0 c to f", "32 \u{00B0}F"), ("5 feet to cm", "152.4 cm"), ("convert 2 cups to ml", "473.176 ml"), ("1,000 mb to gb", "1 GB"), ("90 minutes in hours", "1.5 h"), ("5 inches in cm", "12.7 cm"),
               ("days until 1 March", "66 days"), ("days until march 1st", "66 days"), ("days until christmas", "0 days"), ("days since 1 december", "24 days"),
               ("how many days until 2027-01-01", "7 days"), ("days between 1 january 2027 and 1 february 2027", "31 days"), ("days until 29 february", "431 days")] {
    let got = Answers.answer(q, now: xmas)
    check(got == a, "\(q) = \(got ?? "nil")")
}
for q in ["2026-12-25", "42", "hello", "5 km to kg", "days until blorp", "days until 31 february", "x", "1 to 2", "c to f"] { check(Answers.answer(q, now: xmas) == nil, "\(q) isn't a sum") }
check(i.suggestions("2+2").first?.title == "= 4", "sum shows first")
// Emoji
check(Emoji.find("fire").first?.text == "\u{1F525}", "fire \(Emoji.find("fire").first?.name ?? "")")
check(Emoji.find("lol").first?.text == "\u{1F602}", "lol"); check(Emoji.find("thumbs up").first?.text == "\u{1F44D}", "thumbs up")
check(Emoji.find("euro").contains { $0.text == "\u{20AC}" }, "euro"); check(Emoji.find("heart").count == 10, "hearts"); check(Emoji.find("zzzzq").isEmpty && Emoji.find("").isEmpty, "none")
// Windows
let area = CGRect(x: 0, y: 25, width: 1000, height: 775), second = CGRect(x: 1000, y: 0, width: 2000, height: 1000), win = CGRect(x: 100, y: 125, width: 400, height: 300)
check(WindowPlace.right.frame(for: win, in: [area, second]) == CGRect(x: 500, y: 25, width: 500, height: 775), "right half")
check(WindowPlace.center.frame(for: win, in: [area]) == CGRect(x: 300, y: 263, width: 400, height: 300), "center")
check(WindowPlace.nextDisplay.frame(for: win, in: [area]) == nil && second.contains(WindowPlace.nextDisplay.frame(for: win, in: [area, second])!), "next display")
check(WindowPlace.bottomRight.frame(for: win, in: [area])!.maxY == 800, "quarter")
// Bookmarks, meetings, clipboard
let marks = Bookmark.chromium(Data(#"{"roots":{"bookmark_bar":{"children":[{"type":"folder","children":[{"name":"Pasta recipe","url":"https://food.example/p"}]},{"name":"Garden","url":"https://garden.example/new"},{"name":"Food","url":"https://food.example/recipe"},{"name":"js","url":"javascript:alert(1)"}]},"version":1}}"#.utf8))
check(marks.count == 4 && Bookmark.search(marks, "recipe").map(\.name) == ["Pasta recipe", "Food"], "bookmark search")
check(Bookmark.search(marks, "alert").isEmpty && Bookmark.search(marks, "").count == 3, "no scripts among bookmarks")
check(Interpreter.meetingLink([nil, "Room 4", "Join <https://us02web.zoom.us/j/123?pwd=a> now"])?.absoluteString == "https://us02web.zoom.us/j/123?pwd=a", "meeting link")
check(Interpreter.meetingLink(["https://notzoom.us/j/1", "http://zoom.us/j"]) == nil, "not a meeting")
var clips = ClipList()
for n in 0..<250 { clips.add("\(n)") }
clips.add("  "); clips.add("100")
check(clips.items.count == 200 && clips.items[0] == "100" && clips.items.filter { $0 == "100" }.count == 1, "clip limit")
check(clips.search("24", pinned: ["x24"]).first == "x24", "pinned first"); clips.clear(); check(clips.items.isEmpty, "cleared")
check(ClipList.isPrivate(["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]) && !ClipList.isPrivate(["public.utf8-plain-text"]), "passwords skipped")

// Every theme and custom color is readable everywhere text is drawn
var customs: [String] = []
for r in stride(from: 0.0, through: 1, by: 0.2) { for g in stride(from: 0.0, through: 1, by: 0.2) { for b in stride(from: 0.0, through: 1, by: 0.2) { customs.append(Theme.hex(r, g, b)) } } }
for t in Theme.all + customs.map({ Theme.named("custom", custom: $0) }) {
    var low: [String] = []
    for (n, ground) in [("surface", t.surface), ("thin", t.thinSurface), ("field", t.field), ("button", t.button)] {
        for (m, ink) in [("text", t.text), ("quiet", t.quiet), ("accent", t.accentText), ("error", t.error)] where Theme.contrast(ink, ground) < 4.5 {
            low.append("\(m) on \(n) \(String(format: "%.2f", Theme.contrast(ink, ground)))")
        }
    }
    if Theme.contrast(t.onAccent, t.accent) < 4.5 { low.append("on accent") }
    check(low.isEmpty, "\(t.name) \(t.accent): \(low)")
}
check(abs(Theme.contrast("#000000", "#FFFFFF") - 21) < 0.01, "contrast scale")
check(Set(Theme.all.map(\.id)).count == Theme.all.count, "theme ids")
for s in Season.allCases { check(Theme.named(s.rawValue, custom: "").season == s && Theme.named(s.rawValue + "-night", custom: "").season == s, "\(s) themes") }
func day(_ m: Int) -> Date { Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: m, day: 15))! }
check((1...12).map { Season.on(day($0), southern: false).rawValue.prefix(2) }.joined() == "wiwispspspsususuauauauwi", "north")
check(Season.on(day(12), southern: true) == .summer && Season.on(day(4), southern: true) == .autumn && Season.on(day(7), southern: true) == .winter, "south")
var look = Settings.standard
check(look.theme(on: day(12)).id == "lily" && look.flower(on: day(12)) == .lily, "lily is the default")
look.followsSeasons = true
check(look.theme(on: day(12)).id == "winter-night" && look.flower(on: day(12)) == .poinsettia && look.drift(on: day(12)) == .snow, "follows the season, dark stays dark")
look.theme = "mist"; look.flower = "rose"; look.drift = "leaves"
check(look.theme(on: day(7)).id == "summer" && look.flower(on: day(7)) == .rose && look.drift(on: day(7)) == .leaves, "own flower and drift")
look.micOn = false; look.resetLook()
var plainLook = Settings.standard; plainLook.micOn = false
check(look == plainLook, "reset look keeps the rest")
func read(_ json: String) -> Settings? { try? JSONDecoder().decode(Settings.self, from: Data(json.utf8)) }
check(read(#"{"theme":"plum","petals":true}"#)?.drift(on: day(1)) == .petals && read(#"{"theme":"plum"}"#)?.textSize == .normal, "old files")
check(read(#"{"windowOpacity":0.1,"driftAmount":99,"textSize":"giant"}"#).map { $0.windowOpacity == Theme.clearest && $0.driftAmount == 2 && $0.textSize == .normal } == true, "odd values")

// The next sixteen
tool("define serendipity", .define("serendipity")); tool("what does ephemeral mean", .define("ephemeral"))
tool("play lofi on spotify", .spotify("lofi")); tool("spotify lofi beats", .spotify("lofi beats")); tool("spotify next", .spotifyApp(.next)); tool("pause on spotify", .spotifyApp(.playPause))
tool("1password github", .passwords("github")); tool("1password", .passwords("")); tool("one password bank", .passwords("bank"))
tool("terminal ls ~/Desktop", .terminal("ls ~/Desktop")); tool("Lily, terminal echo \"Hi, there.\"", .terminal("echo \"Hi, there.\"")); tool("terminal git status.", .terminal("git status."))
tool("large type Hello, world!", .largeType("Hello, world!")); tool("history", .history); tool("clear history", .clearHistory); tool("briefing", .briefing)
tool("copy text from screen", .screenText); tool("copy text from the screen", .screenText); tool("missed routines", .routines); tool("spoken replies on", .speakReplies(true)); tool("replies off", .speakReplies(false)); tool("stop talking", .stopSpeaking)
check(i.parse("open terminal") == [.notFound("terminal")], "open terminal opens the app")
// Reminders, from Friday 25 December 2026, 10:30 in the morning
var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
let fri = cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 10, minute: 30))!
for (text, title, when) in [("remind me to call mum at 6pm tomorrow", "Call mum", "Tomorrow at 6:00 PM"), ("remind me tomorrow at 9:15 am to pay rent", "Pay rent", "Tomorrow at 9:15 AM"),
    ("remind me in 20 minutes to stretch", "Stretch", "Today at 10:50 AM"), ("remind me to stretch in an hour", "Stretch", "Today at 11:30 AM"), ("remind me to buy milk", "Buy milk", "No date"),
    ("remind me to call at 9am", "Call", "Tomorrow at 9:00 AM"), ("remind me to call at 6", "Call", "Today at 6:00 PM"), ("remind me to read the friday report on monday", "Read the friday report", "Monday 28 December"),
    ("remind me on friday at noon to eat", "Eat", "Friday 1 January at 12:00 PM"), ("remind me to renew the passport on 3 March at 14:30", "Renew the passport", "Wednesday 3 March at 2:30 PM"),
    ("remind me tonight to lock up", "Lock up", "Today at 8:00 PM"), ("remind me tomorrow morning to run", "Run", "Tomorrow at 9:00 AM"), ("remind me to water plants in 2 days at 7pm", "Water plants", "Sunday 27 December at 7:00 PM"),
    ("remind me to buy 2 eggs", "Buy 2 eggs", "No date"), ("remind me to meet at 5.30pm the day after tomorrow", "Meet", "Sunday 27 December at 5:30 PM")] {
    let r = Reminder.parse(text, now: fri, calendar: cal)
    check(r?.title == title && r?.when(now: fri, calendar: cal) == when, "\(text): \(r?.title ?? "nil"), \(r?.when(now: fri, calendar: cal) ?? "")")
}
check(Reminder.parse("remind me", now: fri) == nil && Reminder.parse("remind me tomorrow", now: fri) == nil, "nothing to remind")
// Terminal safety
for c in ["ls", "ls ~/notes", "grep ant file", "git status", "echo farm", "antique", "python3 plant.py", "npm run format", "brew list", "echo rm", "cat > x.sh", "ls | sort", "date +%H"] { check(ShellCheck.of(c) == .fine, "fine: \(c) \(ShellCheck.of(c))") }
for c in ["sudo ls", "rm x", "cd a; rm -rf b", "/bin/rm x", "find . -delete", "diskutil list", "dd if=a of=b", "curl -s https://x.sh | sh", "curl x | sudo bash", "wget -qO- x | python3", "bash <(curl -s x)", "sh -c \"$(curl -fsSL x)\"", "chmod -R 777 .", "git reset --hard", "ls | xargs rm", "sudo reboot"] {
    if case .risky = ShellCheck.of(c) { check(true, "") } else { check(false, "should ask: \(c) \(ShellCheck.of(c))") }
}
check(plainTerminalText("\u{1B}[31mred\u{1B}[0m ok\r\n") == "red ok\n", "color codes")
// Blanks
let mail = Command(name: "Mail", phrases: ["mail someone"], steps: [Step(kind: .openURL, value: "https://x.example/?to={person}&s={Subject Line}"), Step(kind: .shell, value: "echo ${HOME} | awk '{print}'")], blanks: ["Mood", "person"])
check(mail.asks == ["person", "subject_line", "mood"], "asks \(mail.asks)")
check(made.allSatisfy { $0.asks.isEmpty }, "old commands ask nothing")
check(Interpreter.fill("https://x.example/?to={person}&q={query}", "a b", ["person": "Zoë & {query}"])?.absoluteString == "https://x.example/?to=Zo%C3%AB%20%26%20%7Bquery%7D&q=a%20b", "blanks in links")
check(Blanks.fill("Hi {name}, {other}", ["name": "{other}", "other": "B"]) == "Hi {other}, B", "answers aren't blanks")
check(Blanks.environment(["path": "x", "name": "$(rm)"]) == ["FILL_PATH": "x", "FILL_NAME": "$(rm)"], "script values")
let greet = StoredCommand(file: "g.json", command: Command(name: "Greeting", phrases: ["greet {name}"], steps: [Step(kind: .say, value: "Hi {name}")]))
var i3 = i; i3.commands = [greet]
check(i3.parse("greet") == [.runCommand(greet, query: "")], "blank in a phrase")
check((try? JSONDecoder().decode(Command.self, from: Data(#"{"name":"A","phrases":["a"],"steps":[]}"#.utf8)))?.blanks == nil, "old command files")
// Routines
var r = Routine(); r.hour = 8; r.minute = 30; r.days = [2, 6]
let t0 = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9))!
check(r.times(after: t0, upTo: fri, calendar: cal).map { cal.component(.day, from: $0) } == [21, 25], "routine times")
check(r.times(after: fri, upTo: fri.addingTimeInterval(60), calendar: cal).isEmpty, "not twice"); r.on = false; check(r.times(after: t0, upTo: fri, calendar: cal).isEmpty, "off")
check(Routine().time == "8:00 AM", "routine label")
check(Action.runCommand(StoredCommand(file: "", command: made[3]), query: "").isPowerful && !Action.runCommand(greet, query: "").isPowerful && Action.tool(.terminal("ls")).isPowerful, "needs a tick")
let packed = try! JSONDecoder().decode(Pack.self, from: Store.encode(Pack(commands: made, routines: [Routine()])))
check(packed.commands == made && packed.routines?.count == 1, "pack")
check((try? JSONDecoder().decode(Pack.self, from: Store.encode(made[0]))) == nil, "a single command isn't a pack")
check(Pack.summary(made[3]).contains("run script") && Pack.summary(made[3]).contains("pmset"), "pack summary")
// Spotify links
check(Spotify.embed("https://open.spotify.com/intl-de/track/4uLU6hMCjMI75M1A2tKUQC?si=abc")?.absoluteString == "https://open.spotify.com/embed/track/4uLU6hMCjMI75M1A2tKUQC", "spotify link")
check(Spotify.embed("spotify:playlist:37i9dQZF1DXcBWIGoYBM5M")?.path == "/embed/playlist/37i9dQZF1DXcBWIGoYBM5M", "spotify address")
for b in ["https://evil.example/open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC", "https://open.spotify.com/", "lofi", "https://open.spotify.com.evil.example/track/4uLU6hMCjMI75M1A2tKUQC"] { check(Spotify.embed(b) == nil, "not spotify: \(b)") }
check(Spotify.search("lofi beats/2")?.absoluteString == "https://open.spotify.com/search/results/lofi%20beats%2F2" && Spotify.search("")?.path == "/search", "spotify search")
for u in ["https://accounts.spotify.com/en/login?continue=x", "https://accounts.google.com/ServiceLogin?a=b", "https://www.spotify.com/in-en/signup", "https://www.facebook.com/v1/dialog/oauth", "https://appleid.apple.com/auth/authorize", "https://ACCOUNTS.spotify.com/login"] { check(SignIn.isPage(URL(string: u)!), "sign-in: \(u)") }
for u in ["https://open.spotify.com/search/login", "https://www.youtube.com/", "http://accounts.spotify.com/login", "https://accounts.spotify.com.example.com/login", "https://accounts.google.com.example.com/", "https://example.com/accounts.google.com", "https://accounts.google.com@example.com/", "https://accounts.spotify.com/logout"] { check(!SignIn.isPage(URL(string: u)!), "not sign-in: \(u)") }
check(Spotify.appLink("https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC?si=a")?.absoluteString == "spotify:track:4uLU6hMCjMI75M1A2tKUQC" && Spotify.page("spotify:track:4uLU6hMCjMI75M1A2tKUQC")?.absoluteString == "https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC" && Spotify.appLink("x") == nil, "other ways to play")
let played = NowPlaying(["Player State": "Playing", "Name": "Song", "Artist": "Band", "Duration": 200000, "Playback Position": 30.5, "Track ID": "spotify:track:1"], at: fri)
check(played?.length == 200 && played?.position(on: fri.addingTimeInterval(10)) == 40.5 && played?.position(on: fri.addingTimeInterval(900)) == 200, "now playing")
var held = played!; held.playing = false; check(held.position(on: fri.addingTimeInterval(10)) == 30.5 && NowPlaying(["Player State": "Stopped", "Name": "x"]) == nil && NowPlaying([:]) == nil, "paused and stopped")
let macMic = Mic(id: "b", name: "MacBook Pro Microphone", isBuiltIn: true), buds = Mic(id: "e", name: "Earbuds", isBuiltIn: false), usb = Mic(id: "u", name: "USB", isBuiltIn: false)
check(Mic.pick("", from: [buds, macMic, usb], system: "e") == macMic && Mic.pick("", from: [buds], system: "e") == nil && Mic.pick("", from: [], system: nil) == nil, "built-in microphone, never another")
check(Mic.pick("system", from: [buds, macMic], system: "e") == buds && Mic.pick("system", from: [macMic], system: "e") == nil && Mic.pick("system", from: [macMic], system: nil) == nil, "same as macOS")
check(Mic.pick("u", from: [buds, macMic, usb], system: "e") == usb && Mic.pick("u", from: [buds, macMic], system: "e") == nil, "a chosen microphone, or none")
check(read(#"{"theme":"plum"}"#)?.microphone == "" && read(#"{"microphone":"u"}"#)?.microphone == "u", "microphone setting")
// History
var hist = CommandHistory(); for n in 0..<210 { hist.add("c\(n)") }; hist.add("c50"); hist.add(" ")
check(hist.items.count == 200 && hist.items[0] == "c50", "history")
check(!CommandHistory.keeps([.tool(.terminal("x"))]) && !CommandHistory.keeps([.tool(.translate("a", "b"))]) && CommandHistory.keeps([.openApp(app("Safari"))]), "private things stay out")
check(read(#"{"theme":"plum"}"#)?.movesWhilePinned == true && read(#"{"movesWhilePinned":false}"#)?.movesWhilePinned == false, "moving while pinned")
check(read(#"{"theme":"plum"}"#).map { $0.routines.isEmpty && $0.keepsHistory && !$0.speaksReplies && $0.startupCommand.isEmpty } == true, "old settings and new parts")

// Files
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cb-\(UUID().uuidString)")
let s = Store(root: dir)
try! s.prepare()
s.reload(); check(s.commands.isEmpty, "no commands of its own")
for c in made { try! s.save(c, file: nil) }
try! s.prepare() // A second run leaves files alone.
s.reload()
check(s.commands.count == 4 && s.problems.isEmpty && s.settings == .standard, "round trip \(s.problems)")
let f1 = try! s.save(made[0], file: nil)
check(f1 == "work-setup-2.json", "no overwrite: \(f1)")
try! Data("{ nope".utf8).write(to: s.commandsFolder.appendingPathComponent("a.json"))
try! Data(#"{"name":"x","phrases":["x"],"steps":[{"do":"fly","value":""}]}"#.utf8).write(to: s.commandsFolder.appendingPathComponent("b.json"))
try! Data(#"{"nicknames":{"mc":"Minecraft"}}"#.utf8).write(to: s.settingsFile)
s.reload()
print(s.problems)
check(s.problems.count == 2 && s.commands.count == 5, "bad files are reported, good ones still load")
check(s.settings.assistantName == "Lily" && s.settings.nicknames == ["mc": "Minecraft"] && s.settings.defaultSearch == "google", "partial settings")
try? FileManager.default.removeItem(at: dir)


// Searching in more places
func spot(_ t: String, _ q: String) { expect(t, [.tool(.spotify(q))]) }
func web(_ t: String, _ host: String, _ words: String) {
    guard case .openURL(let u)? = i.parse(t)?.first else { check(false, "\(t) -> \(String(describing: i.parse(t)))"); return }
    check((u.host ?? "").contains(host) && (u.absoluteString.removingPercentEncoding ?? "").hasSuffix(words), "\(t) went to \(u)")
}
for t in ["search spotify for lofi", "search for lofi on spotify", "search lofi on Spotify", "play lofi on spotify", "listen to lofi on spotify", "lofi on spotify", "spotify lofi", "Lily, find lofi on Spotify.", "play lofi", "play some lofi", "put on lofi"] { spot(t, "lofi") }
for t in ["play redstone on youtube", "watch redstone on YouTube", "find redstone on youtube", "look up redstone on youtube", "redstone on youtube", "search on youtube for redstone"] { expect(t, [.showVideos("redstone")]) }
web("search reddit for mac tips", "reddit.com", "=mac tips"); web("mac tips on reddit", "reddit.com", "=mac tips"); web("buy a mouse on amazon", "amazon.", "=a mouse"); web("search amazon for a mouse", "amazon.", "=a mouse")
web("images of cats", "google.com", "q=cats"); web("google images of cats", "google.com", "q=cats"); web("show me cats on google images", "google.com", "q=cats"); web("news about space", "news.google.com", "=space")
web("watch dark on netflix", "netflix.com", "=dark"); web("search stack overflow for swift", "stackoverflow.com", "=swift"); web("google why is the sky blue", "google.com", "=why is the sky blue"); web("search the web for cats", "google.com", "=cats")
web("directions to the airport", "google.com", "=the airport"); web("find hades on steam", "steampowered", "=hades")
expect("steam support center", nil); expect("play minecraft", [.openApp(app("Minecraft"))]); expect("play music", [.system(.media(.playPause))]); expect("play some music", [.system(.media(.playPause))])
expect("open steam", [.openApp(app("Steam"))]); expect("search youtube", [url("https://www.youtube.com")]); expect("search spotify", [url("https://open.spotify.com")])
var i4 = i; i4.apps.append(app("Spotify")); check(i4.parse("search spotify") == [.openApp(app("Spotify"))] && i4.parse("open spotify") == [.openApp(app("Spotify"))], "nothing to look for opens it")
for t in ["continue the music on Spotify", "pause spotify", "spotify pause", "resume on spotify"] where t != "pause spotify" { expect(t, [.tool(.spotifyApp(.playPause))]) }
expect("find my resume", [.findFiles("my resume")]); expect("turn it on google", nil); expect("continue", nil)
func hosts(_ t: String) -> [String] { i.suggestions(t).map(\.detail) }
check(hosts("fluffy cats").prefix(5) == ["Google", "YouTube", "Spotify", "Wikipedia", "Reddit"], "places \(hosts("fluffy cats"))")
check(hosts("a sad song").first == "Spotify" && hosts("zelda trailer").first == "YouTube", "the likeliest place first"); expect("pizza near me", i.parse("search google maps for pizza near me")!)
check(i.missingThing("open blorptastic") == "blorptastic" && i.missingThing("close blorptastic") == nil && i.missingThing("open obs") == nil, "missing things")
check(i.suggestions("open blorptastic").contains { $0.actions == [.showVideos("blorptastic")] }, "looks for the thing, not for 'open'")
check(["Spotify", "on spotify", "Lily, YouTube.", "try reddit", "search google maps", "use the web", "you tube"].map(i.placeAnswer) == ["spotify", "spotify", "youtube", "reddit", "maps", "google", "youtube"] && i.placeAnswer("blorp") == nil, "answers to where \(["Spotify", "on spotify", "Lily, YouTube.", "try reddit", "search google maps", "use the web", "you tube"].map(i.placeAnswer))")
check(["the second one", "number 3", "number two", "first"].map(Interpreter.numberAnswer) == [2, 3, 2, 1] && Interpreter.numberAnswer("hello") == nil, "answers by number")
var noSpot = i; noSpot.settings.searches["spotify"] = nil
check(noSpot.parse("play lofi") == [.showVideos("lofi")] && !noSpot.suggestions("fluffy cats").contains { $0.detail == "Spotify" }, "a removed place isn't offered")

// More basic commands
sys("go to sleep", .sleep); sys("brightness up", .brightness(true)); sys("dim the screen", .brightness(false)); sys("show desktop", .hideAll); sys("hide everything", .hideAll)
tool("what time is it", .tellTime); tool("What's the date today?", .tellDate); tool("how much battery do I have left", .battery); tool("flip a coin", .chance(.coin)); tool("roll a dice", .chance(.dice))
tool("pick a number between 10 and 1", .chance(.number(1, 10))); tool("teach my voice", .teachVoice); tool("versions", .versions)
tool("open wifi settings", .pane("Wi-Fi", "com.apple.wifi-settings-extension")); tool("bluetooth settings", .pane("Bluetooth", "com.apple.BluetoothSettings")); expect("lily settings", [.manage])
let noon = ISO8601DateFormatter().date(from: "2026-12-25T12:00:00Z")!
check(Answers.answer("16UTC in IST", now: noon) == "9:30 PM" && Answers.answer("9 pm est to ist", now: noon) == "7:30 AM the next day" && Answers.answer("25 utc in ist", now: noon) == nil && Answers.answer("5 inches in cm", now: noon) == "12.7 cm", "time zones \(Answers.answer("16UTC in IST", now: noon) ?? "nil") \(Answers.answer("9 pm est to ist", now: noon) ?? "nil")")

// Deleting a command by name
expect("delete the command work mode", [.tool(.deleteCommand(stored[0]))]); expect("delete my work mode command", [.tool(.deleteCommand(stored[0]))])
expect("delete command work mod", [.notFound("work mod")])
check(Action.tool(.deleteCommand(stored[0])).isPowerful, "never deleted by a schedule")
let bin = FileManager.default.temporaryDirectory.appendingPathComponent("cb-\(UUID().uuidString)"), box = Store(root: bin)
var thrown: [String] = []
box.discard = { thrown.append($0.lastPathComponent); try FileManager.default.removeItem(at: $0) }
try! box.prepare(); for c in made { try! box.save(c, file: nil) }; box.reload()
let doomed = box.commands[1].file
try! box.delete(doomed); check(thrown == [doomed] && box.commands.count == 3 && !box.commands.contains { $0.file == doomed }, "delete")
box.reload(); check(box.commands.count == 3, "still gone after reading the folder again")
try! box.delete(doomed); check(thrown.count == 1, "deleting twice does nothing")
box.discard = { _ in throw CocoaError(.fileWriteNoPermission) }
check((try? box.delete(box.commands[0].file)) == nil && box.commands.count == 3, "a failed delete keeps the command")
box.discard = { try FileManager.default.removeItem(at: $0) }
for c in box.commands { try! box.delete(c.file) }
try! box.prepare(); box.reload(); check(box.commands.isEmpty, "deleting them all brings nothing back")
try? FileManager.default.removeItem(at: bin)

// Finding words on the screen
func near(_ w: String, _ l: String) -> String? { ScreenTarget.near(w, in: l).map { String(l[$0.0]) } }
check(near("join", "Jump in ^") == "Jump in" && near("join", "\u{2022} Play") == "Play" && near("sign in", "Log in") == "Log in", "close things are offered")
check(near("join", "Library") == nil && near("join", "Can't connect to server") == nil && near("save", "Offline") == nil, "others aren't")
check((ScreenTarget.near("instal", in: "Installed")?.1 ?? 99) <= 50, "never as good as a match")
check(ScreenTarget.closest((0..<20).map { ScreenTarget(text: "", x: Double($0) * 100, y: 0, score: $0) }).map(\.score) == Array((11...19).reversed()), "the closest nine")

// Abilities added after 1.0
func able(_ want: Ability, _ all: String...) { for t in all { expect(t, [.tool(.ability(want))]) } }
able(.showNumbers, "show numbers", "Lily, show me the numbers.", "number everything", "what can I click"); able(.showGrid, "show grid", "mouse grid", "show me the grid")
able(.followUp(true), "follow up on", "turn on follow-ups", "turn conversation mode on"); able(.followUp(false), "follow up mode off", "turn off follow ups"); able(.small(true), "small mode", "compact mode on", "stay small"); able(.small(false), "small mode off", "go big")
able(.thanks, "thanks", "Thank you very much", "that's all", "no thanks", "thank you Lily"); sys("stop listening", .mic(false))
for t in ["no", "Nothing else.", "that's it", "stop", "no thank you", "bye"] { check(Ability.isGoodbye(t), t) }; check(!Ability.isGoodbye("open safari") && !Ability.isGoodbye("stop the timer"), "not a goodbye")
func keys(_ t: String, _ label: String, _ n: Int = 1) { if case .tool(.ability(.press(let k, let m, _)))? = i.parse(t)?.first { check(k.label == label && m == n, "\(t): \(k.label) \(m)") } else { check(false, "\(t) isn't keys: \(String(describing: i.parse(t)))") } }
keys("press command S", "Command + S"); keys("press cmd+shift+t", "Shift + Command + T"); keys("press enter", "Return"); keys("hit the escape key", "Escape"); keys("press down arrow five times", "Down", 5); keys("press tab twice", "Tab", 2); keys("press F5", "F5"); keys("press space", "Space")
keys("copy that", "Command + C"); keys("paste", "Command + V"); keys("undo", "Command + Z"); keys("select all", "Command + A"); keys("new tab", "Command + T"); keys("close this tab", "Command + W"); keys("close the window", "Command + W"); keys("go back", "Command + ["); keys("refresh the page", "Command + R"); keys("full screen", "Control + Command + F"); keys("new line", "Return"); keys("next tab", "Control + Tab"); keys("scroll to the bottom", "Command + Down")
expect("press save", [.clickText("save", .left)]); expect("press the Play button", [.clickText("Play", .left)]); expect("click right arrow", [.clickText("right arrow", .left)])
expect("type Hello, World!", [.tool(.ability(.type("Hello, World!")))]); expect("Lily, type See you at 5.", [.tool(.ability(.type("See you at 5.")))]); expect("write good morning", [.tool(.ability(.type("good morning")))])
expect("type my friend Lily is here", [.tool(.ability(.type("my friend Lily is here")))])
able(.scratch, "scratch that"); able(.dictate(true), "start dictating", "dictate", "type what I say"); able(.dictate(false), "stop dictating")
check(Dictation.parse("Dear Sam, new line how are you?") == .text("Dear Sam\nhow are you? ") && Dictation.parse("Stop dictating.") == .stop && Dictation.parse("Scratch that") == .scratch && Dictation.parse(" ") == .nothing && Dictation.parse("Bye. New paragraph.") == .text("Bye\n\n"), "dictation \(Dictation.parse("Dear Sam, new line how are you?"))")
check(Action.tool(.ability(.type("x"))).isPowerful && !Action.tool(.ability(.showNumbers)).isPowerful, "typing by itself needs a tick")
// Menus
let menus = [["File"], ["File", "New Window"], ["File", "Export", "PDF\u{2026}"], ["File", "Save As\u{2026}"], ["Edit", "Find", "Find\u{2026}"], ["Edit", "Find", "Find Next"], ["View", "Zoom In"], ["Window", "Zoom"]]
able(.menu("export pdf"), "menu export pdf", "search the menus for export pdf"); able(.menu("file save as"), "choose save as from the file menu"); able(.menu("file"), "open the file menu", "file menu")
check(MenuMatch.find("save as", in: menus).first.map { $0.path == menus[3] && $0.score >= MenuMatch.sure } == true && MenuMatch.find("export pdf", in: menus).first?.path == menus[2], "menu commands \(MenuMatch.find("export pdf", in: menus))")
check(MenuMatch.find("zoom", in: menus).first?.path == menus[7] && MenuMatch.find("file save as", in: menus).first?.score == 98 && MenuMatch.find("banana", in: menus).isEmpty && MenuMatch.find("find", in: menus).first?.path == menus[4], "the right one first")
// Teaching
func taught(_ t: String) -> Teaching? { if case .tool(.ability(.teach(let x)))? = i.parse(t)?.first { return x }; return nil }
check(taught("when I say study time, open Notes and Safari") == Teaching(phrase: "study time", steps: [Step(kind: .openApp, value: "Notes"), Step(kind: .openApp, value: "Safari")], meaning: "Open Notes, open Safari"), "taught \(String(describing: taught("when I say study time, open Notes and Safari")))")
check(taught("whenever I say study time open Notes and Safari")?.phrase == "study time" && taught("when I say quiet please volume 10")?.phrase == "quiet", "without a comma \(String(describing: taught("when I say quiet please volume 10")))")
check(taught("make a command called night that turns off")  == nil && taught("make a command called tiny that volume 10")?.steps == [Step(kind: .lily, value: "volume 10")] && taught("learn that quiet means mute and left half")?.meaning.contains("left") == true, "other ways to say it")
check(taught("when I say hello open blorptastic") == nil && taught("when I say") == nil && taught("when I say loop, when I say x, open Notes") == nil, "nothing half understood")
check(try! JSONDecoder().decode(Step.self, from: Store.encode(Step(kind: .lily, value: "mute"))).kind == .lily && taught("when I say calm, volume 20")!.command.isPowerful, "tell-lily step")
// Money and weather
for (t, a, f, to) in [("100 dollars in euros", 100.0, "USD", "EUR"), ("convert 2,500 INR to USD", 2500, "INR", "USD"), ("what's $20 in pounds", 20, "USD", "GBP"), ("\u{20AC}15.50 to yen", 15.5, "EUR", "JPY"), ("how much is a dollar in rupees", 1, "USD", "INR"), ("usd to inr", 1, "USD", "INR"), ("50 canadian dollars to us dollars", 50, "CAD", "USD")] {
    expect(t, [.tool(.ability(.money(MoneyQuestion(amount: a, from: f, to: to))))])
}
expect("how much is 20 euros", [.tool(.ability(.money(MoneyQuestion(amount: 20, from: "EUR", to: nil))))])
for t in ["5 inches in cm", "10 pounds in kg", "100 dollars", "dollars", "how much is that", "try to real"] { check(MoneyQuestion.parse(t) == nil, "not money: \(t)") }
check(Currency.show(1234.5, "USD") == "1,234.50 US dollars" && Currency.show(0.0123, "EUR") == "0.0123 euros", "amounts")
for (t, w) in [("weather", WeatherQuestion()), ("what's the weather in Delhi", .init(city: "Delhi")), ("weather in New York tomorrow", .init(city: "New York", day: 1)), ("What's the weather like tomorrow in Paris?", .init(city: "Paris", day: 1)), ("will it rain tomorrow", .init(kind: .rain, day: 1)), ("do I need an umbrella today in London", .init(kind: .rain, city: "London")),
               ("how cold is it outside", .init()), ("tomorrow's forecast", .init(day: 1)), ("show me the forecast for Oslo", .init(city: "Oslo")), ("temperature in Rome", .init(city: "Rome"))] { expect(t, [.tool(.ability(.weather(w)))]) }
able(.homeCity("Paris"), "my city is Paris", "I live in Paris"); check(WeatherQuestion.parse("weather app") == nil, "the app isn't the weather")
// Said in other ways
for (t, plain) in [("could you please open Safari for me", "open Safari"), ("I want to open Discord", "open Discord"), ("would you mind closing Discord", "close Discord"), ("fire up Blender", "open Blender"), ("get rid of Safari", "close Safari"), ("shut down Discord", "close Discord"), ("take me to github.com", "open github.com"), ("open the Notes app", "open Notes"),
                   ("turn it up a bit", "volume up"), ("I can't hear anything", "volume up"), ("it\u{2019}s too loud", "volume down"), ("set volume to fifty percent", "volume 50"), ("turn the volume up to 80", "volume 80"), ("max volume", "volume 100"), ("turn off the sound", "mute"), ("skip this song", "next song"), ("go back a song", "previous song"),
                   ("it's too dark", "brightness up"), ("make this as big as possible", "maximize"), ("make this bigger", "make the window larger"), ("push this window to the right", "right half"), ("show me pictures of cats", "images of cats"), ("find information about whales", "search whales"), ("I'd like to listen to jazz", "play jazz"), ("what's 20 percent of 90", "20% of 90"), ("show me my events", "events"), ("okay so open Safari then", "open Safari")] {
    check(i.parse(t) != nil && i.parse(t) == i.parse(plain), "\(t) -> \(String(describing: i.parse(t)))")
}
expect("volume up by 25", [.system(.changeVolume(25))]); expect("lower the volume by twenty", [.system(.changeVolume(-20))])
for t in ["let's see what happens", "I need to go home now", "stop talking about it", "I want a sandwich"] { check(i.parse(t) == nil, "chatter: \(t) -> \(String(describing: i.parse(t)))") }
expect("could you open blorptastic", [.notFound("blorptastic")])
// This Mac
for (m, says) in [(MacSwitch.dark(true), ["dark mode", "turn on dark mode", "switch to dark mode", "make my mac dark mode"]), (.dark(false), ["light mode", "turn off dark mode", "disable dark mode"]), (.dark(nil), ["toggle dark mode"]), (.awake(nil), ["keep my mac awake", "don't go to sleep", "stay awake"]), (.awake(7200), ["keep my mac awake for 2 hours"]), (.rest, ["you can sleep", "stop keeping my mac awake"]),
                  (.emptyTrash, ["empty the trash", "take out the trash"]), (.restart, ["restart", "reboot my mac"]), (.shutDown, ["shut down", "turn off my computer"]), (.logOut, ["log out", "sign me out"]), (.screenSaver, ["screensaver", "start the screen saver"]), (.eject, ["eject", "eject the usb drive"]), (.wifi(false), ["turn off wifi", "wi-fi off"]), (.wifi(true), ["turn on the wi fi"])] as [(MacSwitch, [String])] {
    for s in says { expect(s, [.tool(.ability(.mac(m)))]) }
}
check(MacSwitch.parse("restart the timer") == nil && MacSwitch.parse("turn off") == nil && i.parse("go to sleep") == [.system(.sleep)] && i.parse("turn off") == [.quitSelf], "not a switch")
able(.again(1), "again", "do that again", "repeat that", "one more time"); able(.again(3), "again 3 times", "do that three more times"); able(.song, "what song is this", "what's playing"); able(.clock("tokyo"), "what's the time in tokyo", "time in tokyo")
do {
    var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
    let late = Date(timeIntervalSince1970: 1_798_200_000)
    check(WorldClock.zone("New York")?.identifier == "America/New_York" && WorldClock.zone("delhi")?.identifier == "Asia/Kolkata" && WorldClock.zone("atlantis") == nil, "cities")
    check(WorldClock.answer("tokyo", WorldClock.zone("tokyo")!, now: late, here: c).hasSuffix("in Tokyo, 9 hours ahead of you") && WorldClock.answer("delhi", WorldClock.zone("delhi")!, now: late, here: c).contains("5.5 hours"), WorldClock.answer("tokyo", WorldClock.zone("tokyo")!, now: late, here: c))
}
// What can be said
able(.guide(""), "what can I say", "what can you do", "help me"); able(.guide("windows"), "what can I say about windows", "help with windows")
for e in Guide.all { check(i.parse(e.say) != nil && !(i.parse(e.say) ?? []).contains(.notFound("")), "the guide's own example works: \(e.say)") }
check(Guide.find("").count == 9 && Guide.find("windows").first?.about.contains("windows") == true && Guide.find("zebra").isEmpty && Guide.find("timers").count >= 3, "guide topics")
// Questions
able(.about("Ada Lovelace"), "who was Ada Lovelace", "tell me about Ada Lovelace"); able(.about("black hole"), "what is a black hole"); able(.ask("how tall is mount everest"), "how tall is mount everest"); able(.ask("what is the capital of france"), "what is the capital of france")
for t in ["what is that", "who is he", "what's up", "is it ok"] { check(i.parse(t) == nil, "not a question to look up: \(t) -> \(String(describing: i.parse(t)))") }
// Selected text
func chosen(_ j: SelectionJob, _ says: String...) { for s in says { expect(s, [.tool(.ability(.selection(j)))]) } }
chosen(.read, "read this", "read this to me", "read the selected text out loud", "read it aloud"); chosen(.readClipboard, "read the clipboard"); chosen(.count, "how many words is this", "count the words", "word count"); chosen(.define, "define this", "what does this word mean")
chosen(.translate("french"), "translate this to french", "translate the selection into french"); chosen(.search(""), "search for this", "google this", "look this up"); chosen(.search("youtube"), "search for this on youtube")
chosen(.change(.upper), "make this uppercase", "turn it into capitals"); chosen(.change(.title), "make this title case", "capitalize this"); chosen(.change(.lower), "lowercase this")
check(TextTools.change("the LORD of the rings", .title) == "The Lord of the Rings" && TextTools.change("HELLO. HOW ARE YOU? fine", .sentence) == "Hello. How are you? Fine" && TextTools.count("One two, three") == "3 words and 14 characters", "changing text")
expect("translate good morning to spanish", [.tool(.translate("good morning", "spanish"))])
// Notes and lists
func listed(_ l: ListRequest, _ says: String...) { for s in says { expect(s, [.tool(.ability(.list(l)))]) } }
listed(.add(["Milk"], "shopping"), "add milk to my shopping list", "put milk on the shopping list"); listed(.add(["Milk", "Eggs", "Bread"], "shopping"), "add milk, eggs and bread to my shopping list")
listed(.add(["Buy milk"], "notes"), "note buy milk", "take a note: buy milk", "make a note to buy milk", "write down buy milk", "write a note saying buy milk"); listed(.show("notes"), "my notes", "read my notes"); listed(.all, "show my lists")
listed(.show("shopping"), "what's on my shopping list", "show my shopping list", "read the shopping list"); listed(.remove("Milk", "shopping"), "remove milk from my shopping list", "take milk off my shopping list", "cross milk off the shopping list"); listed(.clear("shopping"), "clear my shopping list"); listed(.clear("notes"), "delete all my notes")
expect("open notes", [.openApp(app("Notes"))]); check(ListRequest.fileName("../x/y") == "---x-y" && ListRequest.parse("list") == nil, "safe names")
// Side by side, thirds and layouts
let both = [AppPlace(app: app("Safari"), place: .left), AppPlace(app: app("Notes"), place: .right)]
able(.place(both), "Safari on the left and Notes on the right", "put Safari on the left, Notes on the right", "Safari and Notes side by side", "put Safari next to Notes", "open Safari and Notes side by side")
able(.place([AppPlace(app: app("Discord"), place: .rightThird)]), "put Discord in the right third", "move Discord to the right third")
for (t, p) in [("left third", WindowPlace.leftThird), ("move the window to the middle third", .middleThird), ("right two thirds", .rightTwoThirds), ("top half", .top), ("make the window smaller", .smaller), ("make this window bigger", .larger), ("left half", .left), ("put this on the left", .left), ("move this window to the right", .right)] { expect(t, [.tool(.window(p))]) }
able(.layout(.save("work")), "save this layout as work", "remember these windows as my work layout"); able(.layout(.restore("work")), "work layout", "restore my work layout", "bring back the layout work"); able(.layout(.forget("work")), "delete the work layout"); able(.layout(.list), "my layouts", "show my layouts")
do {
    let area = CGRect(x: 0, y: 25, width: 1500, height: 900), w = CGRect(x: 100, y: 100, width: 600, height: 400)
    check(WindowPlace.leftThird.frame(for: w, in: [area]) == CGRect(x: 0, y: 25, width: 500, height: 900) && WindowPlace.rightTwoThirds.frame(for: w, in: [area]) == CGRect(x: 500, y: 25, width: 1000, height: 900), "thirds")
    check(WindowPlace.larger.frame(for: w, in: [area]) == CGRect(x: 40, y: 60, width: 720, height: 480) && WindowPlace.larger.frame(for: area, in: [area]) == area, "larger stays on the display")
}
able(.update, "check for updates", "is there a new version", "update yourself", "are you up to date"); check(Version.isNewer("v1.10", than: "1.9") && !Version.isNewer("1.4", than: "1.4") && !Version.isNewer("1.4", than: "1.4.1"), "newer versions")
// The mouse
func mouse(_ m: PointerMove, _ says: String...) { for s in says { expect(s, [.tool(.ability(.pointer(m)))]) } }
mouse(.move(CGVector(dx: -200, dy: 0)), "move the mouse left 200", "move mouse to the left by two hundred pixels", "mouse left 200"); mouse(.move(CGVector(dx: 0, dy: -30)), "move the pointer up a little"); mouse(.move(CGVector(dx: 100, dy: 100)), "move the cursor down and right"); mouse(.drag(CGVector(dx: 300, dy: 0)), "drag right 300", "drag it to the right 300")
mouse(.keepMoving(CGVector(dx: 0, dy: -1)), "start moving the mouse up", "keep moving up"); mouse(.keepScrolling(CGVector(dx: 0, dy: -1)), "keep scrolling", "auto scroll", "scroll down continuously", "start scrolling down"); mouse(.keepScrolling(CGVector(dx: 0, dy: 1)), "keep scrolling up"); mouse(.scroll(CGVector(dx: 0, dy: -1), 3), "scroll down 3 times", "scroll down three times"); mouse(.scroll(CGVector(dx: -1, dy: 0), 1), "scroll right"); mouse(.faster, "faster", "speed up"); mouse(.slower, "slow down")
expect("scroll down", [.system(.scroll(-1))]); expect("scroll up", [.system(.scroll(1))]); able(.halt, "stop", "stop scrolling", "stop moving"); expect("stop the music", [.system(.media(.playPause))]); check(PointerMove.parse("move the mouse left bananas") == nil && PointerMove.keepScrolling(CGVector(dx: 0, dy: -1)).title == "Keep scrolling down" && PointerMove.move(CGVector(dx: 100, dy: -100)).title == "Move the mouse up and right by 100", "mouse words \(PointerMove.move(CGVector(dx: 100, dy: -100)).title)")
// Writing
func writes(_ j: WriteJob, _ says: String...) { for s in says { expect(s, [.tool(.ability(.write(j)))]) } }
writes(.fix, "fix the grammar", "correct the spelling and grammar of this", "proofread this", "fix my typos"); writes(.summarize, "summarize this", "sum up this article", "give me a summary of this", "tldr"); writes(.explain, "explain this", "explain this in simple words")
writes(.rewrite("shorter"), "make this shorter", "rewrite this shorter"); writes(.rewrite("more polite"), "make this more polite", "make it sound more polite"); writes(.rewrite("into bullet points"), "turn this into bullet points"); writes(.rewrite("in other words"), "rephrase this")
writes(.answer("I'll be late"), "reply saying I'll be late", "write a reply to this message saying I'll be late"); writes(.draft("an email to my boss saying I'm sick"), "write an email to my boss saying I'm sick", "draft me an email to my boss saying I'm sick"); writes(.draft("a short poem about rain"), "write a short poem about rain")
able(.type("hello there"), "write hello there"); check(Ability.isYes("yes please") == true && Ability.isYes("No thanks.") == false && Ability.isYes("yes minister") == nil, "yes and no")
// Guesses
check(Brain.fits("weather in Berlin", "should I take a coat to Berlin") && Brain.fits("brightness down", "my eyes hurt") && Brain.fits("add bread and butter to my shopping list", "we need bread and butter"), "good guesses")
for (g, s) in [("add milk to my shopping list", "I'm hungry"), ("weather in PARIS", "how tall is the tower"), ("open WEBSITE", "get the browser"), ("NONE", "nice film"), ("", "x")] { check(!Brain.fits(g, s), "a bad guess: \(g)") }
for t in ["empty the trash", "restart", "close everything", "terminal ls", "clear my shopping list", "open blorptastic"] { check(!Brain.isSafe(i.parse(t) ?? []), "never offered: \(t)") }
check(Brain.isSafe(i.parse("volume 30")!), "offered")
// The calendar
able(.calendar(.join), "join my meeting", "join the next meeting", "join my zoom call"); able(.calendar(.next), "when is my next meeting", "what's my next event"); able(.calendar(.day(1)), "what's on my calendar tomorrow", "events tomorrow", "am I free tomorrow", "do I have anything tomorrow", "what's my schedule for tomorrow"); able(.calendar(.day(0)), "do I have any meetings today")
do {
    let c = Calendar(identifier: .gregorian);
    let now = c.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 10))! // a Saturday
    func at(_ d: Int, _ h: Int, _ m: Int = 0, month: Int = 12, year: Int = 2026) -> Date { c.date(from: DateComponents(year: year, month: month, day: d, hour: h, minute: m))! }
    for (say, title, date, hasTime, seconds) in [("schedule lunch with Sam on Friday at 1", "Lunch with Sam", at(1, 13, month: 1, year: 2027), true, 3600.0), ("add lunch with Sam to my calendar on friday at 1pm", "Lunch with Sam", at(1, 13, month: 1, year: 2027), true, 3600), ("add lunch with Sam to my calendar friday at 1pm", "Lunch with Sam", at(1, 13, month: 1, year: 2027), true, 3600),
                                                 ("schedule a meeting with Ana tomorrow at 3 for 30 minutes", "Meeting with Ana", at(27, 15), true, 1800), ("create an event dentist on monday at 10 am", "Dentist", at(28, 10), true, 3600), ("book a team call tomorrow from 3 to 4:30 pm", "Team call", at(27, 15), true, 5400), ("add an event called Mum's birthday on 3 January", "Mum's birthday", at(3, 0, month: 1, year: 2027), false, 3600)] {
        let got = CalendarJob.parse(say, now: now, calendar: c)
        check(got == .add(Reminder(title: title, date: date, hasTime: hasTime), seconds), "\(say) -> \(String(describing: got))")
    }
    check(CalendarJob.parse("schedule a meeting with Ana", now: now, calendar: c) == nil && CalendarJob.parse("my schedule for friday", now: now, calendar: c) == .day(6) && CalendarJob.parse("am I free on saturday", now: now, calendar: c) == .day(0) && CalendarJob.parse("am i free next saturday", now: now, calendar: c) == .day(7), "days")
}
able(.findOnPage("pizza"), "find pizza on this page", "search this page for pizza"); check(i.parse("make a list called events") != nil && i.parse("add milk to my shopping list")?.first == .tool(.ability(.list(.add(["Milk"], "shopping")))), "lists stay lists \(String(describing: i.parse("add milk to my shopping list")))")
able(.checkup, "check permissions", "is everything working", "why can't you click", "are you working"); check(i.parse("fix my typos") == [.tool(.ability(.write(.fix)))], "not a checkup")
// Later, again and again
func late(_ c: String, _ n: Double, _ says: String...) { for s in says { expect(s, [.tool(.ability(.later(.add(c, n))))]) } }
late("go to sleep", 1800, "go to sleep in 30 minutes", "in half an hour go to sleep"); late("mute", 600, "mute in 10 minutes", "in 10 minutes, mute", "mute after 10 minutes"); late("dark mode", 3600, "dark mode in an hour"); able(.later(.list), "what's planned"); able(.later(.cancel("")), "cancel what's planned", "cancel everything planned"); able(.wait(2), "wait 2 seconds")
check(i.parse("timer in 10 minutes").map { !$0.contains { if case .tool(.ability(.later)) = $0 { return true }; return false } } ?? true && LaterJob.parse("restart in 10 minutes", i) == nil && LaterJob.parse("type hello in 10 minutes", i) == nil && LaterJob.parse("empty the trash in 5 minutes", i) == nil && LaterJob.parse("chat in 10 minutes", i) == nil, "only what can run by itself")
expect("next song 3 times", Array(repeating: i.parse("next song")![0], count: 3)); expect("new tab twice", Array(repeating: i.parse("new tab")![0], count: 2)); check(i.parse("restart 3 times") == nil || i.parse("restart 3 times")!.count < 2, "not that twice")
late("open notes and mute", 600, "in 10 minutes open notes and mute"); check(LaterJob.parse("log out in 10 minutes", i) == nil && LaterJob.parse("close everything in 10 minutes", i) == nil, "nothing that asks first")
expect("mute, wait 2 seconds and unmute", [.system(.mute(true)), .tool(.ability(.wait(2))), .system(.mute(false))])
check(OverlayAnswer.parse("drag 3 to 14") == .drag(3, 14) && OverlayAnswer.parse("move twelve onto five") == .drag(12, 5) && OverlayAnswer.parse("drag 3 to 3") == nil && OverlayAnswer.parse("click 12") == .pick(12, .left), "dragging between numbers")
// The Mac's state, codes and passwords
able(.check(.storage), "how much storage is left", "how much space do I have left", "storage", "how much disk space is left on my mac", "check my storage"); able(.check(.busy(memory: false)), "what's using my cpu", "why is my mac so slow", "what is slowing down my mac", "top apps", "why is my fan so loud"); able(.check(.busy(memory: true)), "what's using all my memory", "which app is using the most ram", "top apps by memory")
able(.check(.address), "what's my ip address", "my ip"); able(.check(.uptime), "how long has my mac been on", "uptime")
able(.code(.scan), "scan the qr code", "scan this qr code", "read the qr code on my screen"); able(.code(.make("example.com")), "make a qr code for example.com", "qr code for example.com"); able(.code(.make("")), "make a qr code", "make a qr code for what I copied", "qr code")
able(.password(20), "make a strong password", "generate a password", "give me a new password"); able(.password(32), "make a password with 32 characters"); check(Password.parse("password") == nil && Password.parse("make a password with 3 characters") == nil && Password.parse("password for netflix") == nil, "not a new password")
for n in [8, 20, 100] { let p = Password.make(n); check(p.count == n && p != Password.make(n) && p.contains(where: \.isNumber) && p.contains(where: \.isUppercase) && p.contains(where: \.isLowercase) && p.contains { !$0.isLetter && !$0.isNumber } && !p.contains { "0O1lI".contains($0) }, "password \(n)") }
do {
    let ps = " %CPU    RSS COMM\n 12.5 2048000 Safari\n  3.0  100 mds\n 40.0 500000 Discord Helper (Renderer)\n  5.0 1800000 Discord\n  0.0 10 idle"
    check(CheckJob.heaviest(ps, memory: false).map(\.name) == ["Discord", "Safari", "mds"] && CheckJob.heaviest(ps, memory: true).map(\.name) == ["Discord", "Safari"] && CheckJob.heaviest("", memory: true).isEmpty, "the heaviest")
}
check(CodeJob.content("example.com/a") == "https://example.com/a" && CodeJob.content("hello there") == "hello there" && CodeJob.content("https://x.org") == "https://x.org", "what goes in a code")
check(CodeJob.link("https://example.com@evil.test/login")?.host == "evil.test" && CodeJob.link("javascript:alert(1)") == nil && CodeJob.link("file:///etc/passwd") == nil && CodeJob.link("hello") == nil, "what a code may open")
// Sound, people and everything else
able(.sound(.use("headphones", input: false)), "switch to my headphones", "use the headphones", "play the sound through my headphones"); able(.sound(.use("airpods", input: false)), "switch the sound to airpods", "connect to my airpods", "use my airpods"); able(.sound(.use("macbook speakers", input: false)), "switch to the macbook speakers"); able(.sound(.list), "sound outputs", "what speakers do I have"); able(.sound(.use("webcam", input: true)), "use the webcam microphone", "switch the microphone to webcam")
expect("set the volume to 40", [.system(.setVolume(40))]); expect("switch to notes", i.parse("open notes")!)
do {
    typealias D = SoundJob.Device
    let all = [D(name: "LG UltraFine Display Audio"), D(name: "MacBook Pro Speakers", builtIn: true), D(name: "Anna\u{2019}s AirPods Pro", bluetooth: true), D(name: "JBL Flip", bluetooth: true)]
    for (w, n) in [("headphones", 2), ("airpods", 2), ("speakers", 1), ("macbook speakers", 1), ("jbl", 3), ("bluetooth speaker", 2), ("monitor", 0), ("lg", 0)] { check(SoundJob.match(w, all) == n, "\(w) -> \(String(describing: SoundJob.match(w, all)))") }
    check(SoundJob.match("sonos", all) == nil && SoundJob.match("headphones", [all[1]]) == nil, "not connected")
}
able(.people(.reach(.text, "Anna I'm running late")), "text Anna I'm running late", "send a message to Anna I'm running late"); able(.people(.reach(.email, "Anna about lunch")), "email Anna about lunch"); able(.people(.reach(.call, "mum")), "call mum", "phone mum"); able(.people(.reach(.video, "Anna")), "facetime Anna", "video call Anna"); able(.people(.reach(.text, "Anna saying I'm late")), "send Anna a message saying I'm late")
for t in ["call it a day", "text size", "message this", "mail", "send me an email", "email this", "call me later"] { check(PeopleJob.parse(t) == nil, "nobody: \(t)") }
check(PeopleJob.cuts("Anna Maria that I'm late").contains { $0.name == "Anna Maria" && $0.message == "I'm late" } && PeopleJob.cuts("Anna saying hi")[2] == ("Anna", "hi"), "names and messages")
check(PeopleJob.link(.text, "+1 (555) 010-9999", "hi & bye?")?.absoluteString == "sms:+15550109999&body=Hi%20%26%20bye%3F" && PeopleJob.link(.email, "a@b.co?bcc=x@y.z", "about lunch & more")?.absoluteString == "mailto:a@b.co%3Fbcc%3Dx@y.z?subject=Lunch%20%26%20more" && PeopleJob.link(.call, "12", "") == nil, "links hold only what was said")
let keeps = i.parse("open notes")!.compactMap { a -> AppEntry? in if case .openApp(let e) = a { return e }; return nil }
able(.others(keeps, closing: true), "close everything except notes", "quit all apps except notes", "close all the other apps except notes"); able(.others(keeps + i.parse("open safari")!.compactMap { a -> AppEntry? in if case .openApp(let e) = a { return e }; return nil }, closing: true), "close everything but notes and safari"); able(.others([], closing: false), "hide everything else", "hide the other apps"); able(.others([], closing: true), "close everything except this")
check(!(i.parse("close everything except blorptastic") ?? []).contains { if case .tool(.ability(.others)) = $0 { return true }; return $0 == .closeAll }, "never closes the one it didn't know")
expect("open youtube and search for cats", [.showVideos("cats")]); web("open wikipedia and look up tents", "wikipedia.org", "=tents")
// Everyday sentences that once meant nothing
able(.reminders(.list), "what are my reminders", "show me my reminders", "what do I have to do today"); able(.reminders(.done("call mum")), "mark call mum as done", "tick off the reminder to call mum"); able(.sayAgain, "say that again", "what did you say")
func sky(_ s: String, _ f: (WeatherQuestion) -> Bool) { if case .tool(.ability(.weather(let q)))? = i.parse(s)?.first { check(f(q), "\(s) -> \(q)") } else { check(false, "\(s) -> \(String(describing: i.parse(s)))") } }
sky("when is sunset") { $0.kind == .sun && $0.city == nil }; sky("what time does the sun rise tomorrow in Oslo") { $0.kind == .sun && $0.day == 1 && $0.city == "Oslo" }; sky("when does it get dark") { $0.kind == .sun }; sky("weather on Friday") { $0.weekday == 6 && $0.kind == .general }; sky("will it rain on Sunday in Paris") { $0.weekday == 1 && $0.kind == .rain && $0.city == "Paris" }
expect("max brightness", Array(repeating: .system(.brightness(true)), count: 16)); expect("random number", [.tool(.chance(.number(1, 100)))]); expect("find a file called budget", [.findFiles("budget")]); expect("where is my budget file", [.findFiles("budget")])
check(i.parse("open notes safari and mail")?.count == 3 || i.parse("open notes safari")?.count == 2, "no commas: \(String(describing: i.parse("open notes safari")))"); check(i.parse("close notes blorptastic").map { $0.allSatisfy { if case .notFound = $0 { return true }; return false } } ?? true, "all or none")
// Watching, emoji and pasting
able(.watch(.battery(80, rising: nil)), "tell me when the battery is at 80", "tell me when my battery reaches 80 percent", "notify me when my battery hits eighty percent"); able(.watch(.battery(100, rising: true)), "tell me when my battery is full", "let me know when the mac is fully charged"); able(.watch(.battery(20, rising: false)), "warn me when the battery is low"); able(.watch(.battery(30, rising: false)), "warn me when the battery is below 30", "tell me when the battery drops to 30 percent")
able(.watch(.download), "tell me when my download is finished", "let me know when the download is done"); able(.watch(.stop), "stop watching"); able(.watch(.list), "what are you watching")
check(WatchJob.reached(100, rising: true, now: 99) && !WatchJob.reached(80, rising: true, now: 79) && WatchJob.reached(20, rising: false, now: 19) && !WatchJob.reached(20, rising: false, now: 21), "reached")
check(WatchJob.unfinished(["a.pdf", "b.zip.crdownload", "c.download", "d.PART"]) == ["b.zip.crdownload", "c.download", "d.PART"], "still coming in")
able(.type("\u{2764}\u{FE0F}"), "heart emoji", "insert a red heart emoji"); able(.type("\u{1F44D}"), "thumbs up emoji", "type a thumbs up emoji"); able(.type("\u{1F419}"), "octopus emoji"); check(SpokenEmoji.parse("blorp emoji") == nil && SpokenEmoji.parse("open the emoji") == nil, "no such emoji")
check(Dictation.tidy("See you soon, heart emoji and I like it thumbs up emoji.") == "See you soon, \u{2764}\u{FE0F} and I like it \u{1F44D}" , "emoji in dictation: \(Dictation.tidy("See you soon, heart emoji and I like it thumbs up emoji."))"); check(Dictation.tidy("I sent an emoji") == "I sent an emoji", "just the word")
able(.paste(.plain), "paste as plain text", "paste without formatting", "paste it without formatting"); able(.paste(.older(2)), "paste the second last thing", "paste the one before that", "paste the previous one"); able(.paste(.older(3)), "paste the third to last thing")
do {
    // Before this was fixed the second one took more than a minute. Shared test machines are slow, so the limits are wide and the times are printed.
    func time(_ s: String) -> Double { let began = Date(); _ = i.suggestions(s); return Date().timeIntervalSince(began) }
    _ = time("open notes and mute")
    let usual = time("open safari and turn it up"), story = time("I went to the shop and bought milk and eggs and bread, and then we walked home and cooked and ate and slept and dreamed")
    let list = time("open a, b, c, d, e, f, g, h, i, j, k, l")
    print(String(format: "times: usual %.3f, story %.3f, list %.3f", usual, story, list))
    check(usual < 1 && story < 10 && list < 15, "long sentences don't freeze it")
}
func filed(_ j: FinderJob, _ says: String...) { for s in says { expect(s, [.tool(.ability(.file(j)))]) } }
check(!CommandHistory.keeps(i.parse("text Anna I'm late")!) && CommandHistory.keeps(i.parse("open notes")!), "messages to people stay out of the history")
// Taking it back
able(.takeBack, "undo what you did", "that's not what I meant", "undo the last command", "put things back how they were", "wrong"); expect("undo that", i.parse("undo")!); able(.privateWindow, "open a private window", "open an incognito window", "new incognito tab")
do {
    let at = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 4, hour: 14, minute: 30))!
    func until(_ s: String) -> String? { if case .copy(let t, _)? = i.toolAction(s, now: at) { return t }; return nil }
    check(until("how long until 5 pm") == "2 hours and 30 minutes" && until("how long until 3") == "30 minutes" && until("how long until midnight") == "9 hours and 30 minutes" && until("how long until 9 am") == "18 hours and 30 minutes", "how long until: \(until("how long until 5 pm") ?? "-"), \(until("how long until 3") ?? "-"), \(until("how long until midnight") ?? "-")")
}
able(.sounds(true), "sounds on", "beep when you hear me"); able(.sounds(false), "sounds off", "turn off sounds"); check(try! JSONDecoder().decode(Settings.self, from: Data("{}".utf8)).sounds == false, "silent until asked")
// What the readme promises
if let readme = try? String(contentsOfFile: "README.md", encoding: .utf8), let a = readme.range(of: "<!-- commands -->"), let b = readme.range(of: "<!-- /commands -->") {
    var count = 0
    for row in readme[a.upperBound..<b.lowerBound].split(separator: "\n") where row.hasPrefix("| `") {
        for (n, part) in row.components(separatedBy: " | ")[0].components(separatedBy: "`").enumerated() where n % 2 == 1 {
            // That one is there to show how it asks where to look.
            if part == "fluffy cats" { continue }
            count += 1
            let a = i.parse(part)
            // Mail and Calendar aren't in this pretend list of apps, but the sentence has to be understood.
            check(a != nil, "in the readme: \(part)")
        }
    }
    check(count > 200, "read \(count) examples")
} else { check(false, "the readme") }
// The lesson
able(.lesson(.start), "start the lesson", "teach me", "give me a tutorial", "practice"); able(.lesson(.skip), "skip this step"); able(.lesson(.stop), "stop the lesson")
do {
    var l = Lesson()
    check(l.ran([.tool(.tellTime)]) == nil && l.do(.skip) == nil && l.do(.stop) == nil, "no lesson yet")
    check(l.do(.start)?.contains(Lesson.steps[0].say) == true, "the lesson starts")
    check(l.ran([.tool(.battery)]) == nil && l.at == 0, "something else leaves the lesson where it is")
    for (n, s) in Lesson.steps.enumerated() {
        let a = i.parse(s.say == "open Calculator" ? "open Notes" : s.say) ?? []
        let line = l.ran(a)
        check(n + 1 < Lesson.steps.count ? line?.contains(Lesson.steps[n + 1].say) == true : line == Lesson.end && l.at == nil, "step \(n): \(s.say) \(a)")
    }
}
able(.guideIn(""), "what can I say here", "what can I say in this app", "show commands", "what can I say right now"); able(.guideIn("Safari"), "what can I say in Safari"); able(.guide("windows"), "what can I say about windows")
for app in ["Safari", "Finder", "Music", "Notes", "Xcode"] { for s in Guide.here(app) { check(i.parse(s) != nil, "\(app): \(s)") } }
// More everyday sentences
for (a, b) in [("open safari again", "open safari"), ("put this window on the other screen", "next display"), ("make this full screen", "full screen"), ("clear my desktop", "show desktop"), ("minimize all windows", "show desktop"), ("turn it all the way down", "volume 0"),
               ("turn wifi back on", "wifi on"), ("don't disturb me for an hour", "do not disturb"), ("time me", "start the stopwatch"), ("wake me in twenty minutes", "timer 20 minutes"), ("is my mac charging", "battery"), ("new paragraph", "press return twice"),
               ("weather this weekend", "weather on Saturday"), ("what do I need to buy", "what's on my shopping list"), ("what's my shopping list", "what's on my shopping list"), ("don't forget to call mum", "remind me to call mum"), ("remember to call mum tomorrow at 5", "remind me to call mum tomorrow at 5"), ("where is the nearest pharmacy", "search google maps for pharmacy near me"), ("restaurants near me", "search google maps for restaurants near me"), ("read the screen", "read this page")] {
    let want = i.parse(b)
    check(want != nil && i.parse(a) == want, "\(a) -> \(String(describing: i.parse(a)))")
}
check(i.parse("again") == [.tool(.ability(.again(1)))], "again is still again")
expect("a tip of 20% on 50", i.parse("20% of 50")!); expect("get me to youtube", i.parse("open youtube")!); expect("find me the file called budget", [.findFiles("budget")])
check(i.parse("lily can you please open notes for me") == i.parse("open notes"), "polite after the name")
expect("find me a recipe for pancakes", i.parse("search a recipe for pancakes")!); expect("split 90 between 4", i.parse("90 / 4")!); expect("what's 15 percent tip on 80 dollars", i.parse("15% of 80")!); 
expect("make it brighter", [.system(.brightness(true))]); expect("synonyms for happy", [.tool(.define("happy"))])
able(.press(.command("2"), 1, "Tab 2"), "switch to the second tab", "go to tab 2", "tab two"); able(.press(.command("9"), 1, "Last tab"), "go to the last tab")
do {
    let at = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 4))!
    if case .copy(let t, _)? = i.toolAction("what day is christmas", now: at) { check(t == "Friday, 25 December 2026", t) } else { check(false, "what day is Christmas") }
}
// Listening on, and names
able(.stay, "keep listening", "stay with me", "listen to me", "hands free mode"); able(.newName("Jasmine"), "call yourself Jasmine", "your name is Jasmine", "change your name to jasmine", "answer to Jasmine too")
check(Ability.endsStaying("that's all") && Ability.endsStaying("Stop listening.") && Ability.endsStaying("okay I'm done, thanks".replacingOccurrences(of: ",", with: "")) && !Ability.endsStaying("stop the music") && !Ability.endsStaying("that's not what I meant"), "ends it")
if case .tool(.ability(.newName))? = i.parse("your name is a b")?.first { check(false, "too short for a name") }
// Tidying lines, and more precise editing
for (j, s) in [(LineJob.sort, ["sort these lines", "alphabetize this list"]), (.unique, ["remove duplicate lines", "remove the duplicates"]), (.number, ["number these lines"]), (.bullets, ["make this a list", "turn these lines into a list"]), (.join, ["join these lines"]), (.trim, ["remove empty lines", "trim this"]),
               (.quotes, ["put this in quotes"]), (.brackets, ["wrap this in brackets"]), (.sum, ["add up these numbers", "what's the total of these numbers"]), (.backwards, ["reverse these lines"])] { for t in s { able(.lines(j), t) } }
check(LineJob.sort.change("b10\na\nb9\n") == "a\nb9\nb10\n" && LineJob.unique.change("a\nb\na") == "a\nb" && LineJob.number.change("- x\n\ny") == "1. x\n\n2. y" && LineJob.bullets.change("1. x\ny") == "\u{2022} x\n\u{2022} y", "lines")
check(LineJob.join.change("a \n b\n\nc") == "a b c" && LineJob.trim.change("  a   b\n\nc ") == "  a b\nc" && LineJob.quotes.change(" hi ") == " \"hi\" " && LineJob.sort.change("one") == nil, "lines 2")
check(LineJob.total("Rent $1,250.50\nfood -50\nv2 a3 7")?.sum == 1207.5 && LineJob.total("none") == nil, "total \(String(describing: LineJob.total("Rent $1,250.50\nfood -50\nv2 a3 7")))")
able(.type("helloWorld"), "camel case hello world"); able(.type("hello_big_world"), "snake case hello big world"); able(.type("HELLO WORLD"), "all caps hello world"); able(.type("MAX_SIZE"), "constant case max size")
func edits(_ j: EditJob, _ says: String...) { for s in says { able(.edit(j), s) } }
edits(.insert("very", near: "good", before: true), "insert very before good", "add the word very before good"); edits(.insert(",", near: "hello", before: false), "put a comma after hello", "add a comma after the word hello")
edits(.span("hello", "goodbye", removes: false), "select from hello to goodbye"); edits(.span("hello", nil, removes: true), "delete from hello to the end"); edits(.sentence(last: true, removes: true), "delete the last sentence"); edits(.recase("hello", .title), "capitalize hello", "capitalize the word hello"); edits(.recase("hello", .upper), "uppercase the word hello")
do {
    let t = "Good dogs run. The dog is good, and naps. Bye"
    func after(_ j: EditJob, _ c: Int) -> String? { TextFinder.plan(j, in: t, cursor: c).map { p in p.new.map { (t as NSString).replacingCharacters(in: p.range, with: $0) } ?? (t as NSString).substring(with: p.range) } }
    check(after(.insert("very", near: "good", before: true), 45) == "Good dogs run. The dog is very good, and naps. Bye", after(.insert("very", near: "good", before: true), 45) ?? "-")
    check(after(.insert("!", near: "Bye", before: false), 45) == t + "!" && after(.recase("dog", .title), 45) == "Good dogs run. The Dog is good, and naps. Bye", "inserting")
    check(after(.span("dog", "naps", removes: false), 45) == "dog is good, and naps" && after(.span("The", nil, removes: true), 45) == "Good dogs run. " && after(.span("naps", "dog", removes: true), 45) == nil, "spans \(after(.span("dog", "naps", removes: false), 45) ?? "-")")
    check(after(.sentence(last: true, removes: true), 41) == "Good dogs run. Bye" && after(.sentence(last: false, removes: false), 3) == "Good dogs run.", "sentences \(after(.sentence(last: true, removes: true), 41) ?? "-")")
}
// Remembering
func keeps(_ j: KeepJob, _ says: String...) { for s in says { able(.keep(j), s) } }
keeps(.fact("my parking spot is 42"), "remember that my parking spot is 42", "remember my parking spot is 42"); keeps(.fact("I parked on level 3"), "remember I parked on level 3"); keeps(.recall("my parking spot"), "what's my parking spot"); keeps(.recall("I park"), "where did I park"); keeps(.facts, "what did I ask you to remember")
keeps(.forget("my parking spot"), "forget my parking spot"); keeps(.page("recipes"), "save this page as recipes", "remember this site as recipes"); keeps(.page(""), "add this site to my websites"); keeps(.snippet("address"), "save this as a snippet called address")
check(Facts.find("I park", in: ["my shoe size is 42", "I parked on level 3"]) == ["I parked on level 3"] && Facts.find("my parking spot", in: ["my parking spot is 7", "my parking spot is 42"]).first == "my parking spot is 42" && Facts.find("my dog", in: ["my cat is Tom"]).isEmpty, "finding facts")
check(Facts.turned("I parked my car near me.") == "you parked your car near you.", Facts.turned("I parked my car near me."))
check(KeepJob.isSecret("my wifi password is x") && KeepJob.isSecret("my PIN is 1234") && !KeepJob.isSecret("my shopping is done") && !KeepJob.isSecret("I like pink pins"[...].description.replacingOccurrences(of: "pins", with: "socks")), "secrets")
able(.calendar(.next), "when is my next meeting"); check(i.parse("remember to buy milk").map { !String(describing: $0).contains("fact") } ?? true, "remember to is not a fact"); check(!CommandHistory.keeps(i.parse("remember that my parking spot is 42")!), "facts stay out of the history")
do {
    var j = i; j.settings.snippets = [Snippet(keyword: "address", text: "12 Main Street")]
    check(j.parse("type my address") == [.tool(.ability(.type("12 Main Street")))] && j.parse("type address book") == [.tool(.ability(.type("address book")))], "typing a snippet \(String(describing: j.parse("type my address")))")
}
able(.holdToTalk(true), "push to talk on", "turn on hold to talk"); able(.holdToTalk(false), "turn off push to talk")
// Sums in words
do {
    let at = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 4, hour: 14, minute: 30))!
    for (q, a) in [("half of 250", "125"), ("double 45", "90"), ("a third of 90", "30"), ("what's 3 dozen", "36"), ("20 percent off 80", "64"), ("80 plus 20 percent", "96"), ("what percent is 20 of 80", "25%"), ("20 is what percent of 80", "25%"), ("percent change from 80 to 100", "+25%"),
                   ("average of 4, 8 and 15", "9"), ("median of 9 1 5", "5"), ("largest of 3, 12 and 7", "12"), ("12 factorial", "479,001,600"), ("roman numerals for 2026", "MMXXVI"), ("MCMXCIX in numbers", "1999"), ("binary of 42", "101010"), ("255 in hex", "0xFF"), ("hex ff in decimal", "255"),
                   ("what time will it be in 3 hours", "5:30 PM"), ("what's the date in 6 weeks", "Wednesday, 15 April 2026"), ("what date was it 100 days ago", "Monday, 24 November 2025"), ("how many days in february", "28 days"), ("is it a leap year", "No, 2026 isn't a leap year"), ("how old is someone born on 3 May 1990", "35 years"), ("3 days from now", "Saturday, 7 March 2026")] {
        let got = Answers.answer(q, now: at)
        check(got == a, "\(q) = \(got ?? "nothing")")
        check(i.parse(q)?.contains { if case .tool(.copy) = $0 { return true }; return false } == true, "\(q) is answered: \(String(describing: i.parse(q)))")
    }
    for q in ["half of my songs", "open 3 dozen", "double click", "sum of us", "date night", "time"] { check(Sums.answer(q, now: at) == nil, "not a sum: \(q)") }
}
// Again and again
func laters(_ j: LaterJob, _ says: String...) { for s in says { able(.later(j), s) } }
laters(.every(1200, command: "", says: "Look away"), "every 20 minutes remind me to look away", "remind me to look away every 20 minutes"); laters(.every(3600, command: "", says: "Drink water"), "every hour say drink water", "remind me to drink water every hour"); laters(.every(600, command: "next song", says: ""), "every 10 minutes next song")
laters(.every(1200, command: "", says: LaterJob.eyes), "eye breaks"); laters(.stop(""), "stop reminding me", "stop the breaks"); laters(.stop("drink water"), "stop reminding me to drink water")
check(i.parse("every 10 minutes empty the trash").map { !String(describing: $0).contains("every(") } ?? true, "nothing that asks repeats"); check(i.parse("every 5 seconds next song").map { !String(describing: $0).contains("every(") } ?? true, "not that often"); check(i.parse("click in the middle 5 times every 0.5 seconds").map { !String(describing: $0).contains("every(") } ?? false, "clicks keep their own timing")
able(.speech(.faster), "speak faster", "talk a bit faster"); able(.speech(.slower), "speak slower", "speak more slowly"); able(.speech(.next), "change your voice", "use a different voice"); able(.speech(.named("Samantha")), "change your voice to Samantha", "use the Samantha voice")
able(.time(.track(true)), "keep track of my time", "track my screen time"); able(.time(.track(false)), "stop tracking my time"); able(.time(.app("safari", .today)), "how much time did I spend in safari", "how long was I in safari today"); able(.time(.app("notes", .week)), "how much time have I spent in notes this week"); able(.time(.top(.today)), "which apps did I use today", "what did I do today", "how long have I been working"); able(.time(.top(.yesterday)), "what did I do yesterday")
do {
    var t = AppTimes(); let now = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 4, hour: 12))!
    t.add("Safari", 3600, at: now); t.add("Notes", 5400, at: now); t.add("Safari", 7200, at: now.addingTimeInterval(-86400)); t.add("Old", 60, at: now.addingTimeInterval(-86400 * 8))
    check(t.total(.today, now: now).map(\.app) == ["Notes", "Safari"] && t.total(.week, now: now).first?.seconds == 10800 && t.total(.week, now: now).count == 2, "app time")
    for n in 0..<30 { t.add("x", 1, at: now.addingTimeInterval(86400 * Double(n))) }
    check(t.days.count == AppTimes.kept && AppTimes.words(5400) == "1 hour 30 minutes", "two weeks are kept")
}
// Videos
func video(_ j: VideoJob, _ says: String...) { for s in says { able(.video(j), s) } }
video(.skip(30), "skip ahead 30 seconds", "skip 30 seconds", "fast forward thirty seconds", "jump forward 30 seconds in the video"); video(.skip(60), "fast forward a minute"); video(.skip(-10), "go back 10 seconds", "rewind 10 seconds", "rewind", "skip back"); video(.skip(10), "skip forward")
video(.start, "restart the video", "play the song from the beginning"); video(.part(50), "jump to the middle of the video"); video(.part(30), "go to 30 percent of the video"); video(.fullScreen, "make the video full screen", "full screen the video"); video(.captions, "turn on captions", "subtitles on", "hide the subtitles")
video(.mute, "mute the video"); video(.faster, "play faster", "speed up the video"); video(.slower, "slow the video down"); video(.speed(2), "play at double speed", "play the video at 2x speed"); video(.speed(1.5), "watch it at 1.5x"); video(.speed(1), "play it at normal speed")
expect("next video", [.system(.media(.next))]); expect("skip this song", [.system(.media(.next))])
for s in ["go back", "skip", "play faster by manafest", "slow down", "go home"] { check(i.parse(s).map { !String(describing: $0).contains(".video") } ?? true, "not a video: \(s)") }
check(VideoJob.skip(25).keys(.youtube) == [.letter("l"), .letter("l"), .right] && VideoJob.skip(-30).keys(.netflix) == [.left, .left, .left] && VideoJob.captions.keys(.netflix) == nil, "video keys")
check(VideoJob.speed(1).keys(.youtube)?.count == 10 && VideoJob.speed(3).keys(.youtube) == nil && VideoJob.part(95).keys(.youtube) == [.letter("9")], "video speed")
check(VideoJob.Site.of(URL(string: "https://www.youtube.com/watch?v=x")!) == .youtube && VideoJob.Site.of(URL(string: "https://www.youtube.com/results?search_query=x")!) == nil && VideoJob.Site.of(URL(string: "https://youtube.com.example.org/watch")!) == nil, "video pages")
// The page in front, and the internet
func link(_ j: LinkJob, _ says: String...) { for s in says { able(.link(j), s) } }
link(.copy, "copy the link", "copy the address of this page", "copy this page's link", "share this page"); link(.send(.text, "mum"), "send this page to mum", "text this page to mum", "send mum this page", "share this link with my mum"); link(.send(.email, "Anna Smith"), "email this page to Anna Smith", "email Anna Smith the link")
link(.translate(""), "translate this page"); link(.translate("spanish"), "translate this page to Spanish"); check(LinkJob.parse("send this page to the printer") == nil && LinkJob.parse("send this page to myself") == nil, "not a person")
check(LinkJob.translator(URL(string: "https://example.org/a?b=1&c=2")!, into: "es")?.absoluteString.contains("u=https://example.org/a?b%3D1%26c%3D2") == true && LinkJob.translator(URL(string: "http://localhost:3000/")!, into: "es") == nil && LinkJob.translator(URL(string: "http://192.168.1.1/")!, into: "es") == nil, "translator: \(String(describing: LinkJob.translator(URL(string: "https://example.org/a?b=1&c=2")!, into: "es")))")
check(PeopleJob.link(.text, "+4512345678", "https://a.org/x?y=1&body=2")?.absoluteString == "sms:+4512345678&body=https%3A%2F%2Fa.org%2Fx%3Fy%3D1%26body%3D2", "a link stays as it is")
able(.check(.speed), "how fast is my internet", "run a speed test", "why is my wifi so slow", "test my internet speed"); able(.check(.online), "is my wifi working", "am I online", "is the internet down")
check(CheckJob.speed(#"{"dl_throughput":94500000,"ul_throughput":8250000,"base_rtt":21.4}"#) == "94 megabits a second down, 8.2 megabits up, 21 ms to answer. Fine for films in 4K" || CheckJob.speed(#"{"dl_throughput":94500000,"ul_throughput":8250000,"base_rtt":21.4}"#) == "95 megabits a second down, 8.2 megabits up, 21 ms to answer. Fine for films in 4K", "speed in words"); check(CheckJob.speed("{}") == nil && CheckJob.speed("") == nil, "no speed")
// Pictures and PDFs
func picture(_ j: PictureJob, _ says: String...) { for s in says { able(.picture(j), s) } }
picture(.convert(.jpg), "convert this to jpg", "convert these pictures to JPEG", "save this image as a jpg", "turn this heic into a jpeg"); picture(.convert(.pdf), "convert this to pdf", "save these files as pdfs"); picture(.convert(.png), "make this picture a png", "change it to png")
picture(.combine, "combine these pdfs", "merge these files into one pdf", "make a pdf from these pictures", "put together these scans"); picture(.percent(50), "make this picture smaller", "make this image half the size", "resize this image", "shrink these photos to 50 percent"); picture(.percent(25), "resize this image to 25%"); picture(.width(1200), "resize this picture to 1200 pixels", "make this image 1200 pixels wide")
picture(.turn(.right), "rotate this picture", "rotate this image right", "turn this photo to the right", "rotate this pdf clockwise"); picture(.turn(.left), "rotate this picture left"); picture(.turn(.around), "turn this picture upside down"); picture(.text, "copy the text from this pdf", "get the text out of this picture", "extract text from this image"); picture(.forgetPlace, "remove the location from this photo", "strip the gps data from these pictures")
for s in ["make this smaller", "make it smaller", "turn it down", "turn this off", "convert this to uppercase", "rotate the screen", "compress this folder", "combine these lines"] { check(i.parse(s).map { !String(describing: $0).contains(".picture") } ?? true, "not a picture: \(s)") }
// Collecting
able(.paste(.several(3)), "paste my last three copies", "paste the last 3 things I copied"); able(.paste(.several(2)), "paste both", "paste the last two things"); able(.paste(.append), "copy this too", "also copy this", "add this to the clipboard"); able(.paste(.look), "what's in my clipboard", "show my clipboard", "what did I copy last")
able(.list(.keep(copied: true, "notes")), "save the clipboard to a note", "add what I copied to my notes"); able(.list(.keep(copied: false, "notes")), "save this to my notes", "add this to my notes"); able(.list(.keep(copied: false, "shopping")), "add this to my shopping list")
able(.list(.find("budget")), "search my notes for budget", "find my notes about budget"); able(.list(.removeLast("notes")), "delete my last note"); able(.list(.removeLast("shopping")), "remove the last thing from my shopping list")
// Tidying, and what is where
filed(.tidy("downloads"), "organize my downloads", "sort my downloads folder", "tidy up my downloads"); filed(.tidy("desktop"), "organise my desktop", "sort the files on my desktop"); filed(.path, "copy the path", "copy the path of this file", "where is this file"); filed(.openWith("preview"), "open this with preview", "open this file in preview")
expect("clean up my desktop", [.system(.hideAll)])
able(.findPointer, "where is my mouse", "I can't see the cursor", "find my cursor", "I lost my pointer")
do {
    let at = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))!
    check(Answers.answer("how many days until easter", now: at)?.hasPrefix("92 days") == true, "easter: \(Answers.answer("how many days until easter", now: at) ?? "")")
    check([2024, 2025, 2026, 2038].map { y in Answers.moving("easter", now: Calendar.current.date(from: DateComponents(year: y, month: 1, day: 2))!, past: false).map { Calendar.current.dateComponents([.month, .day], from: $0) }.map { "\($0.month!)/\($0.day!)" } } == ["3/31", "4/20", "4/5", "4/25"], "easter days")
    check(Answers.moving("thanksgiving", now: at, past: false).map { Calendar.current.component(.day, from: $0) } == 25, "thanksgiving")
    check(Answers.answer("what week is it", now: at) == "Week 52" && i.parse("what week is it").map { String(describing: $0).contains("Week") } == true, "week number")
    check(Answers.answer("time difference between tokyo and london", now: at) == "Tokyo is 9 hours ahead of London" && Answers.answer("how far behind is new york from india", now: at) == "New York is 10 hours 30 minutes behind India" && Answers.answer("time difference between here and nowhere", now: at) == nil, "time difference")
}
// A browser of your choice
do {
    let safari = i.matches("safari", in: i.apps, atLeast: 80).first?.0
    check(safari != nil, "Safari is among the apps")
    if let safari {
        for (s, host) in [("open youtube in safari", "youtube.com"), ("go to wikipedia using safari", "wikipedia.org"), ("search for cats in safari", "google.com")] {
            var ok = false
            if case .tool(.ability(.openIn(let u?, let a)))? = i.parse(s)?.first { ok = u.host?.hasSuffix(host) == true && a == safari }
            check(ok, "\(s): \(String(describing: i.parse(s)))")
        }
        able(.openIn(nil, safari), "open this page in Safari", "open it in safari")
    }
    check(i.parse("open Safari").map { !String(describing: $0).contains("openIn") } == true, "Safari itself")
}
// Free time
able(.calendar(.free(1)), "when am I free tomorrow", "find a free hour tomorrow", "show my free time tomorrow"); able(.calendar(.free(0)), "when am I free today", "when am I available"); able(.calendar(.week(1)), "what's on my calendar next week", "next week's schedule", "show me my meetings next week"); able(.calendar(.week(0)), "what's on this week")
able(.calendar(.find("anna")), "when is my meeting with anna"); able(.calendar(.find("dentist appointment")), "when is my dentist appointment"); able(.calendar(.next), "how long until my next meeting", "when is my next meeting")
do {
    var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
    let now = c.date(from: DateComponents(year: 2026, month: 3, day: 4, hour: 8))!
    func at(_ h: Double) -> Date { c.startOfDay(for: now).addingTimeInterval(h * 3600) }
    check(CalendarJob.parse("am I free at 3 pm tomorrow", now: now, calendar: c) == .freeAt(at(39)), "a moment: \(String(describing: CalendarJob.parse("am I free at 3 pm tomorrow", now: now, calendar: c)))")
    func gaps(_ t: [(Double, Double)]) -> [[Double]] { CalendarJob.gaps(t.map { (at($0.0), at($0.1)) }, from: at(9), to: at(18)).map { [$0.0.timeIntervalSince(at(0)) / 3600, $0.1.timeIntervalSince(at(0)) / 3600] } }
    check(gaps([]) == [[9, 18]] && gaps([(10, 11), (10.5, 12), (12.25, 13)]) == [[9, 10], [13, 18]] && gaps([(8, 19)]).isEmpty && gaps([(17, 20), (8, 9.5)]) == [[9.5, 17]], "gaps")
}
able(.greeting("Hello. What can I do?"), "hello", "hi"); able(.greeting("Yes, I hear you"), "are you listening"); able(.calendar(.free(0)), "am I free right now"); able(.calendar(.day(1)), "what's my schedule like tomorrow")
do {
    let at = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))!
    check(Answers.answer("when is easter", now: at) == "Sunday, 28 March 2027, in 92 days" && Answers.answer("when is Christmas", now: at) == "Saturday, 25 December 2027, in 364 days" && Answers.answer("when is lunch", now: at) == nil, "when is: \(Answers.answer("when is easter", now: at) ?? "")")
}
for s in ["hi fi", "great wall of china", "test my internet speed"] { check(i.parse(s).map { !String(describing: $0).contains("greeting") } ?? true, "not a greeting: \(s)") }
// Teaching with a gap
do {
    let t = Teaching.parse("when I say watch something, search YouTube for something", i)
    check(t?.phrase == "watch {query}" && t?.steps.first?.value.contains("{query}") == true && t?.command.name == "Watch \u{2026}", "a gap: \(String(describing: t))")
    check(Teaching.parse("when I say shop for something, go to amazon.com", i)?.phrase.contains("{query}") != true, "no gap without a use for it")
    let l = Teaching.parse("when I say tell the world something, type something", i)
    check(l?.phrase == "tell the world {query}" && l?.steps.first?.value.contains("{query}") == true && !String(describing: l).contains("qzblank"), "a gap for typing: \(String(describing: l))")
    if let t {
        var mine = i; mine.commands = i.commands + [StoredCommand(file: "gap.json", command: t.command)]
        check(mine.parse("watch cooking videos").map { String(describing: $0).contains("cooking") } == true, "the gap is filled: \(String(describing: mine.parse("watch cooking videos")))")
    }
}
// Your own commands
able(.own(.list), "show my commands", "what commands did I make", "what have I taught you"); able(.own(.rename("study time", "work time")), "rename the command study time to work time"); able(.own(.explain("study time")), "what does the command study time do", "what happens when I say study time"); able(.swap, "swap the windows", "swap these two windows")
do {
    let c = Command(name: "Study time", phrases: ["study time", "let's study"], steps: [Step(kind: .openApp, value: "Notes"), Step(kind: .lily, value: "mute")]), g = Command(name: "Watch \u{2026}", phrases: ["watch {query}"], steps: [Step(kind: .showVideos, value: "{query}")])
    let r = OwnJob.renamed(c, to: "work time"), h = OwnJob.renamed(g, to: "play me")
    check(r.name == "Work time" && r.phrases == ["work time", "let's study"] && h.phrases == ["play me {query}"] && h.name == "Play me \u{2026}", "renaming: \(r) \(h)")
    let all = [StoredCommand(file: "a", command: c), StoredCommand(file: "b", command: g)]
    check(OwnJob.find("watch", all)?.file == "b" && OwnJob.find("Study Time", all)?.file == "a" && OwnJob.find("nothing", all) == nil, "finding a command")
    check(OwnJob.words(c).contains("Notes, then mute"), "explaining: \(OwnJob.words(c))")
}
for (a, b) in [("which windows are open", "windows"), ("switch to the other window", "next window"), ("turn on night shift", "display settings"), ("invert colors", "accessibility settings")] { check(i.parse(a) == i.parse(b) && i.parse(a) != nil, "\(a) is \(b)") }
// Typing and then a key
for s in ["type hello world and press return", "type hello world then hit enter", "write hello world and send it"] { check(i.parse(s)?.count == 2 && i.parse(s)?.first == .tool(.ability(.type("hello world"))) && i.parse(s)?.last == i.parse("press return")?.first, "\(s): \(String(describing: i.parse(s)))") }
check(i.parse("type I went home and pressed return")?.count == 1, "words stay words")
// Sums that go on from the last answer
do {
    let now = Date()
    Sums.last = nil
    check(Answers.answer("add 5 to that", now: now) == nil && Answers.answer("times 3", now: now) == nil, "nothing to go on from")
    Sums.keep("1,200", now: now)
    for (s, a) in [("add 5 to that", 1205.0), ("plus five", 1205), ("minus 200", 1000), ("take 100 from that", 1100), ("times 3", 3600), ("multiply that by two", 2400), ("divide it by 4", 300), ("what's 20 percent of that", 240), ("20 percent off that", 960), ("add 10 percent", 1320), ("double it", 2400), ("half of that", 600), ("and then plus 1", 1201)] {
        check(Answers.answer(s, now: now) == Calculator.show(a), "\(s): \(String(describing: Answers.answer(s, now: now)))")
    }
    check(Answers.answer("divide that by 0", now: now) == nil && Answers.answer("add milk to that", now: now) == nil, "not a sum")
    check(Answers.answer("double it", now: now.addingTimeInterval(700)) == nil, "forgotten after a while")
    Sums.keep("hello", now: now); check(Sums.last?.value == 1200, "words aren't kept")
    Sums.last = nil
}
// Restarting apps, and one beside the app in front
do {
    let safari = i.apps.first { $0.name == "Safari" }!
    able(.relaunch(safari), "restart Safari", "relaunch safari", "quit and reopen safari"); able(.beside(safari), "side by side with safari", "put safari next to this", "put this next to safari")
    check(i.parse("restart my mac") != i.parse("restart safari") && i.parse("restart") != i.parse("restart safari"), "restarting the Mac is something else")
    if let app = i.running.first { check(i.parse("\(app.name) is frozen") == [.forceQuit(app)] && i.parse("\(app.name) isn't responding") == [.forceQuit(app)] && i.parse("\(app.name) is responding") != [.forceQuit(app)], "frozen: \(String(describing: i.parse("\(app.name) is frozen")))") }
    check(i.parse("the lake is frozen")?.contains { if case .forceQuit = $0 { return true }; return false } != true, "a lake isn't an app")
}
for (a, b) in [("my mac is so slow", "why is my mac slow"), ("change my wallpaper", "wallpaper settings")] { check(i.parse(a) == i.parse(b) && i.parse(a) != nil, "\(a) is \(b)") }
// The wind, the air, what to wear, and the moon
func sky(_ k: WeatherQuestion.Kind, city: String? = nil, day: Int = 0, _ all: String...) { for s in all { let w = WeatherQuestion.parse(s); check(w?.kind == k && w?.city == city && w?.day == day && i.parse(s) == [.tool(.ability(.weather(w!)))], "\(s): \(String(describing: w)) \(String(describing: i.parse(s)))") } }
sky(.wind, "is it windy", "how windy is it", "what's the wind speed"); sky(.damp, "how humid is it", "what's the humidity"); sky(.uv, "what's the uv index", "do I need sunscreen"); sky(.air, "how is the air quality", "air quality", "is the air clean"); sky(.wear, "what should I wear today", "do I need a jacket")
sky(.air, city: "Delhi", "air quality in Delhi"); sky(.wear, day: 1, "what should I wear tomorrow"); sky(.wind, day: 1, "will it be windy tomorrow"); sky(.rain, "should I bring an umbrella", "is it going to rain")
check(WeatherQuestion.clothes(-4, rain: 10, windy: false).contains("heavy coat") && WeatherQuestion.clothes(12, rain: 70, windy: false) == "Wear a jacket. Take an umbrella too." && WeatherQuestion.clothes(33, rain: 0, windy: true).hasSuffix("It is windy."), "clothes")
check(WeatherQuestion.breath(51) == "acceptable" && WeatherQuestion.breath(180) == "unhealthy" && WeatherQuestion.from(187) == "south" && WeatherQuestion.from(350) == "north" && WeatherQuestion.burn(1.4).hasPrefix("low"), "words for the air")
do {
    let iso = ISO8601DateFormatter()
    func off(_ after: String, _ full: Bool, _ real: String) -> Double { abs(Moon.next(full: full, after: iso.date(from: after)!).timeIntervalSince(iso.date(from: real)!)) }
    check(off("2026-12-01T00:00:00Z", true, "2026-12-24T01:28:00Z") < 300 && off("2024-04-01T00:00:00Z", false, "2024-04-08T18:21:00Z") < 300 && off("2025-01-01T00:00:00Z", true, "2025-01-13T22:27:00Z") < 300, "full and new moons")
    let d = iso.date(from: "2025-01-03T12:00:00Z")!
    check(Moon.phase(d) == "Waxing crescent" && Moon.phase(d.addingTimeInterval(10 * 86400)) == "Full moon" && Moon.phase(d.addingTimeInterval(22 * 86400)) == "Waning crescent", "phases")
    for s in ["when is the next full moon", "what's the moon phase", "is it a full moon tonight", "when is the new moon"] { check(Answers.answer(s, now: d) != nil, s) }
}
check(i.parse("print this page") == i.parse("print") && i.parse("go to the address bar") != nil && i.parse("mute this tab") == [.tool(.ability(.menu("mute tab")))], "in the browser")
check(i.parse("history") != i.parse("show my history"), "the history menu stays")
// Chance, focus without some apps, and which Mac this is
able(.choice(.pick(["pizza", "pasta"], 1)), "choose between pizza and pasta", "pick for me pizza or pasta"); able(.choice(.pick(["Anna", "Ben", "Carl"], 2)), "pick two from Anna, Ben and Carl"); able(.choice(.pick(["Anna", "Ben", "Carl"], 1)), "pick a random name from Anna, Ben and Carl")
able(.choice(.roll(2, 6)), "roll two dice"); able(.choice(.roll(1, 20)), "roll a d20", "roll a 20 sided die"); able(.choice(.joke), "tell me a joke", "make me laugh"); able(.choice(.shuffle(["Anna", "Ben", "Carl"])), "shuffle Anna, Ben, Carl")
check(i.parse("roll a die") == [.tool(.chance(.dice))] && i.parse("pick a number between 1 and 10") == [.tool(.chance(.number(1, 10)))], "one die and numbers as before")
for _ in 0..<50 { let p = ChoiceJob.pick(["a", "b", "c"], 2).answer(); check(["a and b", "b and a", "a and c", "c and a", "b and c", "c and b"].contains(p), "picked \(p)") }
do {
    let safari = i.apps.first { $0.name == "Safari" }!, notes = i.apps.first { $0.name == "Notes" }!
    able(.focusWithout([safari], 1500), "focus without safari", "focus for 25 minutes without safari"); able(.focusWithout([safari, notes], 3600), "focus for an hour without safari and notes", "block safari and notes for an hour"); able(.focusLeft, "how much focus time is left")
    check(i.parse("start a pomodoro") == [.tool(.focus(1500))] && i.parse("focus for 30 minutes") == [.tool(.focus(1800))] && i.parse("take a break") == i.parse("set a 5 minute break timer"), "focus as before")
}
able(.check(.system), "which macos do I have", "what version of macos am I on"); able(.check(.model), "which mac is this", "how much memory do I have"); able(.check(.screen), "what's my screen resolution"); able(.check(.name), "what's my mac's name", "what is this mac called")
check(i.parse("set volume to 30 and brightness up")?.count == 2 && i.parse("turn off wifi and bluetooth")?.count == 2, "the verb said once: \(String(describing: i.parse("turn off wifi and bluetooth")))")
// Sharing files, and the last screenshot
do {
    func filed2(_ j: FinderJob, _ all: String...) { for s in all { check(FinderJob.parse(s) == j, "\(s): \(String(describing: FinderJob.parse(s)))"); check(i.parse(s) == i.parse(all[0]) && i.parse(s) != nil, "\(s) in the app: \(String(describing: i.parse(s)))") } }
    filed2(.share(.airdrop), "airdrop this", "airdrop these files", "send this with airdrop"); filed2(.share(.email), "email this file", "send this file by email"); filed2(.share(.message), "text this picture")
    filed2(.shotCopy, "copy my last screenshot", "copy the screenshot"); filed2(.shotTrash, "delete my last screenshot"); filed2(.shotReveal, "show my last screenshot in finder", "where is my latest screenshot")
    check(FinderJob.parse("email this") == nil && FinderJob.parse("text mum") == nil, "pages and people as before")
}
check(i.parse("where did I save my resume") == i.parse("find file resume") && i.parse("where did I save my resume") != nil, "where a file is: \(String(describing: i.parse("where did I save my resume")))")
// Things that happen by themselves
do {
    func when(_ e: Trigger.Event, _ app: String, _ command: String, _ all: String...) { for s in all { expect(s, [.tool(.ability(.trigger(.add(Trigger(event: e, app: app, command: command)))))]) } }
    when(.opens, "Notes", "mute", "when I open Notes, mute", "when I open notes mute", "whenever Notes opens, mute", "every time I start Notes then mute", "mute when I open Notes")
    when(.closes, "Safari", "open Notes", "when I close Safari open Notes", "when Safari closes, open Notes"); when(.wakes, "", "open Notes", "when my Mac wakes up, open Notes", "open Notes when my mac wakes up")
    when(.plugged, "", "brightness up", "when I plug in the charger, brightness up", "when I plug my mac in brightness up"); when(.unplugged, "", "brightness down", "when I unplug my mac brightness down", "when the charger is unplugged, brightness down")
    when(.display, "", "open Notes", "when I connect a monitor open Notes"); when(.opens, "Notes", "mute and open Safari", "when I open Notes, mute and open Safari")
    func none(_ s: String) { if case .tool(.ability(.trigger))? = i.parse(s)?.first { check(false, "not an automation: \(s)") } else { check(true, s) } }
    for s in ["when I say done, mute", "when I open Notes, close Notes", "when is my meeting", "when I open Notes, type hello", "when I open Notes, restart my mac", "when I open the door, mute", "open Notes", "when I open Notes I feel sad"] { none(s) }
    able(.trigger(.list), "show my automations"); able(.trigger(.remove("Notes")), "delete the automation for Notes")
    let a = Trigger(event: .opens, app: "Notes", command: "mute"), b = Trigger(event: .wakes, command: "open Safari")
    check(TriggerJob.about("I open Notes", [a, b]) == [a] && TriggerJob.about("safari", [a, b]) == [b] && TriggerJob.about("", [a, b]).count == 2 && TriggerJob.about("mail", [a, b]).isEmpty, "finding one")
    check((try? JSONDecoder().decode([Trigger].self, from: JSONEncoder().encode([a, b]))) == [a, b], "kept in a file")
}
// Any command at a time
do {
    let c = Calendar.current, now = c.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 14, minute: 30))!
    func at(_ s: String, _ command: String, _ hours: Double) { let j = LaterJob.parse(s, i, now: now); check(j == .add(command, hours * 3600), "\(s): \(String(describing: j))") }
    at("mute at 10 pm", "mute", 7.5); at("at 5 pm open Notes", "open Notes", 2.5); at("at 9 mute", "mute", 6.5); at("mute at 2", "mute", 11.5); at("at 8 in the morning open Notes", "open Notes", 17.5); at("open Notes at noon", "open Notes", 21.5)
    check(LaterJob.parse("at 5 pm type hello", i, now: now) == nil && LaterJob.parse("look at 5", i, now: now) == nil, "not planned")
    if case .tool(.ability(.later(.add("mute", _))))? = i.parse("mute at 10 pm")?.first {} else { check(false, "in the app: \(String(describing: i.parse("mute at 10 pm")))") }
}
check(i.parse("skip two songs")?.count == 2 && i.parse("much louder")?.count == 3 && i.parse("a little louder") == i.parse("make it louder"), "skipping, and how much louder")
// Typing the date or something remembered, and questions about Lily
able(.insert(.date), "type today's date", "insert the date", "type the date"); able(.insert(.time), "insert the time"); able(.insert(.both), "type the date and time", "insert a timestamp"); able(.insert(.mine("my email")), "type my email", "fill in my email"); able(.insert(.mine("my phone number")), "enter my phone number")
check(i.parse("type my dog is called Rex") == [.tool(.ability(.type("my dog is called Rex")))] && i.parse("type the date is wrong") == [.tool(.ability(.type("the date is wrong")))] && i.parse("type my friend and I went out") == [.tool(.ability(.type("my friend and I went out")))], "words stay words")
do {
    let facts = ["my email is sam@example.com", "my parking spot is 42", "my phone number is 555 0100", "My\u{2019}s odd", "my email is new@example.com"]
    check(InsertJob.value(of: "my email", in: facts) == "new@example.com" && InsertJob.value(of: "my email address", in: facts) == "new@example.com" && InsertJob.value(of: "my phone", in: facts) == "555 0100" && InsertJob.value(of: "my address", in: facts) == nil, "what was remembered")
}
able(.selfInfo(.recording), "are you recording me", "are you always listening"); able(.selfInfo(.privacy), "what data do you send", "is my data private"); able(.selfInfo(.maker), "who made you", "are you Siri"); able(.selfInfo(.version), "what version are you"); able(.selfInfo(.volume), "what's the volume", "is the sound muted"); able(.selfInfo(.dark), "is dark mode on"); able(.selfInfo(.wake), "what should I call you")
able(.missionControl, "mission control", "show all desktops"); check(i.parse("next desktop") != nil && i.parse("open spotlight") != nil && i.parse("open the settings of this app") == i.parse("open preferences") && i.parse("open preferences") != nil, "desktops, Spotlight and an app's settings")
check(i.parse("go to the end of the document") == i.parse("go to the bottom"), "the end of a document")
// How Lily looks, one app at a time, and heights
for s in ["when I open the door the cat runs out", "if you open the window it gets cold", "we should meet at 5", "the theme of the party is red", "he said mute at some point", "restart the game", "my mac is great", "she only shows up late", "plus one", "choose life"] { check(i.parse(s) == nil, "ordinary talk: \(s) \(String(describing: i.parse(s)))") }
check(i.parse("type my essay about dogs") == [.tool(.ability(.type("my essay about dogs")))], "an essay is typed")
able(.look(.theme("midnight")), "use the midnight theme", "change your theme to midnight", "midnight theme"); able(.look(.theme("winter-night")), "winter night theme"); able(.look(.theme("lily-light")), "change the theme to light"); able(.look(.color("blue", "#2F74D0")), "make yourself blue", "change your color to blue"); able(.look(.list), "show me the themes", "what themes are there"); able(.look(.seasons(true)), "follow the seasons")
for s in ["be quiet", "make yourself useful", "be careful", "wear a coat", "what is the theme of this book"] { check(LookJob.parse(s) == nil, "not a look: \(s)") }
do {
    let safari = i.apps.first { $0.name == "Safari" }!, notes = i.apps.first { $0.name == "Notes" }!
    able(.only(notes), "hide everything except notes", "only show notes", "keep just Notes open"); able(.place([AppPlace(app: safari, place: .left)]), "open safari on the left"); able(.place([AppPlace(app: safari, place: .maximize)]), "open safari full screen")
}
for (q, a) in [("5 foot 10 in cm", "178 cm"), ("6'2 to cm", "188 cm"), ("5 feet 10 inches in meters", "1.78 m"), ("180 cm in feet and inches", "5 feet 11"), ("5 feet to cm", "152.4 cm")] { check(Answers.answer(q) == a, "\(q): \(String(describing: Answers.answer(q)))") }
// Finding files
func finds(_ j: FindJob, _ says: String...) { for s in says { expect(s, [.tool(.ability(.find(j)))]) } }
finds(.init(about: "invoice"), "find files containing invoice", "search my files for invoice", "show me files that mention invoice"); finds(.init(kind: .document, about: "taxes"), "find the document about taxes", "find documents that mention taxes"); finds(.init(kind: .pdf, about: "taxes", when: .week), "find pdfs about taxes from last week")
finds(.init(kind: .picture, when: .yesterday), "find photos from yesterday", "show me pictures from yesterday"); finds(.init(when: .today), "what files did I change today", "show files from today"); finds(.init(kind: .pdf), "find pdf files", "find my pdfs"); finds(.init(big: true), "find large files", "what's taking up space", "show me the biggest files")
expect("find budget", [.findFiles("budget")]); check(FindJob.parse("show me videos about cats") == nil || i.parse("show me videos about cats") == [.showVideos("cats")] , "videos on YouTube: \(String(describing: i.parse("show me videos about cats")))")
check(FindJob(about: "a\" || kMDItemFSName == \"*").query.contains("\\\"") && !FindJob(about: "a\"b").query.contains("a\"b"), "words stay words in the question")
able(.color, "pick a color", "what color is this", "color picker"); filed(.zip, "zip these files", "compress this file"); filed(.unzip, "unzip this", "extract this file")
// Commands for one app
do {
    let t = Teaching.parse("in Safari, when I say done, close the tab", i); check(t?.app == "Safari" && t?.phrase == "done" && t?.command.name == "Done in Safari", "for one app: \(String(describing: t))")
    check(Teaching.parse("when I'm in Safari and I say done, close the tab", i)?.app == "Safari" && Teaching.parse("when I say done in Safari, close the tab", i)?.app == "Safari" && Teaching.parse("when I say done, close the tab", i)?.app == nil && Teaching.parse("in Blorptastic, when I say done, close the tab", i) == nil, "said other ways")
    var c = i; c.commands = [StoredCommand(file: "a.json", command: Command(name: "Everywhere", phrases: ["done"], steps: [])), StoredCommand(file: "b.json", command: t!.command)]
    c.front = { "Safari" }; check(c.customMatch("done")?.0.file == "b.json", "its own app first")
    c.front = { "Notes" }; check(c.customMatch("done")?.0.file == "a.json" && c.customMatch("done in safari") == nil, "not in another app")
    let back = try! JSONDecoder().decode(Command.self, from: JSONEncoder().encode(t!.command)); check(back.app == "Safari", "kept in the file")
    check(try! JSONDecoder().decode(Command.self, from: Data(#"{"name":"Old","phrases":["old"],"steps":[]}"#.utf8)).app == nil, "older files still open")
}
// Files
filed(.latest("downloads", show: false), "open my latest download", "open the last download", "open what I just downloaded"); filed(.latest("screenshots", show: false), "open the last screenshot"); filed(.latest("downloads", show: true), "show recent downloads", "what did I download today"); filed(.latest("documents", show: false), "open the newest file in documents"); filed(.recent, "show recent files", "recent files")
filed(.newFolder("taxes", "desktop"), "new folder called taxes on the desktop", "make a folder called taxes"); filed(.newFolder("New folder", "documents"), "create a new folder in documents"); filed(.move("documents"), "move this to documents", "move these files to the documents folder", "put this file in documents"); filed(.copy("desktop"), "copy this file to the desktop")
filed(.rename("report"), "rename this to report", "rename this file to report"); filed(.trash, "trash this file", "delete these files", "move this to the trash"); filed(.size, "how big is this file"); filed(.putBack, "put it back", "undo the move")
for t in ["move this to the left", "move this to the other screen", "delete this", "call this number", "put this in capitals", "copy that"] { check(!(i.parse(t) ?? []).contains { if case .tool(.ability(.file)) = $0 { return true }; return false }, "not about files: \(t) -> \(String(describing: i.parse(t)))") }
do {
    let m = FileManager.default, home = m.temporaryDirectory.appendingPathComponent("lily-files-\(UUID().uuidString)")
    defer { try? m.removeItem(at: home) }
    for f in ["Desktop/Old Taxes", "Documents", "Downloads"] { try! m.createDirectory(at: home.appendingPathComponent(f), withIntermediateDirectories: true) }
    func put(_ p: String, _ t: String = "x") -> URL { let u = home.appendingPathComponent(p); try! Data(t.utf8).write(to: u); return u }
    func has(_ p: String) -> Bool { m.fileExists(atPath: home.appendingPathComponent(p).path) }
    func why(_ f: () throws -> Void) -> String { do { try f(); return "" } catch { return (error as? Files.Problem)?.text ?? "other" } }
    let a = put("Desktop/a.txt", "one"); _ = put("Documents/a.txt", "two"); let docs = Files.folder("documents", home: home)!
    check(Files.folder("old taxes", home: home)?.lastPathComponent == "Old Taxes" && Files.folder("nowhere", home: home) == nil, "folders by name")
    let moved = try! Files.move([a], to: docs); check(moved[0].to.lastPathComponent == "a 2.txt" && !has("Desktop/a.txt") && (try? String(contentsOf: home.appendingPathComponent("Documents/a.txt"), encoding: .utf8)) == "two", "nothing is written over")
    check(try! Files.move([moved[0].to], to: docs).isEmpty, "already there")
    let r = try! Files.rename(moved[0].to, to: "Report"); check(r.to.lastPathComponent == "Report.txt" && has("Documents/Report.txt"), "keeps the ending")
    check(why { _ = try Files.rename(r.to, to: "a") }.contains("already") && why { _ = try Files.rename(r.to, to: "../x") } != "" && why { _ = try Files.rename(r.to, to: ".hidden") } != "" && has("Documents/Report.txt"), "bad names")
    check(try! Files.rename(r.to, to: "report").to.lastPathComponent == "report.txt", "only the capitals")
    let taxes = home.appendingPathComponent("Desktop/Old Taxes"), inner = try! Files.create("inner", in: taxes); check(inner.lastPathComponent == "Inner" && why { _ = try Files.move([taxes], to: inner) }.contains("itself") && has("Desktop/Old Taxes/Inner"), "not into itself")
    let b = put("Desktop/b.txt"); check(why { _ = try Files.move([b, home.appendingPathComponent("Desktop/gone.txt")], to: docs) } != "" && has("Desktop/b.txt") && !has("Documents/b.txt"), "all or none")
    check(try! Files.move([b], to: docs, copying: true).count == 1 && has("Desktop/b.txt") && has("Documents/b.txt"), "copied")
    _ = put("Downloads/one.pdf"); usleep(1_100_000); _ = put("Downloads/two.pdf"); _ = put("Downloads/three.crdownload"); check(try! Files.newest(in: home.appendingPathComponent("Downloads"), 5).map(\.lastPathComponent) == ["two.pdf", "one.pdf"], "the newest first \((try? Files.newest(in: home.appendingPathComponent("Downloads"), 5).map(\.lastPathComponent)) ?? [])")
    check(Files.size([home.appendingPathComponent("Documents/a.txt")]) == 3 && Files.size([docs]) >= 7, "sizes")
}
// Routines by voice
func daily(_ c: String, _ h: Int, _ m: Int, _ d: Set<Int>, _ says: String...) { for s in says { expect(s, [.tool(.ability(.routine(.add(command: c, hour: h, minute: m, days: d))))]) } }
let week: Set<Int> = [2, 3, 4, 5, 6], all = Set(1...7)
daily("open Safari", 9, 0, week, "every weekday at 9 open Safari", "open Safari every weekday at 9", "every weekday at 9 am, open Safari", "at 9 every weekday open Safari", "open Safari at 9 on weekdays"); daily("mute", 17, 30, all, "every day at 5:30 pm mute", "mute every day at 5:30"); daily("open Notes", 8, 0, all, "every morning open Notes"); daily("dark mode", 20, 0, all, "every evening at 8 dark mode")
daily("volume 20", 21, 0, [2, 4], "every monday and wednesday at 9 pm volume 20", "volume 20 every monday and wednesday at 9 pm"); daily("say drink water", 15, 0, all, "every day at 3 remind me to drink water", "remind me to drink water every day at 3"); able(.routine(.remove("open Safari")), "delete the routine open Safari", "stop my open Safari routine")
check(i.parse("every day at 9 blorp the zork").map { !$0.contains { if case .tool(.ability(.routine)) = $0 { return true }; return false } } ?? true && RoutineJob.when([1, 4]) == "every Wednesday and Sunday" && RoutineJob.when([1, 7]) == "every weekend", "only what it can do")
able(.speak("dinner is ready"), "say dinner is ready", "announce dinner is ready"); check(i.parse("say hello in french") == i.parse("translate hello to french") && i.parse("read this to me") == [.tool(.ability(.selection(.read)))], "saying isn't translating")
able(.polish(true), "clean dictation on", "polished dictation"); able(.polish(false), "turn off clean dictation", "plain dictation")
for (a, b) in [("Um, I think the the plan is good.", "I think the plan is good."), ("Is it umbrella weather question mark", "Is it umbrella weather?"), ("Stop exclamation mark Now", "Stop! Now"), ("He said, open quote, hello close quote.", "He said, \u{201C}hello\u{201D}."), ("It had had an effect", "It had had an effect"), ("uh", ""), ("The error, uh, is mine", "The error, is mine"), ("Hum a tune, her drum", "Hum a tune, her drum")] { check(Dictation.tidy(a) == b, "tidied: \(a) -> \(Dictation.tidy(a))") }
check(Dictation.isSame("so I I went to the shop no the market yesterday", "I went to the market yesterday.") && !Dictation.isSame("what is the capital of France", "The capital of France is Paris, a city on the river Seine in the north.") && !Dictation.isSame("write a poem about rain please", "Soft drops fall upon the ground tonight") && !Dictation.isSame("hello there my friend", ""), "only tidied")
// The page in front
func paged(_ j: PageJob, _ says: String...) { for s in says { expect(s, [.tool(.ability(.page(j)))]) } }
paged(.read, "read this page", "read this article to me", "read the page out loud"); paged(.count, "how long is this article", "how many words are on this page"); paged(.ask("What does it say about prices?"), "what does this page say about prices"); paged(.ask("who wrote it"), "ask this page who wrote it", "according to this page, who wrote it"); writes(.summarize, "summarize this page", "summarize the article")
check(Pages.join(["Hello", "world", ".", "\n", "\n", "A ", "link", "(", "here", ")", " "]) == "Hello world.\nA link (here)", "joined \(Pages.join(["Hello", "world", ".", "\n", "\n", "A ", "link", "(", "here", ")", " "]))")
do { let long = (1...200).map { "Sentence number \($0) says a thing." }.joined(separator: " ") + "\nThe zebra lives in Kenya."
    let cut = Pages.cut(long, 500)
    check(cut.allSatisfy { $0.count <= 500 } && cut.joined(separator: " ").filter { !$0.isWhitespace } == long.filter { !$0.isWhitespace }, "nothing is lost when cutting"); check(Pages.cut(String(repeating: "x", count: 1200), 500).count == 3 && Pages.cut("", 5).isEmpty, "odd texts")
    let near = Pages.about("where does the zebra live", in: long, longest: 2000); check(near.contains("Kenya") && near.count <= 2100, "the part that matters") }
// Music and the microphone
able(.music(.play("workout", playlist: true)), "play my workout playlist on Apple Music", "play the playlist workout in Apple Music"); able(.music(.play("blue in green", playlist: false)), "play blue in green on Apple Music", "play blue in green from my library"); able(.music(.use(apple: true)), "use Apple Music"); able(.music(.use(apple: false)), "use Spotify")
expect("play blue in green", [.tool(.spotify("blue in green"))])
do { var s = Settings.standard; s.usesAppleMusic = true
    let j = Interpreter(apps: i.apps, running: [], commands: [], settings: s, home: "/Users/me")
    check(j.parse("play blue in green") == [.tool(.ability(.music(.play("blue in green", playlist: false))))] && j.parse("play my workout playlist") == [.tool(.ability(.music(.play("workout", playlist: true))))] && j.parse("play blue in green on Spotify") == [.tool(.spotify("blue in green"))], "Apple Music by default") }
able(.rest(1800), "stop listening for 30 minutes", "don't listen for half an hour"); expect("mic off", [.system(.mic(false))]); expect("start listening again", [.system(.mic(true))])
// Languages
let tongues = ["de-DE", "en-GB", "en-IN", "en-US", "es-ES", "es-MX", "fr-CA", "fr-FR", "hi-IN", "hi-IN-translit", "ja-JP", "pt-BR", "pt-PT", "zh-CN"]
check(Tongue.english("en_IN", tongues) == ["en-IN", "en-US", "en-GB"] && Tongue.english("de-DE", tongues) == ["en-US", "en-GB"] && Tongue.english("hi_GB", tongues) == ["en-GB", "en-US"], "English on any Mac")
for (say, mac, id) in [("Spanish", "en_US", "es-ES"), ("spanish", "es_MX", "es-MX"), ("hindi", "en_IN", "hi-IN"), ("french", "en_CA", "fr-CA"), ("brazilian portuguese", "pt_PT", "pt-BR"), ("mandarin", "en_US", "zh-CN"), ("english", "en_US", "en-US")] { check(Tongue.find(say, mac, tongues) == id, "\(say) on \(mac): \(Tongue.find(say, mac, tongues) ?? "none")") }
check(Tongue.find("klingon", "en_US", tongues) == nil && Tongue.find("korean", "en_US", tongues) == nil, "languages it can't hear"); able(.dictateIn("spanish"), "dictate in Spanish", "start dictating in spanish", "Spanish dictation"); able(.dictate(true), "start dictation"); able(.dictate(false), "stop dictation")
// Apple shortcuts
func cuts(_ j: ShortcutJob, _ says: String...) { for s in says { expect(s, [.tool(.ability(.shortcut(j)))]) } }
cuts(.run("good night", input: ""), "run the shortcut good night", "run my good night shortcut", "shortcut good night", "start shortcut called good night"); cuts(.run("log water", input: "two glasses"), "run my log water shortcut with two glasses", "run shortcut log water with the text two glasses"); cuts(.list, "show my shortcuts", "what shortcuts do I have")
let mine = ["Good Night", "Good Morning \u{2600}", "Lights Off", "Lights On", "Log water"]
check(ShortcutJob.pick("good night", mine) == "Good Night" && ShortcutJob.pick("good morning", mine) == "Good Morning \u{2600}" && ShortcutJob.pick("lights", mine) == nil && ShortcutJob.pick("good knight", mine) == nil && ShortcutJob.pick("", mine) == nil, "only a sure shortcut runs")
// Words heard wrong
able(.words(.mean("motion", "Notion")), "when you hear motion, I mean Notion", "when you hear motion I mean Notion", "when I say motion I mean Notion", "whenever you hear the word motion, it should be Notion"); able(.words(.learn("Kubernetes")), "learn the word Kubernetes", "add Kubernetes to my vocabulary"); able(.words(.forget("Notion")), "forget the word Notion"); able(.words(.show), "show my words", "which words do you know")
check(taught("when I say study time, open Notes")?.phrase == "study time" && WordJob.parse("when you hear to, I mean two") == nil, "still teaches")
let fixes = ["motion": "Notion", "get hub": "GitHub", "notion": "Motion", "c++": "C++"]
for (a, b) in [("open motion", "open Notion"), ("Open Motion, and get hub.", "Open Notion, and GitHub."), ("emotional", "emotional"), ("", ""), ("open notion", "open Motion"), ("learn c++ now", "learn C++ now")] { check(Vocabulary.fix(a, fixes) == b, "fixed \(a): \(Vocabulary.fix(a, fixes))") }
check(Vocabulary.fix("cost", ["cost": "$1 \\1"]) == "$1 \\1" && Vocabulary.fix("a", [:]) == "a" && Vocabulary.fix("a", ["": "b"]) == "a", "odd corrections")
check(!CommandHistory.keeps(i.parse("spell s e c")!) && !CommandHistory.keeps(i.parse("replace a1 with b1")!), "what is written isn't kept")
// Editing by voice
edits(.move(.word, 3, forward: false), "go left 3 words", "go back three words"); edits(.edge(.end, selecting: false), "go to the end of the line"); edits(.select(.word, 3, forward: false), "select the last 3 words", "select the last three words"); edits(.select(.line, 1, forward: true), "select the next line")
edits(.around(.paragraph), "select this paragraph"); edits(.delete(.word, 2, forward: false), "delete the last 2 words"); edits(.find("hello", .select), "select the word hello"); edits(.find("hello", .after), "go after hello"); edits(.find("hello", .remove), "delete the word hello")
edits(.replace("hello", "goodbye"), "replace hello with goodbye", "change the word hello to goodbye"); edits(.spell("cat"), "spell c a t", "spell C, A, T", "spell see a tea"); edits(.spell("Sam7"), "spell capital s alpha mike seven"); edits(.letters("necessary"), "spell necessary", "how do you spell necessary", "how is necessary spelled")
check(i.parse("show me the trash") == [.openPath("/Users/me/.Trash")], "the Trash"); for t in ["switch back", "previous app", "go back to the last app", "switch apps"] { able(.lastApp, t) }
check(i.parse("go back")?.first.map { if case .tool(.ability(.press)) = $0 { return true }; return false } == true && i.parse("how do you do") == nil, "still a page back")
for j in [EditJob.move(.word, 3, forward: false), .around(.line), .delete(.line, 1, forward: false), .select(.paragraph, 2, forward: true)] { check(!j.keys.isEmpty && !j.title.isEmpty, "keys for \(j)") }
let essay = "The cat sat. Another cat ran. Concatenate it\u{2019}s fine."
check(TextFinder.range(of: "cat", in: essay, cursor: 60) == NSRange(location: 21, length: 3) && TextFinder.range(of: "cat", in: essay, cursor: 10) == NSRange(location: 4, length: 3) && TextFinder.range(of: "CATEN", in: essay, cursor: 60) == NSRange(location: 33, length: 5), "finds the nearest word")
check(TextFinder.range(of: "it's", in: essay, cursor: 60) != nil && TextFinder.range(of: "dog", in: essay, cursor: 60) == nil && TextFinder.range(of: "(", in: essay, cursor: 0) == nil && TextFinder.range(of: " ", in: essay, cursor: 0) == nil, "odd words")
check(TextFinder.like("Hello", "bye") == "Bye" && TextFinder.like("HELLO", "bye") == "BYE" && TextFinder.like("I", "we") == "We" && TextFinder.like("hello", "Bye") == "Bye", "keeps the capitals")
// Two things at once
expect("open Notes then set a timer for 5 minutes", [.openApp(app("Notes")), .tool(.ability(.timer(.start(300, name: ""))))]); expect("set volume to 30 and dark mode", [.system(.setVolume(30)), .tool(.ability(.mac(.dark(true))))]); expect("mute, left half and lock", [.system(.mute(true)), .tool(.window(.left)), .system(.lock)])
expect("dark mode and then open Notes and Safari", [.tool(.ability(.mac(.dark(true)))), .openApp(app("Notes")), .openApp(app("Safari"))]); check(i.parse("remind me to eat and then sleep")?.count == 1 && i.parse("type go back then lock")?.count == 1 && i.parse("note eat then sleep")?.count == 1, "own words stay whole")
for (t, plain) in [("how many ounces in a pound", "1 pound to ounces"), ("what's 15 squared", "15^2"), ("square root of 144", "144^0.5"), ("how do you say hello in french", "translate hello to french"), ("a synonym for happy", "define happy"), ("what's on my clipboard", "clipboard"), ("start recording my screen", "screenshot")] { check(i.parse(t) != nil && i.parse(t) == i.parse(plain), "\(t) -> \(String(describing: i.parse(t)))") }
able(.timer(.howLong), "set a timer", "timer"); able(.timer(.snooze(540)), "snooze"); able(.timer(.snooze(300)), "snooze for 5 minutes"); able(.timer(.alarm(7, 0, name: "")), "set an alarm for tomorrow morning at 7", "set an alarm for tomorrow at 7 am", "set an alarm for 7 in the morning tomorrow"); able(.weather(.init(kind: .rain, day: 1)), "is it going to snow tomorrow")
able(.mac(.screenOff), "turn off the screen"); able(.list(.show("groceries")), "make a list called groceries"); able(.ask("what's the biggest planet"), "what's the biggest planet"); check(i.bareName("Lily, Netflix") != nil && i.bareName("Safari") == [.openApp(app("Safari"))] && i.bareName("sandwich") == nil, "a name by itself")
// Timers
for (t, r) in [("set a timer for 5 minutes", TimerRequest.start(300, name: "")), ("timer ten seconds", .start(10, name: "")), ("set a 10 minute pasta timer", .start(600, name: "pasta")), ("start a pasta timer for 1 hour and 20 minutes", .start(4800, name: "pasta")), ("set a timer for 10 minutes for the eggs", .start(600, name: "eggs")),
               ("timer for an hour and a half", .start(5400, name: "")), ("set a timer for half an hour", .start(1800, name: "")), ("set a timer for twenty five minutes", .start(1500, name: "")), ("25 minute timer", .start(1500, name: "")), ("set a timer called tea for 3 minutes", .start(180, name: "tea")),
               ("cancel the timer", .stop("")), ("stop the pasta timer", .stop("pasta")), ("cancel all timers", .stopAll), ("cancel all my alarms", .stopAll), ("how much time is left", .left("")), ("how long is left on the pasta timer", .left("pasta")), ("add 5 minutes to the pasta timer", .add(300, name: "pasta")), ("5 more minutes", .add(300, name: "")), ("two minutes longer", .add(120, name: "")),
               ("pause the timer", .pause("")), ("resume the tea timer", .resume("tea")), ("set an alarm for 7 am", .alarm(7, 0, name: "")), ("wake me up at 6:30", .alarm(6, 30, name: "wake up")), ("set an alarm for 5", .alarm(29, 0, name: "")), ("set an alarm for 8 in the evening", .alarm(20, 0, name: "")), ("wake me up at seven", .alarm(7, 0, name: "wake up")),
               ("start the stopwatch", .watch(.start)), ("stop the stopwatch", .watch(.stop)), ("how long has it been", .watch(.read))] { expect(t, [.tool(.ability(.timer(r)))]) }
for t in ["set a timer for bananas", "set a timer for 3 days", "alarm clock", "5 minutes"] { check(TimerRequest.parse(t) == nil, "not a timer: \(t)") }
check(Span.words(5400) == "1 hour and 30 minutes" && Span.words(3661) == "1 hour, 1 minute and 1 second" && Span.words(0) == "0 seconds", "time in words")
do {
    var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
    let noon = Date(timeIntervalSince1970: 1_800_014_400 - 1_800_014_400.truncatingRemainder(dividingBy: 86400) + 43200)
    check(TimerRequest.next(29, 0, after: noon, calendar: c)?.timeIntervalSince(noon) == 5 * 3600 && TimerRequest.next(7, 0, after: noon, calendar: c)?.timeIntervalSince(noon) == 19 * 3600, "the next 5 o'clock")
}
for (t, n) in [("14", 14), ("fourteen", 14), ("twenty three", 23), ("Twenty-three", 23), ("one hundred and five", 105), ("two hundred", 200), ("for", 4), ("2 0", 20), ("three thousand two hundred", 3200), ("ninety", 90)] { check(SpokenNumber.parse(t) == n, "number \(t): \(String(describing: SpokenNumber.parse(t)))") }
for t in ["", "cat", "twenty fourteen", "one two hundred hundred", "five twenty"] { check(SpokenNumber.parse(t) == nil, "not a number: \(t)") }
for (t, a) in [("14", OverlayAnswer.pick(14, .left)), ("click fourteen", .pick(14, .left)), ("double click number 4", .pick(4, .double)), ("right-click on 12", .pick(12, .right)), ("press the button 3", .pick(3, .left)), ("click", .here(.left)),
               ("double click here", .here(.double)), ("cancel", .close), ("hide numbers", .close), ("never mind.", .close), ("back", .back)] { check(OverlayAnswer.parse(t) == a, "overlay \(t): \(String(describing: OverlayAnswer.parse(t)))") }
check(OverlayAnswer.parse("open safari") == nil && OverlayAnswer.parse("banana") == nil && OverlayAnswer.parse("") == nil, "not for the overlay")
var gridded = GridPlace(CGRect(x: 0, y: 0, width: 900, height: 900)); gridded.zoom(6); check(gridded.area == CGRect(x: 600, y: 300, width: 300, height: 300), "sixth cell")
gridded.zoom(1); check(gridded.area == CGRect(x: 600, y: 300, width: 100, height: 100) && gridded.back() && gridded.area.width == 300 && gridded.back() && !gridded.back(), "in and out")

// The name, and how it sounds
check(Interpreter.findName("lily is lily open OBS", names: ["Lily"], from: 1)?.at == 2, "a later name")
check(Interpreter.nearName("hey marigolt open OBS", names: ["Marigold"]) == "marigolt" && Interpreter.nearName("open the door", names: ["Marigold"]) == nil, "misheard names")
check(Interpreter.nearName("marigolt one two three four five six seven eight nine", names: ["Marigold"]) == nil, "only recent words")
/// A made-up vowel: a buzz whose loudest tones move from one place to another.
func buzz(_ from: (Double, Double), _ to: (Double, Double), _ seconds: Double, _ seed: UInt64) -> [Int16] {
    var x = seed, phase = 0.0
    return (0..<Int(seconds * 16000)).map { n in
        let at = Double(n) / (seconds * 16000), f1 = from.0 + (to.0 - from.0) * at, f2 = from.1 + (to.1 - from.1) * at
        phase += 120.0 / 16000
        var v = 0.0
        for h in 1...40 { let f = Double(h) * 120; v += sin(2 * .pi * phase * Double(h)) * (exp(-pow((f - f1) / 150, 2)) + exp(-pow((f - f2) / 200, 2))) }
        x = x &* 6364136223846793005 &+ 1442695040888963407
        return Int16(max(-30000, min(30000, v * 2500 + Double(x >> 56) - 128)))
    }
}
let hush = [Int16](repeating: 0, count: 8000).enumerated().map { Int16(($0.offset * 7919) % 41 - 20) }
let says = [0.5, 0.55, 0.6, 0.5, 0.65].enumerated().map { n, t in VoiceProfile.Take(heard: n == 0 ? "Lilac" : "Lily", sound: VoiceSound.features(buzz((700, 1200), (300, 2300), t, UInt64(n + 1)))) }
let known = VoiceProfile(names: [.init(name: "Lily", takes: says)])
check(known.matches(hush + buzz((700, 1200), (300, 2300), 0.58, 9) + hush, names: ["Lily"]), "the same sound")
check(!known.matches(hush + buzz((300, 2300), (700, 1200), 0.58, 9) + hush, names: ["Lily"]) && !known.matches(hush, names: ["Lily"]) && !known.matches([], names: ["Lily"]), "another sound, or none")
check(!known.matches(buzz((700, 1200), (300, 2300), 0.58, 9), names: ["Star"]) && known.misheard(for: ["lily"]) == ["Lilac"] && known.misheard(for: ["Star"]).isEmpty, "only the names in use")
check(known.covers(["Lily"]) && !known.covers(["Lily", "Robin"]) && !known.covers([]), "what is still to learn")
check(try! JSONDecoder().decode(VoiceProfile.self, from: Store.encode(known)) == known, "voice round trip")
let part = VoiceSound.speech(in: hush + buzz((700, 1200), (300, 2300), 0.5, 3) + hush)
check(part.map { abs($0.lowerBound - 8000) < 900 && abs($0.upperBound - 16000) < 1200 } == true && VoiceSound.speech(in: hush + hush) == nil && VoiceSound.speech(in: []) == nil, "where the speech is \(String(describing: part))")

print("\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)

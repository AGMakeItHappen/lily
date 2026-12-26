import AppKit
import ApplicationServices
import EventKit
import NaturalLanguage
import SQLite3
import SwiftUI
import Translation

// The tools behind commands such as "clipboard", "left half" and "translate". All of them work on this Mac.

@MainActor
enum Tools {
    static func run(_ tool: Tool) async -> Outcome {
        let model = BarModel.shared
        switch tool {
        case .copy(let text, let name):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            if text == name { Sums.keep(text) }
            return .done(text == name ? "Copied \(name)" : "Copied")
        case .snippets:
            if model.settings.snippets.isEmpty { SettingsWindow.show(tab: 5); return .done("") }
            return .list("Return copies one", model.settings.snippets.map(model.interpreter.describe))
        case .clipboard(let query): return Clipboard.shared.list(query)
        case .clipboardSwitch(let on):
            model.change { $0.clipboardOn = on }
            if !on { return .done("Clipboard history is off, and what it held is gone") }
            return Clipboard.shared.isAllowed ? .done("Clipboard history is on") : .failed(Clipboard.needsPermission)
        case .clearClipboard:
            Clipboard.shared.clear()
            return .done(model.settings.pinnedClips.isEmpty ? "Clipboard history cleared" : "Cleared, except for pinned items")
        case .pinClip(let text, let on):
            model.change { s in s.pinnedClips.removeAll { $0 == text }; if on { s.pinnedClips.insert(text, at: 0) } }
            return .done(on ? "Pinned" : "Unpinned")
        case .forgetClip(let text):
            Clipboard.shared.forget(text)
            model.change { $0.pinnedClips.removeAll { $0 == text } }
            return .done("Removed")
        case .focus(let seconds):
            model.startFocus(seconds)
            return .done(model.settings.focusApps.isEmpty ? "Focusing. Choose apps to hide in Customize > General" : "Focusing for \(Interpreter.clock(seconds))")
        case .endFocus: return .done(model.endFocus() ? "Focus session ended" : "No focus session is running")
        case .translate(let text, let language): return await Translator.run(text, to: language)
        case .emoji(let q): return .failed("No emoji or symbol called \u{201C}\(q)\u{201D}")
        case .calendar: return await Events.shared.list()
        case .define(let word):
            guard let text = Dictionaries.define(word) else { return .failed("The dictionary has nothing for \u{201C}\(word)\u{201D}") }
            model.open(.card(Card(title: word, text: text)))
            Speaker.shared.say(String(text.prefix(300)))
            return .done("")
        case .spotify(let q):
            guard SpotifyCenter.app != nil, let u = Interpreter.fill("spotify:search:{query}", q) else { model.open(.spotify(q)); return .done("") }
            return NSWorkspace.shared.open(u) ? .done("") : .failed("Spotify didn't open")
        case .spotifyApp(let key): return await SpotifyApp.shared.control(key)
        case .passwords(let q): return await Passwords.open(q)
        case .terminal(let command): return TerminalRun.shared.run(command)
        case .largeType(let text):
            model.staysAway = true
            model.hide()
            // The app behind takes the keyboard back first, or it would close this at once.
            try? await Task.sleep(nanoseconds: 200_000_000)
            LargeType.show(text)
            return .done("")
        case .history: return model.historyList()
        case .clearHistory: model.clearHistory(); return .done("Command history cleared")
        case .remind(let r): return await Reminders.add(r)
        case .briefing:
            let card = await Briefing.make()
            model.open(.card(card))
            Speaker.shared.say(Briefing.spoken(card))
            return .done("")
        case .screenText: return await ScreenText.copy()
        case .routines: return Scheduler.shared.list()
        case .speakReplies(let on): if !on { Speaker.shared.stop() }; model.change { $0.speaksReplies = on }; return .done(on ? "Spoken replies are on" : "Spoken replies are off")
        case .stopSpeaking: Speaker.shared.stop(); return .done("")
        case .tellTime: return .done("It's \(Date().formatted(date: .omitted, time: .shortened))")
        case .tellDate: return .done("It's \(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year()))")
        case .battery:
            guard let b = SystemStats.read().battery else { return .failed("This Mac has no battery") }
            return .done("The battery is at \(Int((b * 100).rounded()))%")
        case .chance(.coin): return .done(Bool.random() ? "Heads" : "Tails")
        case .chance(.dice): return .done("You rolled a \(Int.random(in: 1...6))")
        case .chance(.number(let a, let b)): return .done("\(Int.random(in: a...b))")
        case .pane(let name, let id):
            guard let u = URL(string: "x-apple.systempreferences:\(id)"), NSWorkspace.shared.open(u) else { return .failed("\(name) settings didn't open") }
            return .done("")
        case .teachVoice: model.teachVoice(); return .done("")
        case .versions:
            return NSWorkspace.shared.open(URL(string: "https://github.com/AGMakeItHappen/lily/releases")!) ? .done("") : .failed("GitHub didn't open")
        case .ability(let a): return await Abilities.run(a)
        case .deleteCommand(let c): return model.delete(c) ?? .done("Kept \(c.command.name)")
        case .screenshots:
            let shots = await Screenshots.recent(10)
            return shots.isEmpty ? .failed("No screenshots were found") : .list("Return opens one. Tab shows more to do with it", shots.map(file))
        case .window(let place): return Windows.move(place)
        case .windows(let q): return Windows.list(q)
        case .raise(let pid, let index, let title): return Windows.raise(pid, index, title)
        case .file(let job, let path): return await run(job, path)
        case .bookmarks(let q):
            let found = await Bookmarks.search(q)
            return found.isEmpty ? .failed(q.isEmpty ? "No bookmarks were found" : "No bookmark matches \u{201C}\(q)\u{201D}")
                : .list("Return opens one", found.compactMap { b in
                    URL(string: b.url).map { Suggestion(title: b.name.isEmpty ? b.url : b.name, detail: $0.host ?? "", symbol: "bookmark.fill", actions: [.openURL($0)], key: b.url) }
                })
        }
    }

    static func file(_ path: String) -> Suggestion {
        Suggestion(title: (path as NSString).lastPathComponent, detail: ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath,
                   symbol: "doc.fill", actions: [.openPath(path)], key: path)
    }

    /// What else can be done with something in the list.
    static func more(_ s: Suggestion) -> [Suggestion] {
        let model = BarModel.shared
        guard s.actions.count == 1 else { return [] }
        if case .openPath(let path) = s.actions[0], path.hasPrefix("/") {
            return FileJob.allCases.map { model.interpreter.describe([.tool(.file($0, path))]) }
        }
        if case .tool(.copy(let text, _)) = s.actions[0], s.key == Clipboard.mark + text {
            let pinned = model.settings.pinnedClips.contains(text)
            return [.pinClip(text, !pinned), .forgetClip(text)].map { model.interpreter.describe([.tool($0)]) }
        }
        return []
    }

    private static func run(_ job: FileJob, _ path: String) async -> Outcome {
        let url = URL(fileURLWithPath: path), name = url.lastPathComponent
        guard FileManager.default.fileExists(atPath: path) else { return .failed("\(name) isn't there any more") }
        switch job {
        case .preview: Preview.shared.show(path); return .files([path])
        case .open: return NSWorkspace.shared.open(url) ? .done("Opened \(name)") : .failed("Couldn't open \(name)")
        case .reveal: NSWorkspace.shared.activateFileViewerSelecting([url]); return .done("")
        case .copy:
            NSPasteboard.general.clearContents()
            return NSPasteboard.general.writeObjects([url as NSURL]) ? .done("Copied \(name). Paste it in Finder or a message") : .failed("Couldn't copy \(name)")
        case .copyPath:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
            return .done("Copied the path")
        case .trash:
            guard Runner.confirm("Move \u{201C}\(name)\u{201D} to the Trash?", "You can put it back from the Trash.", button: "Move to Trash") else { return .done("Left it where it is") }
            do { try FileManager.default.trashItem(at: url, resultingItemURL: nil); return .done("Moved \(name) to the Trash") }
            catch { return .failed("Couldn't move it: \(error.localizedDescription)") }
        }
    }
}

// MARK: - Clipboard

/// Remembers copied text while it is switched on. Nothing here is written to disk.
@MainActor
final class Clipboard {
    static let shared = Clipboard()
    static let mark = "clip:"
    static let needsPermission = "macOS isn't letting Lily read what you copy. Allow it in System Settings > Privacy & Security > Paste from Other Apps"
    private var clips = ClipList()
    private var timer: Timer?
    private var count = 0

    /// Newer versions of macOS ask before an app may read what others copied. Reading while it would ask means a question for
    /// every copy, so this waits until it is allowed for good.
    var isAllowed: Bool {
        if #available(macOS 15.4, *) { return NSPasteboard.general.accessBehavior != .ask && NSPasteboard.general.accessBehavior != .alwaysDeny }
        return true
    }

    func update(on: Bool) {
        if !on { timer?.invalidate(); timer = nil; clips.clear(); return }
        guard timer == nil else { return }
        // What was copied before is read once, which is also what makes macOS ask.
        count = NSPasteboard.general.changeCount - 1
        look(first: true)
        let t = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { Clipboard.shared.look(first: false) } }
        t.tolerance = 0.4
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func look(first: Bool) {
        let board = NSPasteboard.general
        guard board.changeCount != count else { return }
        count = board.changeCount
        guard first && BarModel.shared.active || isAllowed, !ClipList.isPrivate((board.types ?? []).map(\.rawValue)), let text = board.string(forType: .string) else { return }
        clips.add(text)
    }

    func clear() { clips.clear() }
    /// 1 is the last thing copied.
    func recent(_ n: Int) -> String? { look(first: false); return clips.items.indices.contains(n - 1) ? clips.items[n - 1] : nil }
    func forget(_ text: String) { clips.remove(text) }

    func list(_ query: String) -> Outcome {
        let s = BarModel.shared.settings, describe = BarModel.shared.interpreter.describe as ([Action]) -> Suggestion
        guard s.clipboardOn else {
            return .list("Clipboard history is off. It keeps the last \(ClipList.limit) texts you copy, in memory only", [describe([.tool(.clipboardSwitch(true))])])
        }
        look(first: false)
        let found = clips.search(query, pinned: s.pinnedClips)
        if found.isEmpty { return .failed(!isAllowed ? Clipboard.needsPermission : query.isEmpty ? "Nothing has been copied yet" : "Nothing copied matches \u{201C}\(query)\u{201D}") }
        return .list("Return copies one. Tab pins or removes it", found.prefix(10).map { text in
            let line = text.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            return Suggestion(title: String(line.prefix(90)), detail: s.pinnedClips.contains(text) ? "Pinned" : "\(text.count) characters", symbol: s.pinnedClips.contains(text) ? "pin.fill" : "clipboard",
                              actions: [.tool(.copy(text, "it"))], key: Clipboard.mark + text)
        })
    }
}

// MARK: - Translation

enum Translator {
    @MainActor
    static func run(_ text: String, to name: String) async -> Outcome {
        guard #available(macOS 26.0, *) else { return .failed("Translating needs macOS 26 or later") }
        let english = Locale(identifier: "en"), wanted = Interpreter.squash(name), store = LanguageAvailability()
        func names(_ l: Locale.Language) -> [String] {
            guard let code = l.languageCode?.identifier else { return [] }
            return [english, .current].compactMap { $0.localizedString(forLanguageCode: code) }.map(Interpreter.squash)
        }
        guard let target = await store.supportedLanguages.first(where: { names($0).contains(wanted) }) else { return .failed("macOS can't translate to \(name)") }
        // A few words are easily mistaken for another language, so only a confident guess beats the Mac's own.
        let guess = NLLanguageRecognizer()
        guess.processString(text)
        let best = guess.languageHypotheses(withMaximum: 1).first
        let source = best.map { $0.value > 0.75 } == true ? Locale.Language(identifier: best!.key.rawValue) : Locale.current.language
        if source.languageCode == target.languageCode { return .failed("That already looks like \(name.capitalized)") }
        switch await store.status(from: source, to: target) {
        case .installed: break
        case .supported: return .failed("Download \(name.capitalized) first in System Settings > General > Language & Region > Translation Languages. It then works without the internet")
        default: return .failed("macOS can't translate this to \(name.capitalized)")
        }
        do {
            let result = try await TranslationSession(installedSource: source, target: target).translate(text).targetText
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result, forType: .string)
            return .list("In \(name.capitalized), and copied", [Suggestion(title: result, detail: "Return copies it", symbol: "character.bubble.fill", actions: [.tool(.copy(result, "it"))])])
        } catch { return .failed("It couldn't be translated: \(error.localizedDescription)") }
    }
}

// MARK: - Calendar

/// Reads events and adds the ones asked for. It never changes or deletes any.
@MainActor
final class Events: ObservableObject {
    static let shared = Events()
    struct Item: Identifiable, Hashable { var id: String; var title: String; var when: String; var link: URL?; var color: NSColor? }
    @Published private(set) var items: [Item] = []
    private let store = EKEventStore()

    static var isAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static let needsPermission = "Allow Lily to use your calendar in System Settings > Privacy & Security > Calendars"

    func ask() async -> Bool {
        if Events.isAllowed { return true }
        let ok = (try? await store.requestFullAccessToEvents()) ?? false
        if ok { refresh() }
        return ok
    }

    func refresh() {
        guard Events.isAllowed else { items = []; return }
        let now = Date(), calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: now)) ?? now
        items = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { $0.endDate > now && $0.status != .canceled }.sorted { $0.startDate < $1.startDate }.prefix(10).enumerated().map { n, e in
                let day = calendar.isDateInToday(e.startDate) || e.startDate < now ? "" : calendar.isDateInTomorrow(e.startDate) ? "Tomorrow " : e.startDate.formatted(.dateTime.weekday(.abbreviated)) + " "
                let time = e.isAllDay ? (day.isEmpty ? "All day" : "all day") : e.startDate <= now ? "Now, until \(e.endDate.formatted(date: .omitted, time: .shortened))" : e.startDate.formatted(date: .omitted, time: .shortened)
                return Item(id: "\(n)|\(e.eventIdentifier ?? "")", title: e.title ?? "Untitled", when: day + time,
                            link: Interpreter.meetingLink([e.url?.absoluteString, e.location, e.notes]), color: e.calendar?.color)
            }
    }

    private func events(_ from: Date, _ to: Date) -> [EKEvent] {
        store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil)).filter { $0.status != .canceled }.sorted { $0.startDate < $1.startDate }
    }

    func run(_ job: CalendarJob) async -> Outcome {
        guard await ask() else { return .failed(Events.needsPermission) }
        let now = Date(), calendar = Calendar.current
        func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
        switch job {
        case .join:
            // One that runs now, or starts within the day. The one that starts closest to now comes first.
            let near = events(now.addingTimeInterval(-60), now.addingTimeInterval(86400)).filter { !$0.isAllDay && $0.endDate > now }
            let links = near.compactMap { e in Interpreter.meetingLink([e.url?.absoluteString, e.location, e.notes]).map { (e, $0) } }
            guard let (e, link) = links.min(by: { abs($0.0.startDate.timeIntervalSince(now)) < abs($1.0.startDate.timeIntervalSince(now)) }) else { return .failed("No meeting with a video link in the next 24 hours") }
            guard NSWorkspace.shared.open(link) else { return .failed("The link of \(e.title ?? "that meeting") didn't open") }
            return .done("Joining \(e.title ?? "the meeting")")
        case .next:
            guard let e = events(now, now.addingTimeInterval(14 * 86400)).first(where: { $0.startDate > now && !$0.isAllDay }) else { return .done("Nothing in the next two weeks") }
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: e.startDate)).day ?? 0
            let minutes = Int(e.startDate.timeIntervalSince(now) / 60)
            return .done("\(e.title ?? "Untitled") " + (minutes < 60 ? "in \(max(minutes, 1)) minute\(minutes <= 1 ? "" : "s")" : "\(CalendarJob.name(days)) at \(time(e.startDate))"))
        case .day(let n):
            guard let day = calendar.date(byAdding: .day, value: n, to: calendar.startOfDay(for: now)), let end = calendar.date(byAdding: .day, value: 1, to: day) else { return .failed("I don't know that day") }
            let found = events(day, end)
            let name = CalendarJob.name(n)
            guard !found.isEmpty else { return .done("Nothing is on your calendar \(name)") }
            let rows = found.prefix(12).map { e in Card.Row(symbol: "calendar", title: e.title ?? "Untitled", detail: e.isAllDay ? "All day" : "\(time(e.startDate)) to \(time(e.endDate))") }
            Speaker.shared.say("\(found.count == 1 ? "One thing" : "\(found.count) things") \(name). " + found.prefix(5).map { "\($0.title ?? "Untitled")" + ($0.isAllDay ? "" : " at \(time($0.startDate))") }.joined(separator: ", "))
            return Selection.show("", name.hasPrefix("on ") ? String(name.dropFirst(3)) : name.prefix(1).uppercased() + name.dropFirst(), rows)
        case .free(let n):
            guard let day = calendar.date(byAdding: .day, value: n, to: calendar.startOfDay(for: now)), let nine = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), let evening = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: day) else { return .failed("I don't know that day") }
            // The next full five minutes, because "free from 2:43" helps nobody.
            let soon = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 300).rounded(.up) * 300), from = max(nine, n == 0 ? soon : nine)
            guard from < evening else { return .done("The day is nearly over. Ask about tomorrow") }
            let all = events(from, evening), busy = all.filter { !$0.isAllDay && $0.availability != .free }, name = CalendarJob.name(n)
            let more = all.first { $0.isAllDay }.map { ". All day: \($0.title ?? "Untitled")" } ?? ""
            if busy.isEmpty { return .done("You're free \(name) from \(time(from)) to \(time(evening))\(more)") }
            let gaps = CalendarJob.gaps(busy.map { ($0.startDate, $0.endDate) }, from: from, to: evening)
            return .done(gaps.isEmpty ? "You have no free half hour \(name) before \(time(evening))\(more)" : "Free \(name): " + gaps.prefix(6).map { "\(time($0.0)) to \(time($0.1))" }.joined(separator: ", ") + more)
        case .freeAt(let at):
            let name = CalendarJob.name(calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: at)).day ?? 0)
            if let e = events(at, at.addingTimeInterval(60)).first(where: { !$0.isAllDay && $0.availability != .free }) { return .done("No, \(e.title ?? "something") is on \(name) until \(time(e.endDate))") }
            let next = events(at, at.addingTimeInterval(43200)).first { !$0.isAllDay && $0.startDate > at && calendar.isDate($0.startDate, inSameDayAs: at) }
            return .done("Yes, you're free \(name) at \(time(at))" + (next.map { ". \($0.title ?? "Something") starts at \(time($0.startDate))" } ?? ""))
        case .week(let n):
            guard let this = calendar.dateInterval(of: .weekOfYear, for: now), let start = calendar.date(byAdding: .weekOfYear, value: n, to: this.start), let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { return .failed("I don't know that week") }
            let found = events(max(start, n == 0 ? calendar.startOfDay(for: now) : start), end), name = n == 0 ? "this week" : "next week"
            guard !found.isEmpty else { return .done("Nothing \(n == 0 ? "more " : "")is on your calendar \(name)") }
            Speaker.shared.say("\(found.count == 1 ? "One thing" : "\(found.count) things") \(name)")
            return Selection.show(found.count > 20 ? "And \(found.count - 20) more" : "", name.prefix(1).uppercased() + name.dropFirst(), found.prefix(20).map { e in
                Card.Row(symbol: "calendar", title: e.title ?? "Untitled", detail: e.startDate.formatted(.dateTime.weekday(.wide).day()) + (e.isAllDay ? ", all day" : ", \(time(e.startDate)) to \(time(e.endDate))"))
            })
        case .find(let words):
            let key = words.lowercased()
            let hit = events(now, now.addingTimeInterval(180 * 86400)).first { e in
                e.endDate > now && ([e.title, e.location].compactMap { $0 } + (e.attendees ?? []).compactMap(\.name)).contains { $0.lowercased().contains(key) }
            }
            guard let e = hit else { return .failed("Nothing about \u{201C}\(words)\u{201D} is in your calendar for the next six months") }
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: e.startDate)).day ?? 0
            return .done("\(e.title ?? "Untitled") is \(CalendarJob.name(max(days, 0)))" + (e.isAllDay ? "" : " at \(time(e.startDate))") + (e.location.flatMap { $0.isEmpty || $0.contains("://") ? nil : ", \($0.split(whereSeparator: \.isNewline).joined(separator: ", "))" } ?? ""))
        case .add(let r, let seconds):
            guard let start = r.date else { return .failed("For when? Say \u{201C}schedule lunch on Friday at 1\u{201D}") }
            guard r.hasTime ? start > now : start >= calendar.startOfDay(for: now) else { return .failed("That time has already passed: \(r.when())") }
            guard let home = store.defaultCalendarForNewEvents else { return .failed("Open Calendar once and make a calendar first") }
            let end = r.hasTime ? start.addingTimeInterval(seconds) : start
            let clash = r.hasTime ? events(start, end).first { !$0.isAllDay && $0.startDate < end && $0.endDate > start } : nil
            let e = EKEvent(eventStore: store)
            e.title = r.title; e.calendar = home; e.startDate = start; e.endDate = end; e.isAllDay = !r.hasTime
            do { try store.save(e, span: .thisEvent, commit: true) } catch { return .failed("It couldn't be saved: \(error.localizedDescription)") }
            refresh()
            return .done("Added \(r.title), \(r.when())" + (clash.map { ". You also have \($0.title ?? "something") then" } ?? ""))
        }
    }

    /// What is left of today, for the briefing.
    func today() -> [Card.Row] {
        guard Events.isAllowed, let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) else { return [] }
        let now = Date()
        return store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil)).filter { $0.endDate > now && $0.status != .canceled }
            .sorted { $0.startDate < $1.startDate }.prefix(8).map { Card.Row(symbol: "calendar", title: $0.title ?? "Untitled", detail: $0.isAllDay ? "All day" : $0.startDate <= now ? "Now" : $0.startDate.formatted(date: .omitted, time: .shortened)) }
    }

    func list() async -> Outcome {
        guard await ask() else { return .failed(Events.needsPermission) }
        refresh()
        if items.isEmpty { return .done("Nothing in the next 7 days") }
        let app = AppEntry(name: "Calendar", path: "/System/Applications/Calendar.app")
        return .list("The next 7 days", items.map {
            Suggestion(title: $0.title, detail: $0.when + ($0.link == nil ? "" : ". Return joins"), symbol: $0.link == nil ? "calendar" : "video.fill",
                       actions: [$0.link.map { .openURL($0) } ?? .openApp(app)], key: $0.id)
        })
    }
}

// MARK: - Screenshots

enum Screenshots {
    static func recent(_ count: Int) async -> [String] {
        let (code, text) = await Runner.process("/usr/bin/mdfind", ["-onlyin", NSHomeDirectory(), "kMDItemIsScreenCapture == 1"], limit: 10)
        guard code == 0 else { return [] }
        let dated = text.split(separator: "\n").map(String.init).compactMap { path -> (String, Date)? in
            guard let d = (try? FileManager.default.attributesOfItem(atPath: path))?[.creationDate] as? Date else { return nil }
            return (path, d)
        }
        return dated.sorted { $0.1 > $1.1 }.prefix(count).map(\.0)
    }

    static func small(_ path: String) async -> NSImage? {
        await Task.detached(priority: .utility) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 240,
                                                                   kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
        }.value.map { NSImage(cgImage: $0, size: .zero) }
    }
}

@MainActor
final class ShotShelf: ObservableObject {
    static let shared = ShotShelf()
    struct Shot: Identifiable { var id: String; var picture: NSImage? }
    @Published private(set) var shots: [Shot] = []

    func refresh() async {
        let paths = await Screenshots.recent(4)
        if paths == shots.map(\.id) { return }
        var new: [Shot] = []
        for p in paths { new.append(Shot(id: p, picture: await Screenshots.small(p))) }
        shots = new
    }
}

// MARK: - Windows

/// Moves and finds other apps' windows through Accessibility.
@MainActor
enum Windows {
    private static func windows(of pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        return GuardedInput.read(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    }
    private static func title(_ w: AXUIElement) -> String { GuardedInput.read(w, kAXTitleAttribute) as? String ?? "" }

    static func list(_ query: String) -> Outcome {
        guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
        let words = query.lowercased().split(separator: " ")
        var found: [Suggestion] = []
        for app in AppCatalog.runningApps {
            guard let name = app.localizedName else { continue }
            for (n, w) in windows(of: app.processIdentifier).enumerated() where GuardedInput.read(w, kAXRoleAttribute) as? String == kAXWindowRole {
                let t = title(w)
                if t.isEmpty || !words.allSatisfy({ (name + " " + t).lowercased().contains($0) }) { continue }
                found.append(Suggestion(title: t, detail: name, symbol: "macwindow", actions: [.tool(.raise(app.processIdentifier, n, t))], key: "\(app.processIdentifier)|\(n)"))
            }
        }
        if found.isEmpty { return .failed(query.isEmpty ? "No windows are open" : "No window matches \u{201C}\(query)\u{201D}") }
        return .list("Return switches to one", Array(found.prefix(12)))
    }

    /// The window in front and the one used before it change places. Two of the same app count as well.
    static func swap() -> Outcome {
        guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
        guard let app = GuardedInput.frontApp() else { return .failed("No window is in front") }
        let mine = standing(app.processIdentifier)
        guard let one = mine.first, let a = frame(one) else { return .failed("No window is in front") }
        // From front to back, as they lie on the screen.
        let order = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).filter { $0[kCGWindowLayer as String] as? Int == 0 }.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t }
        var two: AXUIElement?
        for pid in order where pid != ProcessInfo.processInfo.processIdentifier && pid != app.processIdentifier { if let w = standing(pid).first { two = w; break } }
        // Beside each other in one app, that is the pair that is meant.
        if mine.count > 1, let f = frame(mine[1]), f.intersection(a).width < 20 || two == nil { two = mine[1] }
        guard let two, let b = frame(two) else { return .failed("There is only one window") }
        return set(one, b) && set(two, a) ? .done("") : .failed("They couldn't be moved")
    }

    static func raise(_ pid: pid_t, _ index: Int, _ wanted: String) -> Outcome {
        guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
        let all = windows(of: pid)
        // Windows change order, so the title decides and the position only breaks ties.
        guard let w = all.indices.contains(index) && title(all[index]) == wanted ? all[index] : all.first(where: { title($0) == wanted }) else { return .failed("That window is gone") }
        AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        NSRunningApplication(processIdentifier: pid)?.activate()
        return .done("")
    }

    /// Where every window on show is now.
    static func frames(only app: NSRunningApplication? = nil) -> [(AXUIElement, CGRect)] {
        guard AXIsProcessTrusted() else { return [] }
        return (app.map { [$0] } ?? AppCatalog.runningApps.filter { !$0.isHidden }).flatMap { windows(of: $0.processIdentifier) }.compactMap { w in frame(w).map { (w, $0) } }
    }

    static func move(_ place: WindowPlace) -> Outcome {
        guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
        guard let app = GuardedInput.frontApp() else { return .failed("No window is in front") }
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 1)
        guard let v = GuardedInput.read(e, kAXFocusedWindowAttribute) ?? GuardedInput.read(e, kAXMainWindowAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else {
            return .failed("\(app.localizedName ?? "That app") has no window to move")
        }
        let w = v as! AXUIElement
        if GuardedInput.read(w, "AXFullScreen") as? Bool == true { return .failed("That window is full screen. Leave full screen first") }
        guard let old = frame(w) else { return .failed("That window can't be moved") }
        guard let new = place.frame(for: old, in: areas()) else { return .failed("There is only one display") }
        return set(w, new) ? .done("Moved \(app.localizedName ?? "the window")") : .failed("That window can't be moved")
    }

    /// The usable part of each display, measured from the top left like windows are.
    static func areas() -> [CGRect] {
        guard let main = NSScreen.screens.first else { return [] }
        return NSScreen.screens.map { CGRect(x: $0.visibleFrame.minX, y: main.frame.maxY - $0.visibleFrame.maxY, width: $0.visibleFrame.width, height: $0.visibleFrame.height) }
    }
    static func frame(_ w: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let p = GuardedInput.read(w, kAXPositionAttribute), let s = GuardedInput.read(w, kAXSizeAttribute), CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
              AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
    static func set(_ w: AXUIElement, _ new: CGRect) -> Bool {
        var o = new.origin, z = new.size
        guard let position = AXValueCreate(.cgPoint, &o), let extent = AXValueCreate(.cgSize, &z) else { return false }
        // Size, place, size: a window near an edge refuses to grow until it has moved.
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, extent)
        let moved = AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, extent)
        return moved == .success
    }
    /// Ordinary windows that can be seen, the front one first.
    static func standing(_ pid: pid_t) -> [AXUIElement] {
        windows(of: pid).filter { GuardedInput.read($0, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole && GuardedInput.read($0, kAXMinimizedAttribute) as? Bool != true && GuardedInput.read($0, "AXFullScreen") as? Bool != true }
    }
    /// Opens the app if needed, or shows it again, and waits until it has a window.
    static func ready(_ app: URL) async -> pid_t? {
        guard let running = try? await NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) else { return nil }
        running.unhide()
        for _ in 0..<30 {
            if !standing(running.processIdentifier).isEmpty { return running.processIdentifier }
            if let small = windows(of: running.processIdentifier).first(where: { GuardedInput.read($0, kAXMinimizedAttribute) as? Bool == true }) { AXUIElementSetAttributeValue(small, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return nil
    }
    static func front(_ w: AXUIElement, _ pid: pid_t) {
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        NSRunningApplication(processIdentifier: pid)?.activate()
    }
}

// MARK: - Bookmarks

/// Reads the bookmark files of Chrome and similar browsers, and Firefox. Safari's needs Full Disk Access, so it is left out.
enum Bookmarks {
    static func search(_ query: String) async -> [Bookmark] {
        await Task.detached(priority: .userInitiated) { Array(Bookmark.search(all(), query).prefix(10)) }.value
    }

    private static func all() -> [Bookmark] {
        let fm = FileManager.default, support = NSHomeDirectory() + "/Library/Application Support/"
        var found: [Bookmark] = []
        for folder in ["Google/Chrome", "Chromium", "BraveSoftware/Brave-Browser", "Microsoft Edge", "Vivaldi", "com.operasoftware.Opera", "Arc/User Data"] {
            let root = support + folder
            for profile in [""] + ((try? fm.contentsOfDirectory(atPath: root)) ?? []).filter({ $0 == "Default" || $0.hasPrefix("Profile ") }).sorted() {
                if let data = fm.contents(atPath: root + "/" + profile + "/Bookmarks") { found += Bookmark.chromium(data) }
            }
        }
        for profile in (try? fm.contentsOfDirectory(atPath: support + "Firefox/Profiles")) ?? [] { found += firefox(support + "Firefox/Profiles/" + profile + "/places.sqlite") }
        return found
    }

    private static func firefox(_ path: String) -> [Bookmark] {
        guard FileManager.default.fileExists(atPath: path), let safe = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return [] }
        var db: OpaquePointer?, query: OpaquePointer?, found: [Bookmark] = []
        defer { sqlite3_finalize(query); sqlite3_close(db) }
        // "immutable" reads the file without locking it, even while Firefox is open.
        guard sqlite3_open_v2("file:\(safe)?immutable=1", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
              sqlite3_prepare_v2(db, "SELECT b.title, p.url FROM moz_bookmarks b JOIN moz_places p ON p.id = b.fk WHERE b.type = 1 LIMIT 20000", -1, &query, nil) == SQLITE_OK else { return [] }
        while sqlite3_step(query) == SQLITE_ROW {
            guard let u = sqlite3_column_text(query, 1) else { continue }
            found.append(Bookmark(name: sqlite3_column_text(query, 0).map { String(cString: $0) } ?? "", url: String(cString: u)))
        }
        return found
    }
}

// MARK: - Their widgets

struct CalendarPanel: View {
    @ObservedObject var model: BarModel
    @ObservedObject var events: Events

    var body: some View {
        HUDPanel(model: model, title: "Calendar") {
            if !Events.isAllowed {
                Button("Show my events here") { Task { if await !events.ask() { model.show(Events.needsPermission, error: true) } } }.buttonStyle(.plain).font(.system(size: 13))
            } else if events.items.isEmpty {
                Text("Nothing in the next 7 days").font(.system(size: 13)).opacity(0.8)
            }
            ForEach(events.items.prefix(4)) { e in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5).fill(e.color.map { Color(nsColor: $0) } ?? model.theme.accentColor).frame(width: 3, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.title).font(.system(size: 13, weight: .medium))
                        Text(e.when).font(.system(size: 11)).opacity(0.8)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 4)
                    if let link = e.link {
                        Button("Join") { model.run(model.interpreter.describe([.openURL(link)])) }.buttonStyle(.plain).font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(model.theme.accentTextColor).accessibilityLabel("Join \(e.title)")
                    }
                }
            }
        }
        .task {
            while !Task.isCancelled { events.refresh(); try? await Task.sleep(nanoseconds: 120_000_000_000) }
        }
    }
}

struct ScreenshotsPanel: View {
    @ObservedObject var model: BarModel
    @ObservedObject var shelf: ShotShelf

    var body: some View {
        HUDPanel(model: model, title: "Screenshots") {
            if shelf.shots.isEmpty { Text("None yet. Type \u{201C}screenshot\u{201D} to take one").font(.system(size: 13)).opacity(0.8) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(shelf.shots) { s in
                    Button { model.run(Tools.file(s.id)) } label: {
                        Color.black.opacity(0.25).frame(height: 68).overlay {
                            if let p = s.picture { Image(nsImage: p).resizable().scaledToFill() } else { Image(systemName: "photo").opacity(0.6) }
                        }
                        .clipped().contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help((s.id as NSString).lastPathComponent).accessibilityLabel((s.id as NSString).lastPathComponent)
                }
            }
        }
        .task {
            while !Task.isCancelled { await shelf.refresh(); try? await Task.sleep(nanoseconds: 60_000_000_000) }
        }
    }
}

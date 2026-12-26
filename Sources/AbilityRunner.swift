import AppKit
import Speech
import SwiftUI

/// Does what Abilities.swift describes.
@MainActor
enum Abilities {
    static func run(_ a: Ability) async -> Outcome {
        let model = BarModel.shared
        // These leave the interface away but are often one of many, so it goes on listening.
        switch a {
        case .type, .press, .scratch, .pointer, .menu, .menuPath, .place, .halt, .edit, .lastApp, .findOnPage: model.staysAwayListening = true
        default: break
        }
        switch a {
        case .showNumbers: return await NumberOverlay.numbers()
        case .showGrid: return await NumberOverlay.grid()
        case .followUp(let on): model.change { $0.followsUp = on }; return .done(on ? "I'll listen on after each spoken command" : "Say my name before each command")
        case .small(let on): model.change { $0.smallWhenCalled = on }; return .done(on ? "I'll stay small when you call me" : "I'll show everything when you call me")
        case .thanks: return .done("Any time")
        case .menu(let q): return await Menus.choose(q)
        case .menuPath(let path, let pid): return await Menus.press(path, pid)
        case .teach(let t): return model.learn(t)
        case .money(let m): return await Money.convert(m)
        case .weather(let w): return await Sky.answer(w)
        case .timer(let t): return Timers.shared.run(t)
        case .mac(let m): return await MacSwitches.run(m)
        case .clock(let c):
            if let z = WorldClock.zone(c) { return .done(WorldClock.answer(c, z)) }
            return await Sky.clock(c)
        case .song:
            await SpotifyApp.shared.refresh()
            switch SpotifyApp.shared.state {
            case .playing(let n): return .done("\(n.title) by \(n.artist)")
            case .closed where !AppleMusic.isOpen: return .failed("Neither Spotify nor Music is open. I can only name what plays there")
            case .refused, .needsPermission: return .failed("I need permission to ask Spotify. Say \u{201C}spotify next\u{201D} once, and macOS will ask you")
            default:
                guard AppleMusic.isOpen else { return .failed("Nothing is playing on Spotify") }
                let (name, code) = await AppleMusic.ask(AppleMusic.song)
                if let name, !name.isEmpty { return .done(name) }
                return .failed(code == -1743 ? AppleMusic.refused : "Nothing is playing that I can name")
            }
        case .again: return .failed("There is nothing to do again yet")
        case .guide(let topic):
            let found = Guide.find(topic)
            if found.isEmpty { return .failed("I don't know anything about \u{201C}\(topic)\u{201D}. Say \u{201C}what can I say\u{201D} for some ideas") }
            return .list(topic.isEmpty ? "Some things to say. Add a topic for more, such as \u{201C}what can I say about windows\u{201D}" : "About \(topic). Return puts one in the box", found.prefix(9).map {
                Suggestion(title: $0.say, detail: $0.does, symbol: "lightbulb.fill", actions: [.tool(.ability(.tryOut($0.say)))], key: "guide" + $0.say)
            })
        case .guideIn(let wanted):
            let name = wanted.isEmpty ? GuardedInput.frontApp()?.localizedName ?? "" : wanted
            guard !name.isEmpty else { return .failed("No app is in front") }
            // Commands made for this app come first.
            var all: [(say: String, does: String)] = []
            for c in BarModel.shared.store.commands where c.command.app != nil && c.command.fits(name) && all.count < 4 {
                if let p = c.command.phrases.first { all.append((p.replacingOccurrences(of: "{query}", with: "\u{2026}"), c.command.name)) }
            }
            for say in Guide.here(name) { all.append((say, Guide.all.first(where: { $0.say == say })?.does ?? "")) }
            let rows: [Suggestion] = all.prefix(9).map { row in
                Suggestion(title: row.say, detail: row.does, symbol: "lightbulb.fill", actions: [.tool(.ability(.tryOut(row.say)))], key: "guide" + row.say)
            }
            return .list("In \(name). Return puts one in the box", rows)
        case .tryOut: return .done("")
        case .list(.keep(let copied, let name)):
            var text = ""
            if copied {
                let board = NSPasteboard.general
                if ClipList.isPrivate((board.types ?? []).map(\.rawValue)) { return .failed("What you copied is marked as private, so I don't write it down") }
                text = board.string(forType: .string) ?? ""
            } else {
                switch await Selection.selected() {
                case .success(let t): text = t
                case .failure(let why): return why.permission ? Clicker.askForPermission() : .failed(why.text)
                }
            }
            // Each thing has one line, so several lines become one note, but several things on a list.
            let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !lines.isEmpty else { return .failed("There is no text on the clipboard") }
            guard text.count <= 5000 else { return .failed("That is too long for a note") }
            return Lists.run(.add(name == ListRequest.notes ? [lines.joined(separator: " ")] : lines, name))
        case .list(let l): return Lists.run(l)
        case .place(let p): return await Layouts.place(p)
        case .layout(let l): return await Layouts.run(l)
        case .edit(let j): return await Editor.run(j)
        case .lastApp: return await LastApp.shared.back()
        case .write(let j): return await Writer.run(j)
        case .pointer(let m): return await Pointer.shared.run(m)
        case .halt:
            // The ringing already ended when this was heard.
            let moved = Pointer.shared.halt(), spoke = Speaker.shared.isSpeaking
            Speaker.shared.stop()
            return .done(moved || spoke ? "" : "Stopped")
        case .update: return await Updates.check()
        case .selection(let j): return await Selection.run(j)
        case .about(let t): return await Encyclopedia.answer(t)
        case .ask(let t):
            guard let a = model.interpreter.search(t, in: model.settings.defaultSearch) else { return .failed("No search place is set") }
            return await Runner.run([a], interpreter: model.interpreter).first ?? .done("")
        case .calendar(let j): return await Events.shared.run(j)
        case .findOnPage(let t):
            let o = await Typist.press(KeyChord(key: .letter("f"), modifiers: .command), times: 1)
            guard case .done = o else { return o }
            try? await Task.sleep(nanoseconds: 250_000_000)
            return await Typist.type(t)
        case .file(let j): return await FileRunner.run(j)
        case .later(.add(let c, let s)): return Later.shared.add(c, s)
        case .later(.every(let s, let c, let t)): return Later.shared.every(s, c, says: t)
        case .later(.stop(let c)): return Later.shared.stop(c)
        case .later(.cancel(let c)): return Later.shared.cancel(c)
        case .check(let j): return await CheckRunner.run(j)
        case .only(let app):
            let out = await Runner.run(.openApp(app), interpreter: model.interpreter)
            if case .failed = out { return out }
            for a in AppCatalog.runningApps where a.bundleURL?.path != app.path && a != .current { a.hide() }
            return .done("")
        case .look(let j):
            switch j {
            case .theme(let id): model.change { $0.theme = id; $0.followsSeasons = false }; return .done("How do I look?")
            case .color(_, let hex): model.change { $0.customColor = hex; $0.theme = "custom"; $0.followsSeasons = false }; return .done("How do I look?")
            case .seasons(let on): model.change { $0.followsSeasons = on }; return .done(on ? "I'll change with the seasons" : "I'll keep one theme")
            case .list: return .list("Return puts one on. You can also say \u{201C}make yourself blue\u{201D}", Theme.all.map { t in
                Suggestion(title: t.name, detail: t.isDark ? "Dark" : "Light", symbol: t.isDark ? "moon.fill" : "sun.max.fill", actions: [.tool(.ability(.look(.theme(t.id))))], key: "theme" + t.id)
            })
            }
        case .insert(let j):
            if let t = j.text(Date(), facts: Lists.items(KeepJob.list)) { return await Typist.type(t) }
            guard case .mine(let w) = j else { return .failed("I can't tell") }
            return .failed("I don't know \(Facts.turned(w)). Say \u{201C}remember that \(w) is\u{2026}\u{201D} once, and then I can type it")
        case .missionControl:
            model.hide(); model.staysAway = true
            do { _ = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"), configuration: NSWorkspace.OpenConfiguration()); return .done("") } catch { return .failed("Mission Control didn't open") }
        case .selfInfo(let j):
            let name = model.settings.names.first ?? "Lily", v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
            switch j {
            case .recording: return .done("No. I listen for my name on this Mac and nothing is kept as a recording. What you say after that is turned into text on this Mac too, if it can do that for the language. If not, Apple does it when you press the microphone")
            case .privacy: return .done("There is no account and no server of mine. Searches go to the sites you search, and questions about the weather, money or facts go to the site that answers them, without your name")
            case .maker: return .done("I'm Lily, a helper for the Mac. My code is on GitHub for anyone to read")
            case .version: return .done(v.isEmpty ? "I can't tell" : "Lily \(v)")
            case .languages: return .done("I understand commands in English. I can write down and translate many more: say \u{201C}dictate in Spanish\u{201D} or \u{201C}translate good morning to French\u{201D}")
            case .dark: return .done(NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? "Dark mode is on" : "Dark mode is off")
            case .volume:
                guard let n = Sound.volume else { return .failed("This speaker doesn't tell its volume") }
                return .done(Sound.isMuted ? "The sound is muted" : "The volume is at \(Int((n * 100).rounded()))%")
            case .wake: return .done("Call me \(name)")
            }
        case .trigger(let j): return TriggerKeeper.shared.run(j)
        case .choice(let j): return .done(j.answer())
        case .focusWithout(let apps, let s):
            model.startFocus(s, without: apps.map(\.name))
            return .done("Focusing for \(Interpreter.clock(s)). \(ListRequest.join(apps.map(\.name))) \(apps.count == 1 ? "stays" : "stay") hidden until then")
        case .focusLeft:
            guard let end = model.focusEnd else { return .done("No focus session is running") }
            return .done("\(Span.words(max(end.timeIntervalSinceNow.rounded(), 1))) of focus left")
        case .relaunch(let app):
            let old = AppCatalog.runningApps.filter { $0.bundleURL?.path == app.path }
            old.forEach { $0.terminate() }
            // An app that asks about unsaved work is left alone until it is answered.
            for _ in 0..<40 where old.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .milliseconds(250)) }
            guard old.allSatisfy(\.isTerminated) else { return .failed("\(app.name) hasn't closed. It may be asking you something. If it is stuck, say \u{201C}force quit \(app.name)\u{201D}") }
            let out = await Runner.run(.openApp(app), interpreter: model.interpreter)
            if case .failed = out { return out }
            return .done(old.isEmpty ? "\(app.name) wasn't open, so I opened it" : "Restarted \(app.name)")
        case .beside(let app):
            guard let front = GuardedInput.frontApp(), let name = front.localizedName, let path = front.bundleURL?.path else { return .failed("No app is in front") }
            guard path != app.path else { return .failed("\(app.name) is already in front") }
            return await Layouts.place([AppPlace(app: app, place: .right), AppPlace(app: AppEntry(name: name, path: path), place: .left)])
        case .own(let j):
            let all = model.store.commands
            switch j {
            case .list:
                guard !all.isEmpty else { return .done("You have no commands of your own yet. Say \u{201C}when I say study time, open Notes and Safari\u{201D}") }
                return .list("Your own commands. Return runs one", all.prefix(20).map { c in
                    Suggestion(title: c.command.name, detail: OwnJob.words(c.command), symbol: "text.badge.star", actions: [c.command.phrases.contains { $0.contains("{query}") } ? .tool(.ability(.tryOut(Teaching.plain(c.command.phrases[0]).replacingOccurrences(of: "\u{2026}", with: "")))) : .runCommand(c, query: "")], key: "own" + c.file)
                })
            case .explain(let name):
                if let c = OwnJob.find(name, all) { return .done("\(c.command.name): \(OwnJob.words(c.command))") }
                guard let a = model.interpreter.parse(name), !a.contains(where: { if case .notFound = $0 { return true }; return false }) else { return .failed("\u{201C}\(name)\u{201D} means nothing to me yet. Say \u{201C}when I say \(name), \u{2026}\u{201D} to teach me") }
                return .done("\u{201C}\(name)\u{201D}: \(model.interpreter.describe(a).title)")
            case .rename(let old, let new):
                guard let c = OwnJob.find(old, all) else { return .failed("You have no command called \(old)") }
                guard Interpreter.squash(new).count >= 2 else { return .failed("That name is too short") }
                if let other = OwnJob.find(new, all), other.file != c.file, Interpreter.squash(other.command.name) == Interpreter.squash(new) { return .failed("You already have a command called \(other.command.name)") }
                let next = OwnJob.renamed(c.command, to: new)
                do { _ = try model.store.save(next, file: c.file) } catch { return .failed("Couldn't save it: \(error.localizedDescription)") }
                model.refresh()
                return .done("It is called \(next.name) now")
            }
        case .swap: return Windows.swap()
        case .greeting(let t): return .done(t)
        case .openIn(let url, let app):
            var to = url
            if to == nil {
                guard let front = GuardedInput.frontApp(), front.bundleIdentifier != "com.apple.finder" else { return await FileRunner.run(.openWith(app.name)) }
                guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
                if GuardedInput.isProtected(front.processIdentifier) { return .failed(GuardedInput.refusal) }
                to = await PageText.address(front.processIdentifier)
                if to == nil { return .failed("\(front.localizedName ?? "That app") doesn't tell me which page is open") }
            }
            guard let to else { return .failed("There is no page to open") }
            do { _ = try await NSWorkspace.shared.open([to], withApplicationAt: URL(fileURLWithPath: app.path), configuration: NSWorkspace.OpenConfiguration()) } catch { return .failed("\(app.name) couldn't open it: \(error.localizedDescription)") }
            return .done("")
        case .findPointer:
            model.hide()
            PointerFinder.show()
            return .done("")
        case .picture(let j): return await PictureRunner.run(j)
        case .link(let j): return await LinkRunner.run(j)
        case .video(let j): return await VideoRunner.run(j)
        case .speech(let j): return Speech.run(j)
        case .time(let j): return TimeKeeper.shared.run(j)
        case .holdToTalk(let on):
            guard on else { model.change { $0.talkShortcut = false }; return .done("That shortcut is off") }
            guard model.settings.talkShortcut || Hotkey.shared.isFree(49, 0x0800 | 0x0200) else { return .failed("Another app already uses Option + Shift + Space") }
            model.change { $0.talkShortcut = true }
            return .done("Hold Option + Shift + Space while you speak, and let go when you're done" + (model.settings.micOn ? "" : ". Turn the microphone on first"))
        case .keep(let j): return await KeepRunner.run(j)
        case .lines(let j): return await Selection.run(j)
        case .stay: return BarModel.shared.stay()
        case .newName(let n):
            let names = BarModel.shared.settings.names
            if Interpreter.spellings(of: names).contains(Interpreter.squash(n)) { return .done("I already answer to \(n)") }
            guard names.count < 6 else { return .failed("I have enough names. Take one off in Settings first") }
            BarModel.shared.change { $0.otherNames = ($0.otherNames.isEmpty ? "" : $0.otherNames + ", ") + n }
            return .done("I answer to \(n) now, and still to \(ListRequest.join(names))")
        case .lesson(let j): return BarModel.shared.lesson.do(j).map { .done($0) } ?? .failed("No lesson is going on. Say \u{201C}start the lesson\u{201D}")
        case .sounds(let on):
            BarModel.shared.change { $0.sounds = on }
            if on { BarModel.shared.chime(good: true) }
            return .done(on ? "You'll hear this when I'm listening" : "I'll listen without a sound")
        case .takeBack: return await TakeBack.run()
        case .privateWindow:
            let name = GuardedInput.frontApp()?.bundleIdentifier ?? ""
            // Pressed anywhere else, these keys would do something different.
            let chrome = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "company.thebrowser.Browser", "org.chromium.Chromium", "com.apple.Safari"]
            guard chrome.contains(name) || name == "org.mozilla.firefox" else { return .failed("Open your browser first, then say it again") }
            return await Typist.press(.command(name == "org.mozilla.firefox" ? "p" : "n", .shift), times: 1)
        case .find(let j): return await j.run()
        case .color: return await Eyedropper.pick()
        case .watch(let j): return Watcher.shared.run(j)
        case .paste(let j): return await Clipboard.shared.paste(j)
        case .reminders(.list): return await Reminders.list()
        case .reminders(.done(let t)): return await Reminders.finish(t)
        case .sayAgain:
            guard !Speaker.last.isEmpty else { return .failed("I haven't said anything yet") }
            let t = Speaker.last
            Speaker.shared.say(t, always: true)
            BarModel.shared.show(t, error: false)
            return .done("")
        case .sound(let j): return Sound.run(j)
        case .people(let j): return await People.run(j)
        case .others(let a, let c): return OtherApps.run(a, closing: c)
        case .code(let j): return await CheckRunner.run(j)
        case .password(let n): return CheckRunner.password(n)
        case .later(.list): return Later.shared.list()
        case .wait(let s):
            try? await Task.sleep(nanoseconds: UInt64(s * 1e9))
            return .done("")
        case .checkup: return Checkup.run()
        case .speak(let t):
            Speaker.shared.say(t, always: true)
            if !model.active { VoicePill.reply(t, problem: false) }
            return .done(model.active ? t : "")
        case .polish(let on):
            if on, let why = Brain.why { return .failed(why) }
            model.change { $0.polishes = on }
            return .done(on ? "I'll tidy up what you dictate" : "I'll type what you dictate as you say it")
        case .routine(.add(let command, let hour, let minute, let days)):
            guard model.settings.routines.count < 50 else { return .failed("That is as many routines as I can keep") }
            let r = Routine(command: command, hour: hour, minute: minute, days: days)
            if model.settings.routines.contains(where: { $0.command.lowercased() == command.lowercased() && $0.hour == hour && $0.minute == minute && $0.days == days }) { return .done("That is a routine already") }
            model.change { $0.routines.append(r) }
            // Typing, clicking and scripts with nobody there need a tick by hand.
            let careful = model.interpreter.parse(command)?.contains(where: \.isPowerful) ?? false
            return .done("\(RoutineJob.when(days).prefix(1).uppercased() + RoutineJob.when(days).dropFirst()) at \(r.time): \(command)." + (careful ? " Allow it to run by itself in Settings > Automatic first" : ""))
        case .routine(.remove(let words)):
            let key = Interpreter.squash(words), found = model.settings.routines.filter { let c = Interpreter.squash($0.command); return !key.isEmpty && (c.contains(key) || key.contains(c)) }
            guard let r = found.first else { return .failed("No routine does \u{201C}\(words)\u{201D}. Say \u{201C}routines\u{201D} to see them") }
            guard found.count == 1 else { return .failed("\(found.count) routines fit that. Delete the right one in Settings > Automatic") }
            model.change { $0.routines.removeAll { $0.id == r.id } }
            return .done("Deleted the routine \u{201C}\(r.command)\u{201D}")
        case .page(let j): return await PageText.run(j)
        case .music(.use(let apple)):
            model.change { $0.usesAppleMusic = apple }
            return .done("\u{201C}Play\u{201D} now means \(apple ? "your library in Apple Music" : "Spotify")")
        case .music(.play(let words, let list)): return await AppleMusic.play(words, playlist: list)
        case .rest(let s): return model.rest(for: s)
        case .shortcut(let j):
            let (listed, all) = await Runner.process("/usr/bin/shortcuts", ["list"], limit: 15)
            guard listed == 0 else { return .failed("The Shortcuts app didn't answer") }
            let names = all.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !names.isEmpty else { return .failed("You have no shortcuts yet. Make one in Apple's Shortcuts app") }
            func offered(_ n: [String]) -> [Suggestion] { n.map { model.interpreter.describe([.tool(.ability(.shortcut(.run($0, input: ""))))]) } }
            guard case .run(let said, let input) = j else { return .list("Your shortcuts", offered(names.sorted { $0.localizedStandardCompare($1) == .orderedAscending })) }
            guard let name = ShortcutJob.pick(said, names) else {
                let word = said.lowercased().split(separator: " ").map(String.init)
                let near = names.filter { n in word.contains { $0.count > 2 && n.lowercased().contains($0) } }
                return near.isEmpty ? .failed("No shortcut is called \u{201C}\(said)\u{201D}. Say \u{201C}show my shortcuts\u{201D} to see them") : .list("Which one?", offered(near))
            }
            var arguments = ["run", name]
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("lily-\(UUID().uuidString).txt")
            defer { try? FileManager.default.removeItem(at: file) }
            if !input.isEmpty {
                do { try Data(input.utf8).write(to: file, options: .atomic) } catch { return .failed("The words couldn't be handed over") }
                arguments += ["--input-path", file.path]
            }
            let (code, text) = await Runner.process("/usr/bin/shortcuts", arguments)
            let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard code == 0 else { return .failed(answer.isEmpty ? "\(name) didn't finish" : String(answer.prefix(200))) }
            return .done(answer.isEmpty ? "\(name) is done" : String(answer.prefix(400)))
        case .words(let j):
            switch j {
            case .mean(let a, let b):
                guard model.settings.words.count < Vocabulary.most || model.settings.words[a.lowercased()] != nil else { return .failed("That is as many words as I can keep. Say \u{201C}my words\u{201D} to see them") }
                model.change { $0.words[a.lowercased()] = b }
                return .done("When I hear \u{201C}\(a)\u{201D}, I'll take it as \u{201C}\(b)\u{201D}")
            case .learn(let w):
                guard model.settings.words.count < Vocabulary.most else { return .failed("That is as many words as I can keep. Say \u{201C}my words\u{201D} to see them") }
                model.change { $0.words[w.lowercased()] = w }
                return .done("I'll listen for \u{201C}\(w)\u{201D}")
            case .forget(let w):
                let gone = model.settings.words.filter { $0.key == w.lowercased() || $0.value.lowercased() == w.lowercased() }.map(\.key)
                guard !gone.isEmpty else { return .failed("I haven't learned \u{201C}\(w)\u{201D}") }
                model.change { s in gone.forEach { s.words[$0] = nil } }
                return .done("Forgotten")
            case .show: SettingsWindow.show(tab: 1); return .done("")
            }
        case .homeCity(let c):
            model.change { $0.homeCity = c }
            return await Sky.answer(WeatherQuestion())
        case .type(let t): return await Typist.type(t)
        case .press(let k, let n, _): return await Typist.press(k, times: n)
        case .scratch: return await Typist.scratch()
        case .dictateIn(let said):
            let known = SFSpeechRecognizer.supportedLocales().map { $0.identifier.replacingOccurrences(of: "_", with: "-") }.sorted()
            guard let id = Tongue.find(said, Locale.current.identifier, known) else { return .failed("This Mac can't listen in \(said.capitalized)") }
            return model.startDictating(in: id)
        case .dictate(let on): return on ? model.startDictating() : { model.stopDictating(); return .done("Stopped dictating") }()
        }
    }
}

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
        case .thanks: return .done("You're welcome")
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
        case .tryOut: return .done("")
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

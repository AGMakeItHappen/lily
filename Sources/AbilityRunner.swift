import AppKit
import SwiftUI

/// Does what Abilities.swift describes.
@MainActor
enum Abilities {
    static func run(_ a: Ability) async -> Outcome {
        let model = BarModel.shared
        // These leave the interface away but are often one of many, so it goes on listening.
        switch a {
        case .type, .press, .scratch, .pointer, .menu, .menuPath, .place, .halt, .edit, .lastApp: model.staysAwayListening = true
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
            case .closed: return .failed("Spotify isn't open. I can only name what plays there")
            case .refused, .needsPermission: return .failed("I need permission to ask Spotify. Say \u{201C}spotify next\u{201D} once, and macOS will ask you")
            default: return .failed("Nothing is playing on Spotify")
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
        case .dictate(let on): return on ? model.startDictating() : { model.stopDictating(); return .done("Stopped dictating") }()
        }
    }
}

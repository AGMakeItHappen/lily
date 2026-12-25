import AppKit
import SwiftUI

/// Does what Abilities.swift describes.
@MainActor
enum Abilities {
    static func run(_ a: Ability) async -> Outcome {
        let model = BarModel.shared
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

import AppKit
import AVFoundation

@MainActor
enum Speech {
    static func run(_ job: SpeechJob) -> Outcome {
        let model = BarModel.shared, s = model.settings, voices = Speaker.voices
        func use(_ v: (String, String)) -> Outcome {
            model.change { $0.voice = v.0 }
            Speaker.shared.say("This is how I sound now", always: true)
            return .done("Voice: \(v.1)")
        }
        func speed(_ to: Double) -> Outcome {
            let new = (min(max(to, 0.3), 0.7) * 100).rounded() / 100
            if new == s.voiceSpeed { return .done(to > new ? "That is as fast as I go" : to < new ? "That is as slow as I go" : "This is my usual speed") }
            model.change { $0.voiceSpeed = new }
            Speaker.shared.say("This is how fast I speak now", always: true)
            return .done("")
        }
        switch job {
        case .faster: return speed(s.voiceSpeed + 0.07)
        case .slower: return speed(s.voiceSpeed - 0.07)
        case .normal: return speed(0.5)
        case .next:
            guard voices.count > 1 else { return .failed("This Mac has no other voice. Add some in System Settings > Accessibility > Spoken Content") }
            return use(voices[((voices.firstIndex { $0.0 == s.voice } ?? 0) + 1) % voices.count])
        case .named(let n):
            let key = Interpreter.squash(n)
            guard let v = voices.first(where: { Interpreter.squash($0.1).hasPrefix(key) }) ?? voices.first(where: { Interpreter.squash($0.1).contains(key) }) else { return .failed("There is no voice called \(n.capitalized) on this Mac. Say \u{201C}which voices do you have\u{201D}") }
            return use(v)
        case .list:
            return .list("Return uses one", voices.prefix(12).map { v in
                Suggestion(title: v.1, detail: v.0 == s.voice ? "In use" : "", symbol: "person.wave.2", actions: [.tool(.ability(.speech(.named(v.1))))], key: "voice" + v.0)
            })
        }
    }
}

/// Counts which app is in front while somebody is using the Mac.
@MainActor
final class TimeKeeper {
    static let shared = TimeKeeper()
    private var timer: Timer?, watching = false
    private var times = AppTimes(), loaded = false, unsaved = 0
    private var file: URL { BarModel.shared.store.root.appendingPathComponent("app-time.json") }
    private static let step = 15.0

    func update() {
        let on = BarModel.shared.settings.tracksTime
        if !on { if timer != nil { save() }; timer?.invalidate(); timer = nil; return }
        guard timer == nil else { return }
        load()
        if !watching {
            watching = true
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { TimeKeeper.shared.save() } }
        }
        let t = Timer(timeInterval: Self.step, repeats: true) { _ in MainActor.assumeIsolated { TimeKeeper.shared.count() } }
        t.tolerance = 3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let d = try? Data(contentsOf: file), let t = try? JSONDecoder().decode(AppTimes.self, from: d) { times = t }
    }
    func save() { unsaved = 0; if loaded { try? Store.encode(times).write(to: file, options: .atomic) } }

    /// How long nobody has touched anything.
    static var idle: Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }

    private func count() {
        // Two minutes without a touch may still be reading. After that nobody is there.
        guard Self.idle < 120, let app = GuardedInput.frontApp()?.localizedName else { return }
        times.add(app, Self.step, at: Date())
        unsaved += 1
        if unsaved >= 20 { save() }
    }

    func run(_ job: TimeJob) -> Outcome {
        let model = BarModel.shared
        load()
        let off = model.settings.tracksTime ? "" : ". Say \u{201C}keep track of my time\u{201D} and I'll count from then on"
        switch job {
        case .track(let on):
            model.change { $0.tracksTime = on }
            return .done(on ? "I'll count how long each app is in front. It stays on this Mac, for two weeks" : "I stopped counting. Say \u{201C}delete my app time\u{201D} to throw away what I have")
        case .clear:
            times = AppTimes()
            try? FileManager.default.removeItem(at: file)
            return .done("Deleted")
        case .app(let name, let w):
            let key = Interpreter.squash(name)
            guard let hit = times.total(w, now: Date()).first(where: { Interpreter.squash($0.app) == key }) ?? times.total(w, now: Date()).first(where: { Interpreter.squash($0.app).contains(key) })
            else { return .failed("I counted nothing for \(name) \(w.rawValue)\(off)") }
            return .done("\(AppTimes.words(hit.seconds)) in \(hit.app) \(w.rawValue)")
        case .top(let w):
            let all = times.total(w, now: Date())
            guard !all.isEmpty else { return .failed("I counted nothing \(w.rawValue)\(off)") }
            let sum = all.reduce(0) { $0 + $1.seconds }
            return .done("\(AppTimes.words(sum)) \(w.rawValue): " + all.prefix(4).map { "\($0.app) \(AppTimes.words($0.seconds))" }.joined(separator: ", "))
        }
    }
}

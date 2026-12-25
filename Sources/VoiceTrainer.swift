import AVFoundation
import Speech
import SwiftUI

/// The last few seconds of sound, in memory only, for comparing with how you say the name.
final class SoundWindow: @unchecked Sendable {
    private let lock = NSLock(), limit: Int
    private var kept: [Int16] = []
    private var on = false
    init(seconds: Double) { limit = Int(seconds * Double(VoiceSound.rate)) }

    func use(_ on: Bool) { lock.withLock { self.on = on; if !on { kept = [] } } }
    func clear() { lock.withLock { kept = [] } }
    var samples: [Int16] { lock.withLock { kept } }

    func add(_ buffer: CMSampleBuffer) {
        guard lock.withLock({ on }), let block = CMSampleBufferGetDataBuffer(buffer) else { return }
        let bytes = CMBlockBufferGetDataLength(block)
        var new = [Int16](repeating: 0, count: bytes / 2)
        guard !new.isEmpty, CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: new.count * 2, destination: &new) == noErr else { return }
        add(new)
    }

    func add(_ new: [Int16]) {
        lock.withLock {
            guard on else { return }
            kept += new
            if kept.count > limit { kept.removeFirst(kept.count - limit) }
        }
    }
}

/// Asks for the names a few times and learns how they sound. Only measurements of the sound are kept, never a recording.
@MainActor
final class VoiceTrainer: ObservableObject {
    static let shared = VoiceTrainer()
    enum Phase: Equatable { case idle, listening, checking, done }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var name = ""
    @Published private(set) var takes: [VoiceProfile.Take] = []
    @Published private(set) var note = ""
    @Published private(set) var noteIsError = false
    var active: Bool { phase == .listening || phase == .checking }

    private var left: [String] = []
    private let capture = MicCapture(seconds: 9)
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timer: Timer?
    private var started = Date()
    private var heard = ""
    /// Goes up with every take, so that late answers for an earlier one are ignored.
    private var round = 0

    func start(_ names: [String]) {
        guard !active, let first = names.first else { return }
        let model = BarModel.shared
        guard model.settings.micOn else { return say("Turn the microphone on first", error: true) }
        guard !model.isOccupied else { return say("Lily is busy. Try again in a moment", error: true) }
        Speaker.shared.stop()
        name = first
        left = Array(names.dropFirst())
        takes = []
        phase = .checking
        say("", error: false)
        model.pauseName()
        Mics.shared.use(model.settings.microphone, quietly: true)
        round += 1
        let mine = round
        Task {
            guard await Listener.askForSpeech(), await AVCaptureDevice.requestAccess(for: .audio) else {
                return stop("Allow Lily in System Settings > Privacy & Security, under both Microphone and Speech Recognition")
            }
            // Outside the async function, for the same reason as in Listener.
            DispatchQueue.main.async { if mine == self.round, self.active { self.listen() } }
        }
    }

    /// Ends early. Names that were finished stay learned.
    func stop(_ why: String? = nil) {
        guard active else { return }
        phase = .idle
        close()
        if let why { say(why, error: true) } else { say("Stopped. \(name) wasn't changed", error: false) }
        BarModel.shared.waitForName()
    }

    private func say(_ t: String, error: Bool) { note = t; noteIsError = error }

    private func close() {
        round += 1
        timer?.invalidate()
        timer = nil
        task?.cancel()
        task = nil
        request = nil
        capture.sound.use(false)
        capture.stop()
    }

    private func listen() {
        guard let mic = Mics.shared.current else { return stop(Mics.shared.missing) }
        round += 1
        let mine = round
        heard = ""
        phase = .listening
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .confirmation
        self.request = request
        task?.cancel()
        task = nil
        // What it makes of the name is only looked at when that can be done on this Mac.
        if let r = SFSpeechRecognizer() ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")), r.isAvailable, r.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
            task = Listener.recognize(r, request) { [weak self] words, _, _ in if let self, let words, mine == self.round { self.heard = words } }
        }
        capture.sound.use(true)
        capture.sound.clear()
        started = Date()
        capture.start(mic, into: request) {} failed: { why in
            DispatchQueue.main.async { MainActor.assumeIsolated { if mine == VoiceTrainer.shared.round { VoiceTrainer.shared.stop(why) } } }
        }
        timer?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { VoiceTrainer.shared.look() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func look() {
        guard phase == .listening else { return }
        let samples = capture.sound.samples
        if let said = VoiceSound.speech(in: samples), samples.count - said.upperBound > VoiceSound.rate / 2 {
            timer?.invalidate()
            phase = .checking
            request?.endAudio()
            let mine = round, part = Array(samples[said])
            // The recognizer often settles on its answer a moment after the sound ends.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { if mine == self.round, self.phase == .checking { self.keep(part) } }
        } else if Date().timeIntervalSince(started) > 8.5 {
            timer?.invalidate()
            if samples.isEmpty { return stop("No sound is coming from the microphone") }
            say("I didn't hear anything. Say \u{201C}\(name)\u{201D} a little louder", error: true)
            listen()
        }
    }

    private func keep(_ samples: [Int16]) {
        if let problem = add(samples, heard: heard) { say(problem, error: true) } else { say("", error: false) }
        guard takes.count >= VoiceProfile.wanted else { return listen() }
        BarModel.shared.learn(name, takes)
        if let next = left.first {
            left.removeFirst()
            name = next
            takes = []
            listen()
        } else {
            phase = .done
            close()
            say("Done. It now knows how you say its name", error: false)
            BarModel.shared.waitForName()
        }
    }

    /// Adds one take, or says why it can't be used.
    func add(_ samples: [Int16], heard: String) -> String? {
        let seconds = Double(samples.count) / Double(VoiceSound.rate)
        if seconds < 0.2 { return "That was too short. Say \u{201C}\(name)\u{201D} again" }
        if seconds > 2.2 || heard.split(separator: " ").count > 4 { return "Say only \u{201C}\(name)\u{201D}, then wait for the next one" }
        let sound = VoiceSound.features(samples)
        if takes.count >= 2, VoiceSound.score(sound, takes.map(\.sound)) > VoiceSound.different { return "That sounded different from the others. Say \u{201C}\(name)\u{201D} again" }
        takes.append(.init(heard: heard, sound: sound))
        return nil
    }

    /// For tests, which have no microphone.
    func begin(_ name: String) { self.name = name; takes = [] }
}

/// The Voice tab in Customize.
struct VoiceTab: View {
    @ObservedObject var model: BarModel
    @ObservedObject var trainer: VoiceTrainer
    @Environment(\.look) private var look
    private var theme: Theme { look.theme }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Teach it your voice").font(look.font(17, .semibold)).foregroundStyle(theme.accentTextColor)
                quiet("Say each name \(VoiceProfile.wanted) times, the way you normally would. Lily compares what it hears with these, so it can tell your \u{201C}\(model.settings.names.first ?? "Lily")\u{201D} from a word that only looks like it. It keeps measurements of the sound on this Mac, not recordings.")
                if trainer.active { training } else { overview }
                if !trainer.note.isEmpty { Text(trainer.note).foregroundStyle(trainer.noteIsError ? theme.errorColor : theme.textColor).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }
        .onDisappear { trainer.stop() }
    }

    private func quiet(_ t: String) -> some View { Text(t).foregroundStyle(theme.quietColor).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 560, alignment: .leading) }

    private var training: some View {
        VStack(spacing: 18) {
            Text(trainer.phase == .listening ? "Say" : "One moment").font(look.font(14)).foregroundStyle(theme.quietColor)
            Text("\u{201C}\(trainer.name)\u{201D}").font(look.font(34, .light)).lineLimit(1).minimumScaleFactor(0.5).opacity(trainer.phase == .listening ? 1 : 0.45)
            dots(trainer.takes.count)
            Button("Stop") { trainer.stop() }.keyboardShortcut(.cancelAction)
        }
        .frame(maxWidth: .infinity).padding(28).background(look.shape.fill(theme.fieldColor.opacity(0.6))).overlay(look.shape.strokeBorder(theme.accentColor.opacity(0.4)))
        .accessibilityElement(children: .contain)
    }

    private func dots(_ n: Int) -> some View {
        HStack(spacing: 10) {
            ForEach(0..<VoiceProfile.wanted, id: \.self) { i in
                Circle().fill(i < n ? theme.accentColor : theme.buttonColor).overlay(Circle().strokeBorder(theme.accentColor)).frame(width: 14, height: 14)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(n) of \(VoiceProfile.wanted)")
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.settings.names, id: \.self) { n in
                let name = n.trimmingCharacters(in: .whitespaces), known = model.voice.takes(of: name)
                HStack(spacing: 14) {
                    Text(name).font(look.font(15, .medium)).lineLimit(1).frame(width: 150 * look.scale, alignment: .leading)
                    dots(known.count)
                    Text(known.isEmpty ? "Not learned yet" : summary(known)).font(look.font(12)).foregroundStyle(theme.quietColor).lineLimit(1)
                    Spacer(minLength: 0)
                    Button(known.isEmpty ? "Teach" : "Teach again") { trainer.start([name]) }
                }
                .padding(12).background(look.shape.fill(theme.fieldColor.opacity(0.5))).overlay(look.shape.strokeBorder(theme.accentColor.opacity(0.25)))
            }
            if model.settings.names.isEmpty { quiet("Give it a name in General first.") }
            HStack {
                Button("Teach all") { trainer.start(model.settings.names.map { $0.trimmingCharacters(in: .whitespaces) }) }.buttonStyle(ThemedButton(main: true)).disabled(model.settings.names.isEmpty)
                if !model.voice.names.isEmpty { Button("Forget my voice") { model.forgetVoice() } }
            }
            .disabled(!model.settings.micOn)
            if !model.settings.micOn {
                HStack(spacing: 12) { Text("The microphone is off.").foregroundStyle(theme.quietColor); Button("Turn it on") { model.setMic(true) } }
            }
        }
    }

    /// What speech recognition made of the takes, which shows why it sometimes misses the name.
    private func summary(_ takes: [VoiceProfile.Take]) -> String {
        var seen: [String] = []
        for t in takes where !t.heard.isEmpty && !seen.contains(where: { Interpreter.squash($0) == Interpreter.squash(t.heard) }) { seen.append(t.heard) }
        return seen.isEmpty ? "Learned" : "Heard as " + seen.joined(separator: ", ")
    }
}

/// Offered under the command box until the names are learned or it is put off.
struct VoiceOffer: View {
    @ObservedObject var model: BarModel

    var body: some View {
        if model.offersVoice {
            HStack(spacing: 12) {
                Text("Teach me how you say \u{201C}\(model.settings.names.first ?? "")\u{201D}, so I hear it more reliably").font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Not now") { model.change { $0.voiceAsked = true } }.buttonStyle(ThemedButton())
                Button("Start") { model.teachVoice() }.buttonStyle(ThemedButton(main: true))
            }
            .environment(\.look, Look(model.settings))
            .padding(.horizontal, 18).padding(.bottom, 12)
        }
    }
}

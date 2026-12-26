import AVFoundation
import Speech

/// Turns speech into text using Apple's recognizer.
///
/// It either listens for one sentence, or waits for the assistant's name and then takes the sentence after it.
/// While waiting for the name it only ever uses recognition on the Mac itself, so nothing it overhears is sent anywhere.
@MainActor
final class Listener {
    var onText: ((String) -> Void)?
    /// Called once with the final sentence, or "" if nothing was heard.
    var onFinish: ((String) -> Void)?
    var onError: ((String) -> Void)?
    /// Called when the assistant's name is heard.
    var onName: (() -> Void)?
    private(set) var isListening = false
    /// While the shortcut is held down a pause doesn't end the sentence. Letting go does.
    private var heldUntil: Date?
    /// The names being waited for, or none when taking a sentence straight away.
    private(set) var waitingFor: [String] = []

    private let capture = MicCapture(seconds: 4)
    /// How the names sound when you say them.
    private var voice = VoiceProfile()
    /// The word of the sentence where the name was heard.
    private var calledAt = 0
    private var checked = ""
    private var soundCheck: Timer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Timer?
    private var text = ""
    private var hints: [String] = []
    private var language: String?
    private var dictates = false
    private var called = false
    private var calledNames: [String] = []
    private var session = 0
    private var quickFailures = 0
    private var startedAt = Date()

    /// For commands. One that works without the internet comes first.
    static func english() -> SFSpeechRecognizer? {
        let known = SFSpeechRecognizer.supportedLocales().map { $0.identifier.replacingOccurrences(of: "_", with: "-") }
        let own = SFSpeechRecognizer()?.locale.identifier ?? Locale.current.identifier
        let all = Tongue.english(own, known).compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
        return all.first { $0.supportsOnDeviceRecognition } ?? all.first
    }

    func start(hints: [String], waitingFor names: [String] = [], voice: VoiceProfile = VoiceProfile(), language: String? = nil, dictates: Bool = false) async {
        guard !isListening else { return }
        isListening = true
        waitingFor = names
        self.hints = hints
        self.language = language
        self.dictates = dictates
        self.voice = voice
        checked = ""
        capture.sound.use(!names.isEmpty && !voice.names.isEmpty)
        quickFailures = 0
        session += 1
        let mine = session
        guard await Listener.askForSpeech() else { return fail("Allow Lily in System Settings > Privacy & Security > Speech Recognition") }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { return fail("Allow Lily in System Settings > Privacy & Security > Microphone") }
        // Apple's code can raise an exception. AppKit survives those, but not from inside an async function: Swift's record of
        // where it is running is then left broken, and the app crashes later somewhere unrelated.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isListening, mine == self.session else { return }
            self.begin()
        }
    }

    private func begin() {
        let mine = session
        startedAt = Date()
        guard let recognizer = language.map({ SFSpeechRecognizer(locale: Locale(identifier: $0)) }) ?? Listener.english(), recognizer.isAvailable
        else { return fail("Speech recognition isn't available right now") }
        if !waitingFor.isEmpty, !recognizer.supportsOnDeviceRecognition {
            return fail("Your Mac can't listen for a name privately yet. Switch on Dictation in System Settings > Keyboard and add English there. The microphone button works without it")
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = dictates
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.contextualStrings = Array(hints.prefix(100))
        self.request = request
        text = ""

        guard openMic() else { return }

        task = Listener.recognize(recognizer, request) { [weak self] words, final, error in
            guard let self, self.isListening, mine == self.session else { return }
            if let words { self.take(words) }
            if !self.waitingFor.isEmpty {
                if final || error != nil { self.beginAgain() }
            } else if final { self.finish() } else if let error { self.text.isEmpty ? self.fail(error) : self.finish() }
        }
        // Starting fresh now and then keeps a long wait from piling up text.
        waitForSilence(waitingFor.isEmpty ? 7 : 50)
    }

    /// Listens through the chosen microphone and no other.
    private func openMic() -> Bool {
        guard let request else { return false }
        guard let mic = Mics.shared.current else { fail(Mics.shared.missing); return false }
        let mine = session
        capture.start(mic, into: request) { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, mine == self.session { self.soundCheck?.invalidate() } } }
        } failed: { [weak self] why in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, self.isListening, mine == self.session { self.micFailed(why) } } }
        }
        soundCheck?.invalidate()
        soundCheck = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.isListening, mine == self.session { self.micFailed("\(mic.name) isn't sending any sound") } }
        }
        return true
    }

    /// While waiting for the name it tries again by itself, a little later.
    private func micFailed(_ why: String) {
        if waitingFor.isEmpty { fail(why) } else { quickFailures = max(quickFailures, 5); startedAt = Date(); beginAgain() }
    }

    /// Moves to the microphone that is now the chosen one. The sentence being heard goes on.
    func micChanged() { if isListening, request != nil { _ = openMic() } }

    private func take(_ words: String) {
        var sentence = words
        if !waitingFor.isEmpty {
            guard let (at, rest, names) = name(in: words) else { return }
            calledAt = at
            calledNames = names
            capture.sound.use(false)
            waitingFor = []
            called = true
            sentence = rest
            onName?()
            waitForSilence(6)
        } else if called, let hit = Interpreter.findName(words, names: calledNames, from: calledAt - 2) ?? Interpreter.findName(words, names: calledNames) {
            // Earlier words may still change, so the name can move a little.
            sentence = hit.rest
        }
        guard !sentence.isEmpty, sentence != text else { return }
        text = sentence
        onText?(sentence)
        waitForSilence(1.4)
    }

    /// The name as it is written, or something written differently that sounds like you saying it.
    private func name(in words: String) -> (Int, String, [String])? {
        if let hit = Interpreter.findName(words, names: waitingFor) { return (hit.at, hit.rest, waitingFor) }
        guard !voice.names.isEmpty, words != checked else { return nil }
        checked = words
        // Only among the last words: the sound of anything earlier is already gone.
        let recent = words.split(whereSeparator: \.isWhitespace).count - 8, misheard = voice.misheard(for: waitingFor)
        guard let odd = misheard.first(where: { Interpreter.findName(words, names: [$0], from: recent) != nil }) ?? Interpreter.nearName(words, names: waitingFor),
              let hit = Interpreter.findName(words, names: [odd], from: recent), voice.matches(capture.sound.samples, names: waitingFor) else { return nil }
        return (hit.at, hit.rest, waitingFor + [odd])
    }

    /// Recognition ends by itself after a pause, so waiting for a name means starting it again.
    private func beginAgain() {
        quickFailures = Date().timeIntervalSince(startedAt) < 2 ? quickFailures + 1 : 0
        let names = waitingFor, mine = session
        let delay = quickFailures > 4 ? 15.0 : 0.3
        release(keepingMic: delay < 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.isListening, self.session == mine, self.waitingFor == names else { return }
            self.session += 1
            self.begin()
        }
    }

    /// Stops and hands over what was heard.
    func finish() {
        guard isListening else { return }
        if !waitingFor.isEmpty { beginAgain(); return }
        let heard = text
        stop()
        onFinish?(heard)
    }

    func cancel() { if isListening { stop() } }

    func hold() { if isListening { heldUntil = Date().addingTimeInterval(90) } }
    /// The last word is still on its way when the key goes up.
    func letGo(after held: TimeInterval) {
        guard isListening, heldUntil != nil else { return }
        heldUntil = nil
        // A short press is a tap: then the pause after the sentence ends it, as usual.
        if held >= 0.5 { waitForSilence(0.5) } else { waitForSilence(text.isEmpty ? 7 : 1.4) }
    }

    private func fail(_ why: String) { stop(); onError?(why) }

    private func stop() {
        isListening = false
        heldUntil = nil
        waitingFor = []
        called = false
        capture.sound.use(false)
        release()
    }

    private func release(keepingMic: Bool = false) {
        silence?.invalidate()
        soundCheck?.invalidate()
        if keepingMic { capture.pause() } else { capture.stop() }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
    }

    private func waitForSilence(_ seconds: TimeInterval) {
        silence?.invalidate()
        silence = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Letting go could be missed, so it doesn't wait for ever.
                if let until = self.heldUntil, Date() < until { self.waitForSilence(1) } else { self.finish() }
            }
        }
    }

    // These callbacks arrive on background threads, so they are kept outside the main actor.

    nonisolated static func askForSpeech() async -> Bool {
        await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
    }

    nonisolated static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest,
                                              _ handler: @escaping @MainActor (String?, Bool, String?) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let words = result?.bestTranscription.formattedString, final = result?.isFinal ?? false
            let why = error?.localizedDescription
            DispatchQueue.main.async { MainActor.assumeIsolated { handler(words, final, why) } }
        }
    }
}

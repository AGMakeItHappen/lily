import AVFoundation
import CoreAudio
import os
import Speech
import SwiftUI

/// Which microphones there are, and the one Lily listens through. It only looks at the list: the Mac's own choice is never
/// changed, and no other microphone is opened. Opening a Bluetooth headset's would drop its sound to phone quality.
@MainActor
final class Mics: ObservableObject {
    static let shared = Mics()
    @Published private(set) var all: [Mic] = []
    /// Nil when the chosen one isn't there.
    @Published private(set) var current: Mic?
    private(set) var choice = Mic.builtIn
    /// Called when listening has to move to another microphone, stop, or can go on.
    var changed: () -> Void = {}
    /// Replaced in tests.
    var look: () -> (all: [Mic], system: String?) = Mics.connected

    private init() {
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        }
        var a = Mics.defaultInput
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in MainActor.assumeIsolated { self?.refresh() } }
        refresh()
    }

    func use(_ choice: String, quietly: Bool = false) {
        self.choice = choice
        refresh(quietly: quietly)
    }

    func refresh(quietly: Bool = false) {
        let now = look(), new = Mic.pick(choice, from: now.all, system: now.system)
        if all != now.all { all = now.all }
        guard new != current else { return }
        current = new
        if !quietly { changed() }
    }

    var missing: String {
        if all.isEmpty { return "No microphone is connected" }
        return choice == Mic.builtIn ? "The MacBook microphone isn't available. Is the lid closed?" : "The microphone you chose isn't connected"
    }

    private static let defaultInput = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    private static func connected() -> (all: [Mic], system: String?) {
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
        // The built-in one is suspended while the lid is closed.
        let all = found.filter { !$0.isSuspended }.map { Mic(id: $0.uniqueID, name: $0.localizedName, isBuiltIn: UInt32(bitPattern: $0.transportType) == kAudioDeviceTransportTypeBuiltIn) }
        var a = defaultInput, device = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &device) == noErr, device != 0 else { return (all, nil) }
        a.mSelector = kAudioDevicePropertyDeviceUID
        var id: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &a, 0, nil, &size, &id) == noErr else { return (all, nil) }
        return (all, id?.takeRetainedValue() as String?)
    }
}

/// Sends the sound of one microphone to the speech recognizer. Everything happens on its own queue, and no more than the
/// last few seconds are kept, in memory, if your voice was learned.
final class MicCapture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.agmakeithappen.lily.microphone")
    private var session: AVCaptureSession?
    private var device: String?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var heard: (@Sendable () -> Void)?
    private var watch: NSObjectProtocol?
    private static let log = Logger(subsystem: "io.github.agmakeithappen.lily", category: "microphone")
    /// The last few seconds, while something needs them.
    let sound: SoundWindow

    init(seconds: Double) { sound = SoundWindow(seconds: seconds) }

    /// Opens the microphone, unless it already is, and passes its sound on. `heard` is called once, when sound arrives.
    func start(_ mic: Mic, into request: SFSpeechAudioBufferRecognitionRequest, heard: @escaping @Sendable () -> Void, failed: @escaping @Sendable (String) -> Void) {
        queue.async { [self] in
            self.request = request
            self.heard = heard
            if device == mic.id, session?.isRunning == true { return }
            close()
            guard let found = AVCaptureDevice(uniqueID: mic.id) else { return failed("\(mic.name) isn't connected") }
            let new = AVCaptureSession(), output = AVCaptureAudioDataOutput()
            do {
                let input = try AVCaptureDeviceInput(device: found)
                guard new.canAddInput(input), new.canAddOutput(output) else { return failed("\(mic.name) can't be used right now") }
                new.addInput(input)
                new.addOutput(output)
            } catch { return failed("\(mic.name) didn't start: \(error.localizedDescription)") }
            // Always the same format, so changing microphones in the middle of a sentence doesn't matter to the recognizer.
            output.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                                    AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
            output.setSampleBufferDelegate(self, queue: queue)
            watch = NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: new, queue: nil) { note in
                failed((note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription ?? "The microphone stopped")
            }
            session = new
            device = mic.id
            new.startRunning()
            MicCapture.log.notice("Opened a microphone, built-in: \(mic.isBuiltIn), running: \(new.isRunning)")
        }
    }

    /// Keeps the microphone open but lets go of the recognizer.
    func pause() { queue.async { self.request = nil; self.heard = nil } }

    func stop() { queue.async { self.request = nil; self.heard = nil; self.close() } }

    private func close() {
        if let watch { NotificationCenter.default.removeObserver(watch) }
        watch = nil
        if session != nil { MicCapture.log.notice("Closed the microphone") }
        session?.stopRunning()
        session = nil
        device = nil
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        sound.add(buffer)
        guard let request else { return }
        request.appendAudioSampleBuffer(buffer)
        if let heard { self.heard = nil; MicCapture.log.notice("Sound is arriving"); heard() }
    }
}

/// Shown under the command box while the chosen microphone isn't there.
struct MicMissing: View {
    @ObservedObject var model: BarModel
    @ObservedObject var mics: Mics

    var body: some View {
        if model.settings.micOn, mics.current == nil {
            HStack(spacing: 12) {
                Text(mics.missing).font(.system(size: 13)).foregroundStyle(model.theme.errorColor).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Pick a microphone") { SettingsWindow.show(tab: 3) }.buttonStyle(ThemedButton())
            }
            .environment(\.look, Look(model.settings))
            .padding(.horizontal, 18).padding(.bottom, 12)
        }
    }
}

struct MicPicker: View {
    @ObservedObject var mics: Mics
    @Binding var choice: String
    @Environment(\.look) private var look

    var body: some View {
        // One that was chosen and then unplugged stays in the list.
        let others = mics.all.filter { !$0.isBuiltIn }.map { ($0.id, $0.name) }
        let gone = choice != Mic.builtIn && choice != Mic.system && !others.contains { $0.0 == choice }
        HStack {
            Text("Microphone")
            ThemedPicker(title: "Microphone", options: [(Mic.builtIn, "MacBook microphone"), (Mic.system, "Same as macOS")] + others + (gone ? [(choice, "Not connected")] : []), selection: $choice, width: 230)
            Text(mics.current.map { "In use: \($0.name)" } ?? "Not available").font(look.font(12)).foregroundStyle(mics.current == nil ? look.theme.errorColor : look.theme.quietColor).lineLimit(1)
        }
    }
}

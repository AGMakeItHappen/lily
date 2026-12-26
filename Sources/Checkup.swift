import AppKit
import AVFoundation
import Contacts
import EventKit
import Speech

/// What Lily may use, what for, and where to change it. Looking never brings up a question from macOS.
@MainActor
enum Checkup {
    struct Item { var name: String; var use: String; var works: Bool; var fix: String; var pane: String }

    static func items() -> [Item] {
        let privacy = "com.apple.settings.PrivacySecurity.extension?Privacy_"
        let english = Listener.english()
        return [
            Item(name: "Microphone", use: "Hearing you", works: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, fix: "Turn Mic on, and macOS asks", pane: privacy + "Microphone"),
            Item(name: "Speech Recognition", use: "Understanding what you say", works: SFSpeechRecognizer.authorizationStatus() == .authorized, fix: "Turn Mic on, and macOS asks", pane: privacy + "SpeechRecognition"),
            Item(name: "Listening without the internet", use: "Waiting for my name", works: english?.supportsOnDeviceRecognition == true, fix: "Switch on Dictation and add English", pane: "com.apple.Keyboard-Settings.extension"),
            Item(name: "Accessibility", use: "Clicking, typing, moving windows and reading pages", works: AXIsProcessTrusted() && Clicker.isAllowed, fix: "Add Lily to the list", pane: privacy + "Accessibility"),
            Item(name: "Screen Recording", use: "Finding words on the screen", works: CGPreflightScreenCaptureAccess(), fix: "Add Lily to the list", pane: privacy + "ScreenCapture"),
            Item(name: "Calendar", use: "Events and meetings", works: Events.isAllowed, fix: "Say \u{201C}events\u{201D}, and macOS asks", pane: privacy + "Calendars"),
            Item(name: "Contacts", use: "Writing to and calling people", works: CNContactStore.authorizationStatus(for: .contacts) == .authorized, fix: "Say \u{201C}text\u{201D} and a name, and macOS asks", pane: privacy + "Contacts"),
            Item(name: "Reminders", use: "Reminding you", works: Reminders.isAllowed, fix: "Say \u{201C}remind me to\u{2026}\u{201D}, and macOS asks", pane: privacy + "Reminders"),
            Item(name: "Apple Intelligence", use: "Guesses, summaries and writing", works: Brain.isReady, fix: Brain.why ?? "", pane: "com.apple.Siri-Settings.extension"),
        ]
    }

    static func run() -> Outcome {
        let all = items(), missing = all.filter { !$0.works }
        let rows = (missing + all.filter(\.works)).map { i in
            Suggestion(title: i.name, detail: i.works ? "Works. \(i.use)" : "\(i.use). \(i.fix)", symbol: i.works ? "checkmark.circle.fill" : "circle.dashed", actions: [.tool(.pane(i.name, i.pane))])
        }
        return .list(missing.isEmpty ? "Everything is set up" : "\(missing.count) of \(all.count) aren't set up. You only need the ones you want to use. Return opens the setting", rows)
    }
}

import AppKit
import Speech

@MainActor
enum LinkRunner {
    static func run(_ job: LinkJob) async -> Outcome {
        guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
        guard let app = GuardedInput.frontApp() else { return .failed("No app is in front") }
        if GuardedInput.isProtected(app.processIdentifier) { return .failed(GuardedInput.refusal) }
        guard let url = await PageText.address(app.processIdentifier) else { return .failed("\(app.localizedName ?? "That app") doesn't tell me which page is open") }
        switch job {
        case .copy:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
            return .done("Copied the address")
        case .send(let way, let name):
            // A name can have several words, so it can't be cut off by guessing.
            return await People.run(.reach(way, name + " saying " + url.absoluteString))
        case .translate(let into):
            let known = SFSpeechRecognizer.supportedLocales().map { $0.identifier.replacingOccurrences(of: "_", with: "-") }
            guard let code = into.isEmpty ? "en" : Tongue.find(into, Locale.current.identifier, known).map(LinkJob.code) else { return .failed("I don't know the language \u{201C}\(into)\u{201D}") }
            guard let to = LinkJob.translator(url, into: code) else { return .failed("Only pages on the internet can be translated") }
            return NSWorkspace.shared.open(to) ? .done("") : .failed("It couldn't be opened")
        }
    }
}

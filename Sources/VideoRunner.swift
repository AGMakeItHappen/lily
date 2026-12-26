import AppKit
import Carbon

@MainActor
enum VideoRunner {
    private static let quickTime = "com.apple.QuickTimePlayerX"

    static func run(_ job: VideoJob) async -> Outcome {
        guard let app = GuardedInput.frontApp() else { return await player(job) ?? .failed("No app is in front") }
        if app.bundleIdentifier == quickTime {
            guard let words = job.quickTime else { return .failed("QuickTime Player can't do that from here") }
            return await tell(quickTime, "QuickTime Player", "if (count of documents) is 0 then return \"none\"\nset d to document 1\n\(words)\nreturn \"ok\"")
        }
        if GuardedInput.isProtected(app.processIdentifier) { return .failed(GuardedInput.refusal) }
        // Without permission to look, a song can still be steered.
        guard AXIsProcessTrusted() else { return await player(job) ?? Clicker.askForPermission() }
        guard let url = await PageText.address(app.processIdentifier), let site = VideoJob.Site.of(url) else {
            return await player(job) ?? .failed("Open a video on YouTube or Netflix, or in QuickTime Player, first")
        }
        guard let keys = job.keys(site) else { return .failed(site == .netflix ? "Netflix has no key for that" : "YouTube can't do that") }
        if let why = await Typist.ready() { return .failed(why) }
        // These are plain letters, so in a search box or a comment they would be typed.
        guard isOnPage(app.processIdentifier) else { return .failed("Click beside the video first, so that I don't type into the page") }
        for k in keys {
            let chord: KeyChord
            switch k {
            case .letter(let c): chord = KeyChord(key: .letter(c))
            case .shifted(let c): chord = KeyChord(key: .letter(c), modifiers: .shift)
            case .left: chord = KeyChord(key: .named(kVK_LeftArrow, "Left"))
            case .right: chord = KeyChord(key: .named(kVK_RightArrow, "Right"))
            }
            let r = await Typist.press(chord, times: 1)
            if case .failed = r { return r }
        }
        return .done("")
    }

    /// Whether the keys would reach the page itself. When the browser doesn't say, the answer is no.
    private static func isOnPage(_ pid: pid_t) -> Bool {
        guard GuardedInput.frontApp()?.processIdentifier == pid else { return false }
        let e = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(e, 1)
        guard let v = GuardedInput.read(e, kAXFocusedUIElementAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return false }
        let role = GuardedInput.read(v as! AXUIElement, kAXRoleAttribute) as? String ?? ""
        return ["AXWebArea", "AXGroup", "AXButton", "AXSlider", "AXLink", "AXVideo", "AXImage"].contains(role) && !Selection.isEditable()
    }

    /// The song that is playing, if there is one.
    private static func player(_ job: VideoJob) async -> Outcome? {
        guard let words = job.player else { return nil }
        for (id, name, open) in [(SpotifyApp.id, "Spotify", SpotifyApp.isOpen), (AppleMusic.id, "Music", AppleMusic.isOpen)] where open {
            let r = await tell(id, name, "if player state is not playing then return \"none\"\n\(words)\nreturn \"ok\"")
            if case .failed(let t) = r, t == nothing { continue }
            return r
        }
        return nil
    }

    private static let nothing = "Nothing is open to play"
    private static func tell(_ id: String, _ name: String, _ words: String) async -> Outcome {
        let (answer, code) = await AppleMusic.ask("with timeout of 5 seconds\ntell application id \"\(id)\"\n\(words)\nend tell\nend timeout")
        if code == -1743 { return .failed("Lily isn't allowed to control \(name). Switch it on in System Settings > Privacy & Security > Automation") }
        if answer == "none" { return .failed(nothing) }
        return answer == "ok" ? .done("") : .failed("\(name) didn't answer")
    }
}

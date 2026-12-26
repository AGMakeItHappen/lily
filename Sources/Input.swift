import AppKit
import ApplicationServices
import AudioToolbox
import CoreAudio

/// The only place that sends clicks, scrolling or keys to the Mac, so one check covers them all:
/// no command may ever act on an app that is on the protected list.
@MainActor
enum GuardedInput {
    enum Target {
        case point(CGPoint)
        /// Media keys go to whatever is playing, never to a window.
        case player
        /// Whatever has the keyboard.
        case keyboard
        /// Only moves the pointer, which presses nothing.
        case pointer
    }

    static let refusal = "That app is on your protected list, so commands never click or type in it. Change the list in Customize > General"

    /// Sends the event, or returns false without sending it when a protected app would receive it.
    /// `letsGo` is for releasing a button that is already down, which has to happen wherever the pointer is.
    static func send(_ event: CGEvent?, to target: Target, letsGo: Bool = false) -> Bool {
        if case .point(let p) = target, !letsGo, isProtected(at: p) { return false }
        if case .keyboard = target {
            guard let app = NSWorkspace.shared.frontmostApplication, !isProtected(app.processIdentifier) else { return false }
        }
        event?.post(tap: .cghidEventTap)
        return true
    }

    /// Whether a protected app is what a click here would land on. Points count from the top left of the main display.
    static func isProtected(at place: CGPoint) -> Bool {
        if let pid = owner(at: place), isProtected(pid) { return true }
        guard AXIsProcessTrusted() else { return false }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.5)
        var hit: AXUIElement?, pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(system, Float(place.x), Float(place.y), &hit) == .success, let now = hit else { return false }
        return AXUIElementGetPid(now, &pid) == .success && isProtected(pid)
    }

    static func isProtected(_ pid: pid_t) -> Bool {
        guard let name = NSRunningApplication(processIdentifier: pid)?.localizedName else { return false }
        return Interpreter.isProtected(name, by: BarModel.shared.settings.protectedApps)
    }

    private static func windows() -> [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    }

    /// The app whose ordinary window is on top at a point. Needs no permission.
    private static func owner(at place: CGPoint) -> pid_t? {
        for w in windows() where w[kCGWindowLayer as String] as? Int == 0 {
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let box = CGRect(dictionaryRepresentation: b), box.contains(place),
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            return w[kCGWindowOwnerPID as String] as? pid_t
        }
        return nil
    }

    /// The app in front, not counting this one.
    static func frontApp() -> NSRunningApplication? {
        if let app = NSWorkspace.shared.frontmostApplication, app != .current { return app }
        let own = ProcessInfo.processInfo.processIdentifier
        let pid = windows().first { $0[kCGWindowLayer as String] as? Int == 0 && $0[kCGWindowOwnerPID as String] as? pid_t != own }?[kCGWindowOwnerPID as String] as? pid_t
        return pid.flatMap { NSRunningApplication(processIdentifier: $0) }
    }

    static func read(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
}

/// Volume, playback, windows and the rest of what "controlling the Mac" means here.
@MainActor
enum MacControl {
    static func run(_ command: SystemCommand) async -> Outcome {
        let model = BarModel.shared
        switch command {
        case .changeVolume(let by):
            guard let now = Sound.volume else { return .failed("This speaker's volume can't be changed from here") }
            return setVolume(Int((now * 100).rounded()) + by)
        case .setVolume(let n): return setVolume(n)
        case .mute(let on): return Sound.setMuted(on) ? .done(on ? "Muted" : "Sound is on") : .failed("This speaker can't be muted from here")
        case .media(let key):
            guard Clicker.isAllowed else { return Clicker.askForPermission() }
            let code = key == .playPause ? 16 : key == .next ? 17 : 18 // NX_KEYTYPE_PLAY, NEXT, PREVIOUS
            press(code)
            return .done(Interpreter.title(command))
        case .screenshot:
            model.hide()
            try? await Task.sleep(nanoseconds: 300_000_000)
            let tool = URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
            do { _ = try await NSWorkspace.shared.openApplication(at: tool, configuration: NSWorkspace.OpenConfiguration()) }
            catch { return .failed("The screenshot tool didn't open: \(error.localizedDescription)") }
            model.staysAway = true
            return .done("")
        case .lock:
            model.hide()
            model.staysAway = true
            typealias Lock = @convention(c) () -> Int32
            if let library = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
               let function = dlsym(library, "SACLockScreenImmediate") {
                _ = unsafeBitCast(function, to: Lock.self)()
                return .done("")
            }
            let (code, why) = await Runner.process("/usr/bin/pmset", ["displaysleepnow"])
            return code == 0 ? .done("") : .failed(why)
        case .sleep:
            model.hide()
            model.staysAway = true
            let (code, why) = await Runner.process("/usr/bin/pmset", ["sleepnow"], limit: 10)
            return code == 0 ? .done("") : .failed("The Mac didn't go to sleep: \(why.trimmingCharacters(in: .whitespacesAndNewlines))")
        case .brightness(let up):
            guard Clicker.isAllowed else { return Clicker.askForPermission() }
            for _ in 0..<3 { press(up ? 2 : 3) } // NX_KEYTYPE_BRIGHTNESS_UP, DOWN
            return .done(up ? "Brighter" : "Dimmer")
        case .hideAll:
            let open = AppCatalog.runningApps.filter { !$0.isHidden }
            open.forEach { $0.hide() }
            return .done(open.isEmpty ? "Everything is hidden already" : "Hid \(open.count) apps")
        case .scroll(let way):
            guard Clicker.isAllowed else { return Clicker.askForPermission() }
            model.hide()
            try? await Task.sleep(nanoseconds: 250_000_000)
            let place = CGEvent(source: nil)?.location ?? .zero
            for _ in 0..<12 {
                let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(way * 45), wheel2: 0, wheel3: 0)
                guard GuardedInput.send(e, to: .point(place)) else { return .failed(GuardedInput.refusal) }
                try? await Task.sleep(nanoseconds: 12_000_000)
            }
            return .done("")
        case .hideApp(let entry):
            guard let app = find(entry) else { return .failed("That app isn't open") }
            return app.hide() ? .done("Hid \(app.localizedName ?? "it")") : .failed("It couldn't be hidden")
        case .minimize(let entry):
            guard let app = find(entry) else { return .failed("That app isn't open") }
            guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
            let e = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(e, 1)
            guard let w = GuardedInput.read(e, kAXFocusedWindowAttribute) ?? GuardedInput.read(e, kAXMainWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID(),
                  AXUIElementSetAttributeValue(w as! AXUIElement, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
            else { return .failed("No window to minimize") }
            return .done("Minimized \(app.localizedName ?? "it")")
        case .mic(let on): model.setMic(on); return .done(on ? "The microphone is on" : "The microphone is off")
        case .pin(let on): model.setPinned(on); return .done(on ? "Pinned" : "Unpinned")
        }
    }

    /// One of the special keys at the top of the keyboard.
    private static func press(_ code: Int) {
        for down in [true, false] {
            let e = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00),
                                       timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: code << 16 | (down ? 0xA00 : 0xB00), data2: -1)
            _ = GuardedInput.send(e?.cgEvent, to: .player)
        }
    }

    private static func setVolume(_ n: Int) -> Outcome {
        let n = min(max(n, 0), 100)
        guard Sound.setVolume(Float(n) / 100) else { return .failed("This speaker's volume can't be changed from here") }
        return .done("Volume \(n)%")
    }

    private static func find(_ entry: AppEntry?) -> NSRunningApplication? {
        guard let entry else { return GuardedInput.frontApp() }
        return AppCatalog.runningApps.first { (!entry.path.isEmpty && $0.bundleURL?.path == entry.path) || $0.localizedName == entry.name }
    }
}

/// The volume of the speaker in use.
enum Sound {
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static var speaker: AudioObjectID? {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var id = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    static var volume: Float? {
        guard let speaker else { return nil }
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        var v = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(speaker, &a, 0, nil, &size, &v) == noErr ? v : nil
    }

    static func setVolume(_ value: Float) -> Bool {
        guard let speaker else { return false }
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput), v = Float32(value)
        guard AudioObjectSetPropertyData(speaker, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr else { return false }
        if value > 0 { _ = setMuted(false) }
        return true
    }

    static var isMuted: Bool {
        guard let speaker else { return false }
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput), v = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(speaker, &a, 0, nil, &size, &v) == noErr && v != 0
    }

    static func setMuted(_ on: Bool) -> Bool {
        guard let speaker else { return false }
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput), v = UInt32(on ? 1 : 0)
        return AudioObjectSetPropertyData(speaker, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr
    }
}

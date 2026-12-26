import AppKit
import CoreWLAN
import IOKit.pwr_mgt

@MainActor
enum MacSwitches {
    private static var hold: IOPMAssertionID?
    private static var holds = 0
    static var isAwake: Bool { hold != nil }

    static func run(_ m: MacSwitch) async -> Outcome {
        switch m {
        case .dark(let on):
            let to = on.map { $0 ? "true" : "false" } ?? "not dark mode"
            return await tell("System Events", "tell appearance preferences to set dark mode to \(to)", on == nil ? "Switched" : on! ? "Dark mode is on" : "Light mode is on")
        case .awake(let seconds):
            guard keepAwake(seconds) else { return .failed("macOS didn't allow it") }
            return .done(seconds.map { "This Mac stays awake for \(Span.words($0)), unless you close the lid" } ?? "This Mac stays awake until you say \u{201C}you can sleep\u{201D}, close the lid or quit Lily")
        case .rest:
            let was = isAwake
            release()
            return .done(was ? "This Mac can sleep again" : "Nothing was keeping it awake")
        case .emptyTrash:
            guard Runner.confirm("Empty the Trash?", "Everything in it will be gone for good.", button: "Empty Trash") else { return .done("The Trash is as it was") }
            return await tell("Finder", "if (count of items of trash) > 0 then empty trash", "The Trash is empty")
        case .restart: return await leave("Restart this Mac?", "Restart", "restart")
        case .shutDown: return await leave("Shut down this Mac?", "Shut Down", "shut down")
        case .logOut: return await leave("Log out?", "Log Out", "log out")
        case .screenSaver:
            BarModel.shared.hide()
            BarModel.shared.staysAway = true
            let saver = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
            do { _ = try await NSWorkspace.shared.openApplication(at: saver, configuration: NSWorkspace.OpenConfiguration()); return .done("") } catch { return .failed("The screen saver didn't start: \(error.localizedDescription)") }
        case .screenOff:
            // Any key or the mouse brings it back.
            let (code, _) = await Runner.process("/usr/bin/pmset", ["displaysleepnow"], limit: 5)
            return code == 0 ? .done("") : .failed("The screen didn't turn off")
        case .eject:
            let keys: Set<URLResourceKey> = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsLocalKey, .volumeLocalizedNameKey]
            let disks = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []).compactMap { u -> (URL, String)? in
                guard let v = try? u.resourceValues(forKeys: keys), v.volumeIsLocal == true, v.volumeIsInternal != true, v.volumeIsEjectable == true || v.volumeIsRemovable == true else { return nil }
                return (u, v.volumeLocalizedName ?? u.lastPathComponent)
            }
            if disks.isEmpty { return .done("No external disk is connected") }
            var stuck: [String] = []
            for (u, name) in disks { do { try await Task.detached { try NSWorkspace.shared.unmountAndEjectDevice(at: u) }.value } catch { stuck.append(name) } }
            return stuck.isEmpty ? .done("Ejected \(disks.map(\.1).joined(separator: ", ")). You can unplug now") : .failed("\(stuck.joined(separator: ", ")) is still in use, so don't unplug it yet")
        case .wifi(let on):
            guard let port = CWWiFiClient.shared().interface() else { return .failed("This Mac has no Wi-Fi") }
            do { try port.setPower(on); return .done("Wi-Fi is \(on ? "on" : "off")") } catch { return .failed("macOS didn't allow it: \(error.localizedDescription)") }
        }
    }

    static func keepAwake(_ seconds: Double?) -> Bool {
        release()
        var id: IOPMAssertionID = 0
        guard IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Lily was asked to keep this Mac awake" as CFString, &id) == kIOReturnSuccess else { return false }
        hold = id
        holds += 1
        let mine = holds
        if let seconds { DispatchQueue.main.asyncAfter(wallDeadline: .now() + seconds) { MainActor.assumeIsolated { if holds == mine { release() } } } }
        return true
    }
    static func release() {
        if let hold { IOPMAssertionRelease(hold) }
        hold = nil
    }

    /// Apps still get to ask about unsaved work, and can stop it.
    private static func leave(_ question: String, _ button: String, _ words: String) async -> Outcome {
        guard Runner.confirm(question, "Apps with unsaved work will ask you about it first.", button: button) else { return .done("Nothing happened") }
        return await tell("System Events", words, "")
    }

    /// macOS asks once whether Lily may control the other app.
    private static func tell(_ app: String, _ words: String, _ done: String) async -> Outcome {
        let script = "with timeout of 60 seconds\ntell application \"\(app)\"\n\(words)\nend tell\nend timeout"
        let code: Int = await Task.detached {
            var problem: NSDictionary?
            NSAppleScript(source: script)?.executeAndReturnError(&problem)
            return problem == nil ? 0 : problem?[NSAppleScript.errorNumber] as? Int ?? -1
        }.value
        if code == 0 { return .done(done) }
        if code == -1743 { return .failed("Lily isn't allowed to control \(app). Switch it on in System Settings > Privacy & Security > Automation") }
        return .failed("\(app) didn't do it (error \(code))")
    }
}

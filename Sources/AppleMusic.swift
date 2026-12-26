import AppKit

/// Plays from your library in Apple's Music app. macOS asks once whether Lily may control it.
@MainActor
enum AppleMusic {
    nonisolated static let id = "com.apple.Music"

    static func quoted(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").split(whereSeparator: \.isNewline).joined(separator: " ") + "\""
    }

    /// The playlist with that name if there is one, or else what the library finds. Says what plays, or "" if there is nothing.
    static func script(play words: String, playlist: Bool) -> String {
        let q = quoted(words)
        let list = """
        set found to (every user playlist whose name is \(q))
        if (count of found) is 0 then set found to (every user playlist whose name contains \(q))
        if (count of found) is not 0 then
        play (item 1 of found)
        return name of (item 1 of found)
        end if
        """
        let track = """
        set found to (search library playlist 1 for \(q))
        if (count of found) is not 0 then
        play (item 1 of found)
        return (name of (item 1 of found)) & " by " & (artist of (item 1 of found))
        end if
        """
        return wrap(list + (playlist ? "" : "\n" + track) + "\nreturn \"\"")
    }
    static let song = wrap("if player state is stopped then return \"\"\nreturn (name of current track) & \" by \" & (artist of current track)")
    private static func wrap(_ words: String) -> String { "with timeout of 30 seconds\ntell application id \"\(id)\"\n\(words)\nend tell\nend timeout" }

    static var isOpen: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }

    /// What the script answered, or the number of the error.
    static func ask(_ script: String) async -> (String?, Int) {
        await Task.detached {
            var problem: NSDictionary?
            let answer = NSAppleScript(source: script)?.executeAndReturnError(&problem)
            return problem == nil ? (answer?.stringValue ?? "", 0) : (nil, problem?[NSAppleScript.errorNumber] as? Int ?? -1)
        }.value
    }

    static let refused = "Lily isn't allowed to control Music. Switch it on in System Settings > Privacy & Security > Automation"

    static func play(_ words: String, playlist: Bool) async -> Outcome {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil else { return .failed("The Music app isn't on this Mac") }
        let (answer, code) = await ask(script(play: words, playlist: playlist))
        if code == -1743 { return .failed(refused) }
        if let answer, !answer.isEmpty { return .done("Playing \(answer)") }
        if playlist { return .failed(code == 0 ? "Music has no playlist called \u{201C}\(words)\u{201D}" : "Music didn't answer") }
        // Only the library can be played from here. The rest is one click away.
        guard code == 0, let u = Interpreter.fill("https://music.apple.com/search?term={query}", words), NSWorkspace.shared.open(u) else { return .failed("Music didn't answer") }
        return .done("\u{201C}\(words)\u{201D} isn't in your library, so I opened Apple Music's search")
    }
}

import AppKit
import Carbon

/// Types words and presses keys in the app in front.
@MainActor
enum Typist {
    /// How many characters the last thing typed had, for "scratch that".
    private static var last = 0
    static var canScratch: Bool { last > 0 }

    /// Puts Lily away and says why nothing can be typed, if so.
    private static func ready() async -> String? {
        guard Clicker.isAllowed else { if case .failed(let why) = Clicker.askForPermission() { return why }; return "" }
        if BarModel.shared.active {
            BarModel.shared.hide()
            try? await Task.sleep(nanoseconds: 350_000_000)
        }
        BarModel.shared.staysAway = true
        guard GuardedInput.frontApp() != nil else { return "No app is in front" }
        // Something is asking for a password right now.
        if IsSecureEventInputEnabled() { return "A password field is in use, so Lily doesn't type" }
        return nil
    }

    static func type(_ text: String) async -> Outcome {
        if let why = await ready() { return .failed(why) }
        var rest = Substring(text)
        while !rest.isEmpty {
            // Whole characters at a time: half an emoji would come out as rubbish.
            var part = ""
            while let c = rest.first, part.isEmpty || part.utf16.count + String(c).utf16.count <= 18, c != "\n", part.last != "\n" { part.append(c); rest.removeFirst() }
            if part.isEmpty, rest.first == "\n" {
                rest.removeFirst()
                guard press(KeyChord(key: .named(kVK_Return, "Return"))) else { return .failed(GuardedInput.refusal) }
            } else {
                let units = Array(part.utf16)
                for down in [true, false] {
                    let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                    e?.flags = []
                    e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    guard GuardedInput.send(e, to: .keyboard) else { return .failed(GuardedInput.refusal) }
                }
            }
            // Slower apps lose letters that arrive all at once.
            try? await Task.sleep(nanoseconds: 8_000_000)
        }
        last = text.count
        return .done("")
    }

    /// Puts text where the selection is. Lines are pasted in one piece, because typing Return would send half a message in a chat.
    static func place(_ text: String) async -> Outcome {
        guard text.contains("\n") else { return await type(text) }
        if let why = await ready() { return .failed(why) }
        let board = NSPasteboard.general
        let old: [NSPasteboardItem] = (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for t in item.types { if let d = item.data(forType: t) { copy.setData(d, forType: t) } }
            return copy
        }
        board.clearContents()
        board.setString(text, forType: .string)
        // Clipboard histories leave this one out.
        board.setString("", forType: .init("org.nspasteboard.TransientType"))
        let mine = board.changeCount
        let sent = press(.command("v"))
        try? await Task.sleep(nanoseconds: 700_000_000)
        // What was copied before comes back, unless something new was copied meanwhile.
        if board.changeCount == mine { board.clearContents(); if !old.isEmpty { board.writeObjects(old) } }
        last = 0
        return sent ? .done("") : .failed(GuardedInput.refusal)
    }

    static func scratch() async -> Outcome {
        guard last > 0 else { return .failed("There is nothing to take back") }
        if let why = await ready() { return .failed(why) }
        let n = last
        last = 0
        for _ in 0..<n {
            guard press(KeyChord(key: .named(kVK_Delete, "Delete"))) else { return .failed(GuardedInput.refusal) }
            try? await Task.sleep(nanoseconds: 4_000_000)
        }
        return .done("")
    }

    static func press(_ chord: KeyChord, times: Int) async -> Outcome {
        if let why = await ready() { return .failed(why) }
        last = 0
        for _ in 0..<min(max(times, 1), 50) {
            guard press(chord) else { return .failed(GuardedInput.refusal) }
            try? await Task.sleep(nanoseconds: 30_000_000)
        }
        return .done("")
    }

    private static func press(_ chord: KeyChord) -> Bool {
        guard let code = code(of: chord.key) else { return true }
        var flags: CGEventFlags = []
        if chord.modifiers.contains(.command) { flags.insert(.maskCommand) }
        if chord.modifiers.contains(.shift) { flags.insert(.maskShift) }
        if chord.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if chord.modifiers.contains(.control) { flags.insert(.maskControl) }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)
            // Arrow and function keys carry their own marks, which have to stay.
            e?.flags = flags.union(e?.flags.intersection([.maskNumericPad, .maskSecondaryFn]) ?? [])
            guard GuardedInput.send(e, to: .keyboard) else { return false }
        }
        return true
    }

    private static func code(of key: KeyChord.Key) -> Int? {
        switch key {
        case .named(let n, _): return n
        case .letter(let c): return layout()[c]
        }
    }

    /// Where each letter is on the keyboard in use, which isn't the same everywhere.
    private static func layout() -> [Character: Int] {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            guard let keys = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return [:] }
            var out: [Character: Int] = [:]
            for code in 0..<51 {
                var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
                guard UCKeyTranslate(keys, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()), UInt32(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &chars) == noErr, length == 1,
                      let c = String(utf16CodeUnits: chars, count: 1).lowercased().first, out[c] == nil else { continue }
                out[c] = code
            }
            return out
        }
    }

    /// For the tests: whether every letter and digit can be found.
    static var knowsLetters: Bool { let l = layout(); return "abcdefghijklmnopqrstuvwxyz0123456789".allSatisfy { l[$0] != nil } }
}

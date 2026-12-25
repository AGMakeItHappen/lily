import AppKit
import Carbon.HIToolbox
import SwiftUI

// Commands that start by themselves or from a key: routines, the startup command, and keyboard shortcuts.

@MainActor
final class Scheduler: ObservableObject {
    static let shared = Scheduler()
    struct Missed: Codable, Hashable, Identifiable { var id = UUID().uuidString; var command: String; var at: Date; var why: String }
    @Published private(set) var missed: [Missed] = []
    private var timer: Timer?
    private var waiting: [(Routine, Date)] = []
    private let store = UserDefaults.standard

    func start() {
        if let d = store.data(forKey: "missedRoutines") { missed = (try? JSONDecoder().decode([Missed].self, from: d)) ?? [] }
        missed.removeAll { $0.at < Date().addingTimeInterval(-7 * 86400) }
        let before = missed.count
        tick()
        if missed.count > before { BarModel.shared.show("\(missed.count - before == 1 ? "A routine was" : "\(missed.count - before) routines were") missed. Type \u{201C}routines\u{201D} to see", error: false) }
        let t = Timer(timeInterval: 10, repeats: true) { _ in MainActor.assumeIsolated { Scheduler.shared.tick() } }
        t.tolerance = 3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = Date(), last = store.object(forKey: "routinesChecked") as? Date ?? now
        store.set(now, forKey: "routinesChecked")
        for r in BarModel.shared.settings.routines where !r.command.isEmpty {
            for t in r.times(after: last, upTo: now) {
                // Late means the Mac slept or Lily was closed. Running it now could be the wrong moment.
                if now.timeIntervalSince(t) > 90 { miss(r.command, t, "The Mac was asleep or Lily was closed") } else { waiting.append((r, t)) }
            }
        }
        while let (r, t) = waiting.first {
            if now.timeIntervalSince(t) > 300 { waiting.removeFirst(); miss(r.command, t, "Something else was running"); continue }
            if BarModel.shared.isOccupied { break }
            waiting.removeFirst()
            if let why = BarModel.shared.runInBackground(r.command, unattended: true, allowed: r.unattended) { miss(r.command, t, why) }
        }
    }

    func miss(_ command: String, _ at: Date, _ why: String) {
        missed.insert(Missed(command: command, at: at, why: why), at: 0)
        if missed.count > 30 { missed.removeLast() }
        store.set(try? JSONEncoder().encode(missed), forKey: "missedRoutines")
    }

    func list() -> Outcome {
        let i = BarModel.shared.interpreter
        let late = missed.prefix(6).map { m in
            Suggestion(title: "Missed: \(m.command)", detail: "\(m.at.formatted(.dateTime.weekday(.abbreviated).hour().minute())). \(m.why)", symbol: "exclamationmark.circle", actions: i.parse(m.command) ?? [.manage], key: m.id)
        }
        let days = Calendar.current.shortWeekdaySymbols
        let next = BarModel.shared.settings.routines.filter(\.on).prefix(6).map { r in
            Suggestion(title: r.command, detail: "\(r.time), " + (r.days.count == 7 ? "every day" : r.days.sorted().map { days[$0 - 1] }.joined(separator: " ")), symbol: "calendar.badge.clock", actions: i.parse(r.command) ?? [.manage], key: r.id)
        }
        if late.isEmpty, next.isEmpty { SettingsWindow.show(tab: 6); return .done("") }
        return .list("Return runs one now", late + next)
    }

    /// Whether macOS opened Lily because someone logged in.
    static func openedAtLogin() -> Bool {
        if let e = NSAppleEventManager.shared().currentAppleEvent, e.eventID == AEEventID(kAEOpenApplication),
           e.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) { return true }
        return ProcessInfo.processInfo.systemUptime < 180
    }
}

// MARK: - Keyboard shortcuts

enum Keys {
    private static let named: [Int: String] = [kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete", kVK_ForwardDelete: "Forward Delete", kVK_LeftArrow: "\u{2190}", kVK_RightArrow: "\u{2192}", kVK_UpArrow: "\u{2191}", kVK_DownArrow: "\u{2193}",
        kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19"]

    /// The shortcut for a key press, or nil if it would get in the way of ordinary typing.
    static func bind(_ event: NSEvent) -> (key: UInt32, modifiers: UInt32, label: String)? {
        let f = event.modifierFlags, code = Int(event.keyCode)
        var m = 0, label = ""
        for (flag, value, sign) in [(NSEvent.ModifierFlags.control, controlKey, "\u{2303}"), (.option, optionKey, "\u{2325}"), (.shift, shiftKey, "\u{21E7}"), (.command, cmdKey, "\u{2318}")] where f.contains(flag) { m |= value; label += sign }
        let name = named[code] ?? event.charactersIgnoringModifiers?.uppercased() ?? ""
        guard !name.isEmpty, m & ~shiftKey != 0 || name.count > 1 && name.hasPrefix("F") && name != "Forward Delete" else { return nil }
        return (UInt32(code), UInt32(m), label + name)
    }

    /// Why a shortcut may be a bad choice, or "". macOS doesn't say what every app uses, so this can't know them all.
    @MainActor
    static func warning(_ key: UInt32, _ modifiers: UInt32, except id: String, among binds: [KeyBind]) -> String {
        if let b = binds.first(where: { $0.id != id && $0.key == key && $0.modifiers == modifiers }) { return "Already used for \(b.app ?? b.command ?? "another one")" }
        let m = Int(modifiers), s = BarModel.shared.settings
        if Hotkey.choices.contains(where: { !$0.id.isEmpty && $0.id == s.hotkey && $0.key == Int(key) && $0.modifiers == m }) || Int(key) == kVK_Space && m == optionKey | shiftKey && s.talkShortcut || Int(key) == kVK_F4 && m == 0 && s.opensWithF4 { return "Lily already uses it" }
        var list: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]],
           all.contains(where: { ($0[kHISymbolicHotKeyEnabled] as? Bool ?? false) && ($0[kHISymbolicHotKeyCode] as? Int) == Int(key) && ($0[kHISymbolicHotKeyModifiers] as? Int) == m }) { return "macOS already uses it" }
        if m == cmdKey || m == cmdKey | shiftKey { return "Apps often use this. It will stop working in them" }
        return Hotkey.shared.isFree(Int(key), m) ? "" : "Another app already uses it"
    }
}

/// A button that takes the next key press as a shortcut.
@MainActor
final class Recorder: ObservableObject {
    static let shared = Recorder()
    @Published private(set) var id: String?
    @Published private(set) var note = ""
    private var monitor: Any?

    func start(_ id: String, _ got: @escaping ((key: UInt32, modifiers: UInt32, label: String)) -> Void) {
        stop()
        self.id = id
        note = ""
        Hotkey.shared.pause() // So its own shortcuts can be typed here.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in
            MainActor.assumeIsolated {
                guard let self else { return }
                if e.keyCode == 53 { self.stop(); return }
                if let b = Keys.bind(e) { got(b); self.stop() } else { self.note = "Hold Control, Option or Command with it" }
            }
            return nil
        }
    }

    func stop() {
        guard id != nil else { return }
        id = nil
        note = ""
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        BarModel.shared.registerShortcuts()
    }
}

// MARK: - Its tab in Customize

struct AutomateTab: View {
    @ObservedObject var state: SettingsState
    @ObservedObject var recorder: Recorder
    @ObservedObject var scheduler: Scheduler
    @Environment(\.look) private var look

    private func heading(_ t: String) -> some View { Text(t).font(look.font(14, .semibold)).foregroundStyle(look.theme.accentTextColor) }
    private func hint(_ t: String) -> some View { Text(t).font(look.font(11)).foregroundStyle(look.theme.quietColor).fixedSize(horizontal: false, vertical: true) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    heading("Keyboard shortcuts")
                    hint("Open an app or run a command from anywhere. Press the box, then the keys.")
                    ForEach($state.shortcuts) { shortcut($0) }
                    HStack {
                        Button("Add app") { state.shortcuts.append(KeyBind(app: "")) }
                        Button("Add command") { state.shortcuts.append(KeyBind(command: "")) }
                    }
                    heading("Routines").padding(.top, 10)
                    hint("Runs a command at a time, while Lily is open. If the Mac was asleep or Lily was closed, it is listed as missed and not run late.")
                    ForEach($state.routines) { routine($0) }
                    Button("Add routine") { state.routines.append(Routine()) }
                    if !scheduler.missed.isEmpty {
                        hint("Missed lately: " + scheduler.missed.prefix(4).map { "\($0.command), \($0.at.formatted(.dateTime.weekday().hour().minute())) (\($0.why.prefix(1).lowercased() + $0.why.dropFirst()))" }.joined(separator: "; "))
                    }
                    heading("When Lily opens at login").padding(.top, 10)
                    TextField("A command to run, such as briefing. Empty means none", text: $state.startupCommand)
                    if state.isPowerful(state.startupCommand) { Toggle("Let it run scripts and clicks without me", isOn: $state.startupUnattended) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
            }
            HStack {
                Button("Save") { state.saveAutomation() }.buttonStyle(ThemedButton(main: true)).keyboardShortcut("s")
                Text(recorder.note.isEmpty ? state.note : recorder.note).foregroundStyle(look.theme.quietColor).lineLimit(3)
            }
        }
        .padding(12).onDisappear { recorder.stop() }
    }

    private func shortcut(_ b: Binding<KeyBind>) -> some View {
        let v = b.wrappedValue, id = v.id, recording = recorder.id == id
        let warning = v.label.isEmpty || recording ? "" : state.warnings[id] ?? ""
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button(recording ? "Press the keys\u{2026}" : v.label.isEmpty ? "Record" : v.label) {
                    if recording { recorder.stop(); return }
                    recorder.start(id) { k in
                        guard let i = state.shortcuts.firstIndex(where: { $0.id == id }) else { return }
                        state.shortcuts[i].key = k.key; state.shortcuts[i].modifiers = k.modifiers; state.shortcuts[i].label = k.label
                        state.warnings[id] = Keys.warning(k.key, k.modifiers, except: id, among: state.shortcuts)
                    }
                }
                .frame(width: 130 * look.scale, alignment: .leading)
                Text(v.app != nil ? "opens" : "runs").foregroundStyle(look.theme.quietColor)
                if v.app != nil {
                    TextField("App", text: Binding(get: { b.wrappedValue.app ?? "" }, set: { b.wrappedValue.app = $0 }))
                    Menu { ForEach(state.appNames, id: \.self) { n in Button(n) { b.wrappedValue.app = n } } } label: { MenuFace(text: "Choose") }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                } else {
                    TextField("A command, as you would type it", text: Binding(get: { b.wrappedValue.command ?? "" }, set: { b.wrappedValue.command = $0 }))
                }
                Button { state.removeShortcut(id) } label: { Image(systemName: "minus") }.help("Remove")
            }
            if !warning.isEmpty { Text(warning).font(look.font(11)).foregroundStyle(look.theme.errorColor) }
        }
    }

    private func routine(_ r: Binding<Routine>) -> some View {
        let v = r.wrappedValue, id = v.id, names = Calendar.current.veryShortWeekdaySymbols, long = Calendar.current.weekdaySymbols, first = Calendar.current.firstWeekday
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("", isOn: r.on).labelsHidden().accessibilityLabel("On")
                TextField("A command, such as briefing", text: r.command)
                ThemedPicker(title: "Hour", options: (0..<24).map { ($0, "\($0 % 12 == 0 ? 12 : $0 % 12) \($0 < 12 ? "AM" : "PM")") }, selection: r.hour, width: 78)
                ThemedPicker(title: "Minute", options: Set(stride(from: 0, to: 60, by: 5) + [v.minute]).sorted().map { ($0, String(format: ":%02d", $0)) }, selection: r.minute, width: 74)
                Button { state.removeRoutine(id) } label: { Image(systemName: "minus") }.help("Remove")
            }
            HStack(spacing: 4) {
                ForEach((0..<7).map { ($0 + first - 1) % 7 + 1 }, id: \.self) { d in
                    let on = v.days.contains(d)
                    Button { if on { r.wrappedValue.days.remove(d) } else { r.wrappedValue.days.insert(d) } } label: {
                        Text(names[d - 1]).font(look.font(12, on ? .semibold : .regular)).foregroundStyle(on ? look.theme.onAccentColor : look.theme.textColor).frame(width: 28 * look.scale, height: 24 * look.scale)
                            .background(look.shape.fill(on ? look.theme.accentColor : look.theme.buttonColor)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(long[d - 1]).accessibilityAddTraits(on ? .isSelected : [])
                }
                if state.isPowerful(v.command) { Toggle("Let it run scripts and clicks without me", isOn: r.unattended).padding(.leading, 12) }
            }
        }
        .padding(10).background(look.shape.fill(look.theme.fieldColor.opacity(0.5))).overlay(look.shape.strokeBorder(look.theme.accentColor.opacity(0.25)))
    }
}

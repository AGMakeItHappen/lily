import AppKit
import AVFoundation
import CoreServices
import EventKit
import QuickLookUI
import ScreenCaptureKit
import SwiftUI
import Vision

// Dictionary, large type, previews, screen text, spoken replies, reminders and the briefing. All of it stays on this Mac.

/// What fills the middle of the interface, under the bar.
enum CenterPanel: Equatable {
    case videos(String)
    case spotify(String)
    case terminal
    case card(Card)

    /// These keep going while the interface is away, so only their own button closes them.
    var keepsGoing: Bool { switch self { case .spotify, .terminal: return true; default: return false } }
}

/// Something to read: a definition or the briefing.
struct Card: Equatable {
    struct Row: Hashable { var symbol: String; var title: String; var detail = "" }
    var title: String
    var text = ""
    var rows: [Row] = []
}

struct CardPanel: View {
    @ObservedObject var model: BarModel
    let card: Card

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(card.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(model.theme.accentTextColor)
                Spacer()
                if !card.text.isEmpty { Button("Copy") { model.runHere(.tool(.copy(card.text, "it"))) } }
                Button { model.closePanel() } label: { Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle()) }.accessibilityLabel("Close")
            }
            .buttonStyle(.plain)
            ViewThatFits(in: .vertical) { inside; ScrollView { inside } }
        }
        .padding(20).frame(maxWidth: 640, alignment: .leading).hud(model.theme, opacity: 0.9)
    }

    private var inside: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(card.rows, id: \.self) { r in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: r.symbol).frame(width: 22).foregroundStyle(model.theme.accentTextColor)
                    Text(r.title).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(r.detail).font(.system(size: 13)).foregroundStyle(model.theme.quietColor)
                }
            }
            if !card.text.isEmpty { Text(card.text).font(.system(size: 14)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}

enum Dictionaries {
    static func define(_ word: String) -> String? {
        let w = word as NSString
        return DCSCopyTextDefinition(nil, w, CFRange(location: 0, length: w.length))?.takeRetainedValue() as String?
    }
}

// MARK: - Large type

@MainActor
enum LargeType {
    private final class Window: NSPanel {
        override var canBecomeKey: Bool { true }
        override func keyDown(with event: NSEvent) { LargeType.close() }
        override func mouseDown(with event: NSEvent) { LargeType.close() }
        override func cancelOperation(_ sender: Any?) { LargeType.close() }
        override func resignKey() { super.resignKey(); LargeType.close() }
    }
    private static var window: Window?

    static func show(_ text: String) {
        close()
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let w = Window(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.level = .modalPanel
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: LargeTypeView(text: text, theme: BarModel.shared.theme).allowsHitTesting(false))
        host.sizingOptions = []
        w.contentView = host
        w.setFrame(screen.frame, display: true)
        window = w
        w.makeKeyAndOrderFront(nil)
    }

    static func close() {
        guard let w = window else { return }
        window = nil
        w.orderOut(nil)
        BarModel.shared.returnIfPinned()
    }
}

struct LargeTypeView: View {
    let text: String
    let theme: Theme
    var body: some View {
        ZStack(alignment: .bottom) {
            theme.surfaceColor.opacity(0.94)
            Text(text).font(.system(size: 260, weight: .semibold)).minimumScaleFactor(0.08).multilineTextAlignment(.center)
                .foregroundStyle(theme.textColor).padding(70).frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("Press any key to close").font(.system(size: 14)).foregroundStyle(theme.quietColor).padding(.bottom, 34)
        }
        .ignoresSafeArea()
    }
}

// MARK: - File previews

@MainActor
final class Preview: NSObject, @preconcurrency QLPreviewPanelDataSource {
    static let shared = Preview()
    private var path = ""
    static var isOpen: Bool { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared()?.isVisible == true }

    func show(_ path: String) {
        guard let panel = QLPreviewPanel.shared() else { return }
        self.path = path
        panel.dataSource = self
        panel.level = .modalPanel // Above the interface.
        panel.reloadData()
        // Left without the keyboard, so the arrow keys keep moving through the list.
        panel.orderFront(nil)
    }
    static func close() { if isOpen { QLPreviewPanel.shared()?.orderOut(nil) } }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { path.isEmpty ? 0 : 1 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! { URL(fileURLWithPath: path) as NSURL }
}

// MARK: - Text on the screen

/// Dims the screen while a box is dragged, then reads that part. The picture only ever exists in memory.
@MainActor
enum ScreenText {
    private final class Window: NSPanel { override var canBecomeKey: Bool { true } }

    private final class Chooser: NSView {
        var done: (NSRect?) -> Void = { _ in }
        private var start: NSPoint?, box = NSRect.zero
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
        override func draw(_ dirty: NSRect) {
            NSColor.black.withAlphaComponent(0.3).setFill()
            bounds.fill()
            if start != nil {
                NSColor.clear.setFill()
                box.fill(using: .copy)
                NSColor(BarModel.shared.theme.secondColor).setStroke()
                let line = NSBezierPath(rect: box); line.lineWidth = 2; line.stroke()
            } else {
                let words = NSAttributedString(string: "Drag a box around the text. Escape cancels", attributes: [.font: NSFont.systemFont(ofSize: 20, weight: .medium), .foregroundColor: NSColor.white])
                let s = words.size()
                words.draw(at: NSPoint(x: bounds.midX - s.width / 2, y: bounds.maxY - 120))
            }
        }
        override func mouseDown(with event: NSEvent) { start = convert(event.locationInWindow, from: nil); box = .zero; needsDisplay = true }
        override func mouseDragged(with event: NSEvent) {
            guard let a = start else { return }
            let b = convert(event.locationInWindow, from: nil)
            box = NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).intersection(bounds)
            needsDisplay = true
        }
        override func mouseUp(with event: NSEvent) { done(box.width > 5 && box.height > 5 ? box : nil) }
        override func keyDown(with event: NSEvent) { if event.keyCode == 53 { done(nil) } }
    }

    static func copy() async -> Outcome {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            return .failed("To read text, Lily needs to see your screen. Allow it in System Settings > Privacy & Security > Screen Recording, then quit and reopen Lily")
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return .failed("No screen was found") }
        BarModel.shared.hide()
        try? await Task.sleep(nanoseconds: 200_000_000)
        let w = Window(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.level = .screenSaver
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = Chooser(frame: NSRect(origin: .zero, size: screen.frame.size))
        w.contentView = view
        w.setFrame(screen.frame, display: true)
        let box: NSRect? = await withCheckedContinuation { c in
            var waiting = true
            view.done = { if waiting { waiting = false; c.resume(returning: $0) } }
            w.makeKeyAndOrderFront(nil)
            w.makeFirstResponder(view)
        }
        w.orderOut(nil)
        guard let box else { return .done("") }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == number }) else { return .failed("The screen couldn't be read") }
            let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            let setup = SCStreamConfiguration()
            setup.sourceRect = CGRect(x: box.minX, y: screen.frame.height - box.maxY, width: box.width, height: box.height)
            setup.width = Int(box.width * screen.backingScaleFactor)
            setup.height = Int(box.height * screen.backingScaleFactor)
            setup.showsCursor = false
            let picture = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingApplications: own, exceptingWindows: []), configuration: setup)
            // Back early, because macOS takes up to a minute to get ready the first time.
            BarModel.shared.reveal()
            BarModel.shared.show("Reading the text. The very first time can take a minute", error: false)
            let text = try await read(picture)
            guard !text.isEmpty else { return .failed("There was no text in that box") }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            let line = text.split(separator: "\n").joined(separator: " ")
            return .done("Copied \u{201C}\(line.prefix(60))\(line.count > 60 ? "\u{2026}" : "")\u{201D}")
        } catch { return .failed("The screen couldn't be read: \(error.localizedDescription)") }
    }

    nonisolated static func read(_ picture: CGImage) async throws -> String {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.automaticallyDetectsLanguage = true
                do { try VNImageRequestHandler(cgImage: picture).perform([request]) } catch { done.resume(throwing: error); return }
                done.resume(returning: (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
            }
        }
    }
}

// MARK: - Spoken replies

@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    /// For "what did you say?"
    private(set) static var last = ""
    private lazy var synth: AVSpeechSynthesizer = { let s = AVSpeechSynthesizer(); s.delegate = self; return s }()
    private var current: ObjectIdentifier?
    var isSpeaking: Bool { current != nil }

    static let voices: [(String, String)] = {
        let mine = Locale.current.language.languageCode?.identifier ?? "en"
        return [("", "The Mac's own")] + AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(mine) }
            .sorted { $0.quality.rawValue != $1.quality.rawValue ? $0.quality.rawValue > $1.quality.rawValue : $0.name < $1.name }.map { ($0.identifier, "\($0.name) (\($0.language))") }
    }()

    /// Says a reply if they are switched on. `always` is for trying a voice.
    func say(_ text: String, always: Bool = false, longest: Int = 1200) {
        if !text.isEmpty { Speaker.last = text }
        let s = BarModel.shared.settings
        guard always || s.speaksReplies, !text.isEmpty, !BarModel.shared.listening else { return }
        let u = AVSpeechUtterance(string: String(text.prefix(longest)))
        u.rate = Float(s.voiceSpeed)
        if !s.voice.isEmpty { u.voice = AVSpeechSynthesisVoice(identifier: s.voice) }
        current = ObjectIdentifier(u)
        // Its own voice must not be able to say its name and set it off.
        BarModel.shared.pauseName()
        synth.stopSpeaking(at: .immediate)
        synth.speak(u)
    }

    /// Resumes waiting for the name only when nothing else is being said.
    func stop() {
        guard isSpeaking else { return }
        current = nil
        synth.stopSpeaking(at: .immediate)
        BarModel.shared.waitForName()
    }

    private func ended(_ id: ObjectIdentifier) {
        guard current == id else { return }
        current = nil
        BarModel.shared.waitForName()
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { let id = ObjectIdentifier(u); DispatchQueue.main.async { MainActor.assumeIsolated { Speaker.shared.ended(id) } } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { let id = ObjectIdentifier(u); DispatchQueue.main.async { MainActor.assumeIsolated { Speaker.shared.ended(id) } } }
}

// MARK: - Reminders and the briefing

@MainActor
enum Reminders {
    private static let store = EKEventStore()
    static let needsPermission = "Allow Lily in System Settings > Privacy & Security > Reminders"
    static var isAllowed: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    static func ask() async -> Bool { if isAllowed { return true }; return (try? await store.requestFullAccessToReminders()) ?? false }

    static func add(_ r: Reminder) async -> Outcome {
        let day = Calendar.current.startOfDay(for: Date())
        if let d = r.date, r.hasTime ? d <= Date() : d < day { return .failed("That time has already passed: \(r.when())") }
        guard await ask() else { return .failed(needsPermission) }
        guard let list = store.defaultCalendarForNewReminders() else { return .failed("Open Reminders once and make a list first") }
        let e = EKReminder(eventStore: store)
        e.title = r.title
        e.calendar = list
        if let d = r.date {
            e.dueDateComponents = Calendar.current.dateComponents(r.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: d)
            if r.hasTime { e.addAlarm(EKAlarm(absoluteDate: d)) }
        }
        do { try store.save(e, commit: true) } catch { return .failed("It couldn't be saved: \(error.localizedDescription)") }
        return .done("I'll remind you: \(r.title). \(r.when())")
    }

    /// Everything that isn't done, the soonest first.
    private static func open() async -> [(id: String, title: String, date: Date?, timed: Bool)] {
        await withCheckedContinuation { done in
            store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) { list in
                done.resume(returning: (list ?? []).map { ($0.calendarItemIdentifier, $0.title ?? "Untitled", $0.dueDateComponents.flatMap { Calendar.current.date(from: $0) }, $0.dueDateComponents?.hour != nil) }
                    .sorted { ($0.2 ?? .distantFuture, $0.1) < ($1.2 ?? .distantFuture, $1.1) })
            }
        }
    }

    static func list() async -> Outcome {
        guard await ask() else { return .failed(needsPermission) }
        let all = await open()
        guard !all.isEmpty else { return .done("Nothing is waiting. Your reminders are all done") }
        return .list("\(all.count) to do. Return ticks one off", all.prefix(8).map { r in
            let when = r.date.map { $0 < Date() ? "Overdue, " + $0.formatted(.dateTime.day().month()) : $0.formatted(r.timed ? .dateTime.weekday().day().month().hour().minute() : .dateTime.weekday().day().month()) } ?? "No date"
            return Suggestion(title: r.title, detail: when, symbol: "circle", actions: [.tool(.ability(.reminders(.done(r.title))))])
        })
    }

    static func finish(_ words: String) async -> Outcome {
        guard await ask() else { return .failed(needsPermission) }
        let key = Interpreter.squash(words), all = await open()
        let exact = all.filter { Interpreter.squash($0.title) == key }, hits = exact.isEmpty ? all.filter { !key.isEmpty && Interpreter.squash($0.title).contains(key) } : [exact[0]]
        guard let hit = hits.first else { return .failed("No reminder is called \u{201C}\(words)\u{201D}") }
        guard hits.count == 1 else { return .list("Which one?", hits.prefix(8).map { r in Suggestion(title: r.title, detail: "Tick it off", symbol: "circle", actions: [.tool(.ability(.reminders(.done(r.title))))]) }) }
        guard let r = store.calendarItem(withIdentifier: hit.id) as? EKReminder else { return .failed("It isn't there any more") }
        r.isCompleted = true
        do { try store.save(r, commit: true) } catch { return .failed("It couldn't be ticked off: \(error.localizedDescription)") }
        return .done("Done: \(hit.title)")
    }

    /// What is due by the end of today, with what is overdue.
    static func due() async -> [Card.Row] {
        guard isAllowed, let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) else { return [] }
        let found: [(String, Date?, Bool)] = await withCheckedContinuation { done in
            store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)) { list in
                done.resume(returning: (list ?? []).map { ($0.title ?? "Untitled", $0.dueDateComponents.flatMap { Calendar.current.date(from: $0) }, $0.dueDateComponents?.hour != nil) })
            }
        }
        let today = Calendar.current.startOfDay(for: Date())
        return found.sorted { ($0.1 ?? .distantPast) < ($1.1 ?? .distantPast) }.prefix(8).map { title, d, timed in
            Card.Row(symbol: "checklist", title: title, detail: d.map { $0 < today ? "Overdue" : timed ? $0.formatted(date: .omitted, time: .shortened) : "Today" } ?? "")
        }
    }
}

@MainActor
enum Briefing {
    static func make() async -> Card {
        let model = BarModel.shared, hour = Calendar.current.component(.hour, from: Date())
        var rows: [Card.Row] = []
        if let city = model.settings.widgets.first(where: { $0.kind == .weather && !$0.value.isEmpty })?.value {
            await WeatherCenter.shared.update(city)
            if let r = WeatherCenter.shared.reports[city] {
                let (words, symbol) = WeatherCenter.words(r.code)
                rows.append(.init(symbol: symbol, title: "\(Int(r.degrees.rounded()))\u{00B0} in \(r.place)\(words.isEmpty ? "" : ", \(words.lowercased())")", detail: "\(Int(r.low.rounded()))\u{00B0} to \(Int(r.high.rounded()))\u{00B0}"))
            } else { rows.append(.init(symbol: "cloud", title: WeatherCenter.shared.problems[city] ?? "The weather isn't available right now")) }
        }
        // Run by a schedule, nobody is there to answer a permission question.
        if Runner.unattended ? Events.isAllowed : await Events.shared.ask() {
            let today = Events.shared.today()
            rows += today.isEmpty ? [.init(symbol: "calendar", title: "No more events today")] : today
        } else { rows.append(.init(symbol: "calendar", title: "Calendar isn't allowed yet", detail: "System Settings > Privacy & Security")) }
        if Runner.unattended ? Reminders.isAllowed : await Reminders.ask() {
            let due = await Reminders.due()
            rows += due.isEmpty ? [.init(symbol: "checklist", title: "No reminders due")] : due
        } else { rows.append(.init(symbol: "checklist", title: "Reminders aren't allowed yet", detail: "System Settings > Privacy & Security")) }
        if let b = SystemStats.readBattery() { rows.append(.init(symbol: "battery.75percent", title: "Battery at \(Int((b * 100).rounded()))%")) }
        return Card(title: hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening", rows: rows)
    }

    static func spoken(_ c: Card) -> String { ([c.title] + c.rows.map { $0.detail.isEmpty ? $0.title : "\($0.title), \($0.detail)" }).joined(separator: ". ") }
}

// MARK: - 1Password

/// Only ever opens the app. Lily never sees what is kept in it.
@MainActor
enum Passwords {
    static func open(_ query: String) async -> Outcome {
        let space = NSWorkspace.shared
        if space.urlForApplication(withBundleIdentifier: "com.1password.1password") == nil, space.urlForApplication(withBundleIdentifier: "com.agilebits.onepassword7") != nil,
           let u = Interpreter.fill("onepassword7://search/{query}", query), !query.isEmpty { return space.open(u) ? .done("") : .failed("1Password didn't open") }
        guard let app = space.urlForApplication(withBundleIdentifier: "com.1password.1password") ?? space.urlForApplication(withBundleIdentifier: "com.agilebits.onepassword7") else {
            let apple = AppEntry(name: "Passwords", path: "/System/Applications/Passwords.app")
            return .list("1Password isn't installed on this Mac", FileManager.default.fileExists(atPath: apple.path) ? [BarModel.shared.interpreter.describe([.openApp(apple)])] : [])
        }
        do { _ = try await space.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) } catch { return .failed("1Password didn't open: \(error.localizedDescription)") }
        // Version 8 dropped the link that opened it on a search, so the words are left ready to paste.
        if query.isEmpty { return .done("") }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(query, forType: .string)
        return .done("Copied \u{201C}\(query)\u{201D}. Paste it into 1Password's search")
    }
}

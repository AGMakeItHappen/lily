import AppKit
import SwiftUI

/// Plays a click plan with the real mouse pointer.
@MainActor
enum Clicker {
    private(set) static var isRunning = false
    private static var stopped = false
    /// Whether Escape ended the last run early.
    static var wasStopped: Bool { stopped }

    static var isAllowed: Bool { CGPreflightPostEventAccess() }

    /// Replaced in tests, which must never bring up a question from macOS.
    static var request: () -> Void = { CGRequestPostEventAccess() }
    static func askForPermission() -> Outcome {
        request()
        return .failed("macOS needs your permission before Lily can click. Open System Settings > Privacy & Security and allow Lily under Accessibility, or under System & App Protection Override on macOS 27.3 and later. Then try again")
    }

    static func run(_ plan: ClickPlan) async -> Outcome {
        guard !isRunning else { return .failed("Clicks are already running. Press Escape to stop them") }
        guard isAllowed else { return askForPermission() }
        isRunning = true
        stopped = false
        Hotkey.shared.grabEscape { stopped = true }
        defer { Hotkey.shared.releaseEscape(); isRunning = false }
        // The interface covers the screen, so it has to be out of the way before the first click.
        BarModel.shared.hide()
        try? await Task.sleep(nanoseconds: 250_000_000)

        var done = 0
        for (point, wait) in plan.timeline() {
            let end = Date().addingTimeInterval(wait)
            while !stopped, end.timeIntervalSinceNow > 0 {
                try? await Task.sleep(nanoseconds: UInt64(min(end.timeIntervalSinceNow, 0.05).clamped * 1_000_000_000))
            }
            if stopped { return .done("Stopped after \(done) click\(done == 1 ? "" : "s")") }
            guard await click(at: location(point, on: plan.display), point.kind) else { return .failed(GuardedInput.refusal) }
            done += 1
        }
        return .done("")
    }


    /// Returns false, without clicking, when a protected app is what would be clicked.
    static func click(at place: CGPoint, _ kind: ClickKind) async -> Bool {
        let right = kind == .right
        let down: CGEventType = right ? .rightMouseDown : .leftMouseDown, up: CGEventType = right ? .rightMouseUp : .leftMouseUp
        func post(_ type: CGEventType, _ state: Int64) -> Bool {
            let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: place, mouseButton: right ? .right : .left)
            e?.setIntegerValueField(.mouseEventClickState, value: state)
            return GuardedInput.send(e, to: .point(place), letsGo: type == up)
        }
        guard post(.mouseMoved, 0) else { return false }
        for n in 1...(kind == .double ? 2 : 1) {
            guard post(down, Int64(n)) else { return false }
            // Games and some apps miss a press that is let go in the same instant.
            try? await Task.sleep(nanoseconds: 15_000_000)
            _ = post(up, Int64(n))
        }
        return true
    }

    /// Screen coordinates here count down from the top left of the main display.
    private static func location(_ p: ClickPoint, on display: Int) -> CGPoint {
        guard let x = p.x, let y = p.y, let main = NSScreen.screens.first else {
            return CGEvent(source: nil)?.location ?? .zero
        }
        let f = (NSScreen.screens.indices.contains(display) ? NSScreen.screens[display] : main).frame
        return CGPoint(x: f.minX + min(max(x, 0), 1) * (f.width - 1), y: main.frame.maxY - f.maxY + min(max(y, 0), 1) * (f.height - 1))
    }
}

private extension Double { var clamped: Double { Swift.max(self, 0) } }

// MARK: - The screen for choosing where to click

struct DraftPoint: Identifiable, Equatable {
    let id = UUID()
    var point: ClickPoint
}

@MainActor
final class ClickDraft: ObservableObject {
    @Published var points: [DraftPoint] = []
    @Published var selected: UUID?
    @Published var startDelay = 0.0
    @Published var rounds = 1
    @Published var keyword = ""
    @Published var note = ""
    /// Where the controls have been dragged to. Kept here because SwiftUI's @State only builds with the full Xcode.
    @Published var barOffset = CGSize.zero
    var barStart = CGSize.zero
    var display = 0
    /// Set when choosing clicks for a step in the command editor, instead of saving a new command.
    var use: ((ClickPlan) -> Void)?

    var plan: ClickPlan { ClickPlan(points: points.map(\.point), startDelay: startDelay, rounds: rounds, display: display) }

    func add(_ x: Double, _ y: Double) {
        // A new place starts with the settings of the one before it.
        var p = points.last?.point ?? ClickPoint()
        p.x = x
        p.y = y
        let d = DraftPoint(point: p)
        points.append(d)
        selected = d.id
        note = ""
    }

    func removeSelected() {
        points.removeAll { $0.id == selected }
        selected = points.last?.id
    }
}

@MainActor
enum ClickPicker {
    private static var panel: PickerPanel?
    static var isOpen: Bool { panel != nil }
    private static var draft = ClickDraft()

    static func show(_ plan: ClickPlan? = nil, use: ((ClickPlan) -> Void)? = nil) {
        close()
        BarModel.shared.hide()
        let mouse = NSEvent.mouseLocation
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        var index = screens.firstIndex { $0.frame.contains(mouse) } ?? 0
        if let plan, screens.indices.contains(plan.display) { index = plan.display }
        draft = ClickDraft()
        draft.display = index
        draft.use = use
        if let plan {
            draft.points = plan.points.map { DraftPoint(point: $0) }
            draft.selected = draft.points.first?.id
            draft.startDelay = plan.startDelay
            draft.rounds = plan.rounds
        }
        let p = PickerPanel(contentRect: screens[index].frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: PickerView(draft: draft, model: .shared))
        host.sizingOptions = []
        p.contentView = host
        p.setFrame(screens[index].frame, display: true)
        panel = p
        p.makeKeyAndOrderFront(nil)
    }

    static func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    static func cancel() {
        let back = draft.use != nil
        close()
        if back { SettingsWindow.bringBack() } else if BarModel.shared.settings.pinned { BarModel.shared.reveal() }
    }

    /// Typing in a number box only counts once the box is left.
    private static func finishTyping() { panel?.makeFirstResponder(nil) }

    static func test() {
        finishTyping()
        guard !draft.points.isEmpty else { draft.note = "Click somewhere on the screen first."; return }
        let plan = draft.plan, mine = panel
        mine?.orderOut(nil)
        Task {
            let result = await Clicker.run(plan)
            guard panel === mine else { return }
            switch result {
            case .failed(let why): draft.note = why
            case .done(let text): draft.note = text.isEmpty ? "Test finished." : text
            case .files, .list: break
            }
            mine?.makeKeyAndOrderFront(nil)
        }
    }

    static func save() {
        finishTyping()
        guard !draft.points.isEmpty else { draft.note = "Click somewhere on the screen first."; return }
        let plan = draft.plan
        if let use = draft.use {
            use(plan)
            close()
            SettingsWindow.bringBack()
            return
        }
        let keyword = draft.keyword.trimmingCharacters(in: .whitespaces)
        guard !Interpreter.squash(keyword).isEmpty else { draft.note = "Type the keyword that should start these clicks."; return }
        let command = Command(name: keyword.prefix(1).uppercased() + keyword.dropFirst(), phrases: [keyword], steps: [Step(kind: .click, clicks: plan)])
        do {
            try BarModel.shared.store.save(command, file: nil)
            ScriptApproval.approve(plan)
            close()
            BarModel.shared.reveal()
            BarModel.shared.show("Saved. Type or say \u{201C}\(keyword)\u{201D} to run it", error: false)
        } catch { draft.note = "Couldn't save: \(error.localizedDescription)" }
    }
}

private final class PickerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 { ClickPicker.cancel(); return }
        super.sendEvent(event)
    }
}

struct PickerView: View {
    @ObservedObject var draft: ClickDraft
    @ObservedObject var model: BarModel
    private var look: Look { Look(model.settings) }
    private var theme: Theme { look.theme }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.22).contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { t in
                        draft.add(t.location.x / geo.size.width, t.location.y / geo.size.height)
                    })
                if draft.points.isEmpty {
                    Text("Click anywhere to mark where Lily should click").font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white).shadow(radius: 6).allowsHitTesting(false)
                }
                ForEach(Array(draft.points.enumerated()), id: \.element.id) { index, item in
                    if let x = item.point.x, let y = item.point.y {
                        marker(index + 1, on: item.id == draft.selected)
                            .position(x: x * geo.size.width, y: y * geo.size.height)
                            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("screen")).onChanged { d in
                                draft.selected = item.id
                                guard abs(d.translation.width) + abs(d.translation.height) > 3,
                                      let i = draft.points.firstIndex(where: { $0.id == item.id }) else { return }
                                draft.points[i].point.x = min(max(d.location.x / geo.size.width, 0), 1)
                                draft.points[i].point.y = min(max(d.location.y / geo.size.height, 0), 1)
                            })
                    }
                }
                VStack {
                    Spacer()
                    controls.offset(draft.barOffset).padding(.bottom, 110)
                }
            }
            .coordinateSpace(name: "screen")
        }
        .ignoresSafeArea()
    }

    private func marker(_ number: Int, on: Bool) -> some View {
        ZStack {
            Circle().fill(theme.accentColor.opacity(on ? 1 : 0.75)).frame(width: 34, height: 34)
            Circle().strokeBorder(.white, lineWidth: on ? 3 : 1.5).frame(width: 34, height: 34)
            Text("\(number)").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.onAccentColor)
        }
        .shadow(radius: 4).accessibilityLabel("Place \(number)")
    }

    private var selectedIndex: Int? { draft.points.firstIndex { $0.id == draft.selected } }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 16) {
                if let i = selectedIndex {
                    Text("Place \(i + 1)").font(look.font(14, .semibold)).fixedSize()
                    ThemedTabs(title: "Kind", options: ClickKind.allCases.map { ($0, $0.label) }, selection: field(i, \.kind))
                    NumberBox(title: "Clicks", value: Binding(get: { Double(draft.points.indices.contains(i) ? draft.points[i].point.count : 1) },
                                                             set: { field(i, \.count).wrappedValue = Int($0) }), range: 1...Double(ClickPlan.maxClicks), step: 1)
                    NumberBox(title: "Seconds between", value: field(i, \.delay), range: 0.01...3600, step: 0.1)
                    NumberBox(title: "Then wait", value: field(i, \.pause), range: 0.01...3600, step: 0.5)
                    Button { draft.removeSelected() } label: { Image(systemName: "trash") }.help("Remove this place")
                } else {
                    Text("Click the screen to add places. Drag a number to move it.").foregroundStyle(theme.quietColor)
                }
            }
            .frame(minHeight: 46)
            Rectangle().fill(theme.accentColor.opacity(0.35)).frame(height: 1)
            HStack(alignment: .bottom, spacing: 16) {
                NumberBox(title: "Start after", value: $draft.startDelay, range: 0...3600, step: 1)
                NumberBox(title: "Repeat all", value: Binding(get: { Double(draft.rounds) }, set: { draft.rounds = Int($0) }),
                          range: 1...Double(ClickPlan.maxClicks), step: 1)
                Spacer(minLength: 20)
                Button("Cancel") { ClickPicker.cancel() }
                Button("Test") { ClickPicker.test() }
                if draft.use == nil {
                    TextField("Keyword, such as start game", text: $draft.keyword).frame(width: 200)
                        .onSubmit { ClickPicker.save() }
                }
                Button(draft.use == nil ? "Save" : "Use these clicks") { ClickPicker.save() }.buttonStyle(ThemedButton(main: true))
            }
            Text(draft.note.isEmpty ? "\(draft.points.isEmpty ? "No clicks yet" : draft.plan.summary). Press Escape to stop clicks while they run." : draft.note)
                .font(look.font(12)).foregroundStyle(theme.quietColor).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18).frame(width: 820 * max(look.scale, 1)).themed(look)
        .contentShape(Rectangle())
        .onTapGesture {} // Keeps a click on the controls from adding a place underneath.
        .gesture(DragGesture(coordinateSpace: .named("screen"))
            .onChanged { draft.barOffset = CGSize(width: draft.barStart.width + $0.translation.width, height: draft.barStart.height + $0.translation.height) }
            .onEnded { _ in draft.barStart = draft.barOffset })
        .card(look)
    }

    private func field<T>(_ i: Int, _ key: WritableKeyPath<ClickPoint, T>) -> Binding<T> {
        Binding(get: { draft.points.indices.contains(i) ? draft.points[i].point[keyPath: key] : ClickPoint()[keyPath: key] },
                set: { if draft.points.indices.contains(i) { draft.points[i].point[keyPath: key] = $0 } })
    }
}

private struct NumberBox: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    private var kept: Binding<Double> {
        Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) })
    }

    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(look.font(11)).fixedSize()
            HStack(spacing: 2) {
                TextField(title, value: kept, format: .number.precision(.fractionLength(0...2))).labelsHidden().frame(width: 58 * look.scale)
                VStack(spacing: 1) {
                    nudge("chevron.up", "More", step)
                    nudge("chevron.down", "Less", -step)
                }
            }
        }
    }

    private func nudge(_ symbol: String, _ name: String, _ by: Double) -> some View {
        Button { kept.wrappedValue = value + by } label: {
            Image(systemName: symbol).font(look.font(8, .bold)).frame(width: 20, height: 12 * look.scale).background(look.theme.buttonColor).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("\(name), \(title)")
    }
}

import AppKit
import ApplicationServices
import SwiftUI

/// Lies over the screen with a number on everything that can be clicked, or a grid. A number is said, typed or clicked.
@MainActor
enum NumberOverlay {
    private static var panel: OverlayPanel?
    static let state = OverlayState()
    static var isOpen: Bool { panel != nil }

    static func numbers() async -> Outcome {
        guard Clicker.isAllowed, AXIsProcessTrusted() else { return Clicker.askForPermission() }
        guard let app = GuardedInput.frontApp(), let (screen, area) = place() else { return .failed("No app is in front") }
        if GuardedInput.isProtected(app.processIdentifier) { return .failed(GuardedInput.refusal) }
        BarModel.shared.hide()
        BarModel.shared.staysAway = true
        try? await Task.sleep(nanoseconds: 300_000_000)
        let found = await Pressable.find(in: app.processIdentifier, area: area)
        guard !found.isEmpty else { return .failed("\(app.localizedName ?? "That app") doesn't say what can be clicked in it. Try \u{201C}show grid\u{201D}") }
        state.start(.numbers(found.map { CGPoint(x: $0.midX, y: $0.midY) }), area: area)
        show(screen)
        return .done("")
    }

    static func grid() async -> Outcome {
        guard Clicker.isAllowed else { return Clicker.askForPermission() }
        guard let (screen, area) = place() else { return .failed("No screen was found") }
        BarModel.shared.hide()
        BarModel.shared.staysAway = true
        state.start(.grid(GridPlace(area)), area: area)
        show(screen)
        return .done("")
    }

    /// The screen with the pointer, and the same counted down from the top left of the main display.
    private static func place() -> (NSScreen, CGRect)? {
        let mouse = NSEvent.mouseLocation
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main, let main = NSScreen.screens.first else { return nil }
        return (s, CGRect(x: s.frame.minX, y: main.frame.maxY - s.frame.maxY, width: s.frame.width, height: s.frame.height))
    }

    private static func show(_ screen: NSScreen) {
        close()
        let p = OverlayPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: OverlayView(state: state, look: Look(BarModel.shared.settings)))
        host.sizingOptions = []
        p.contentView = host
        p.setFrame(screen.frame, display: true)
        panel = p
        p.makeKeyAndOrderFront(nil)
        BarModel.shared.listenOn()
    }

    static func close() { panel?.orderOut(nil); panel = nil }

    /// Returns what to say if it wasn't an answer.
    static func heard(_ words: String) -> String? {
        guard let a = OverlayAnswer.parse(words) else { return "Say a number, or \u{201C}cancel\u{201D}" }
        answer(a)
        return nil
    }

    static func answer(_ a: OverlayAnswer) {
        state.typed = ""
        switch a {
        case .close: close()
        case .back: if !state.back() { close() } else { BarModel.shared.listenOn() }
        case .drag(let a, let b):
            let points: [CGPoint]
            switch state.kind {
            case .numbers(let all): points = all
            case .grid(let g): points = (1...9).map { let c = GridPlace.cell($0, of: g.area); return CGPoint(x: c.midX, y: c.midY) }
            }
            guard points.indices.contains(a - 1), points.indices.contains(b - 1) else { state.note = "There is no \(max(a, b))"; BarModel.shared.listenOn(); return }
            close()
            BarModel.shared.stopListening()
            Task {
                try? await Task.sleep(nanoseconds: 150_000_000)
                if case .failed(let why) = await Pointer.shared.drag(points[a - 1], points[b - 1]) { BarModel.shared.reveal(); BarModel.shared.show(why, error: true) } else { BarModel.shared.followUp() }
            }
        case .here(let kind): if case .grid(let g) = state.kind { press(CGPoint(x: g.area.midX, y: g.area.midY), kind) }
        case .pick(let n, let kind):
            switch state.kind {
            case .numbers(let all):
                guard all.indices.contains(n - 1) else { state.note = "There is no \(n)"; BarModel.shared.listenOn(); return }
                press(all[n - 1], kind)
            case .grid(var g):
                guard (1...9).contains(n) else { state.note = "The grid goes from 1 to 9"; BarModel.shared.listenOn(); return }
                // "Double click 5" does it there. Only "5" looks closer.
                if kind != .left || !g.canZoom { let c = GridPlace.cell(n, of: g.area); press(CGPoint(x: c.midX, y: c.midY), kind); return }
                g.zoom(n)
                state.note = ""
                state.kind = .grid(g)
                BarModel.shared.listenOn()
            }
        }
    }

    private static func press(_ at: CGPoint, _ kind: ClickKind) {
        close()
        BarModel.shared.stopListening()
        Task {
            // The app underneath gets its keyboard back before the click.
            try? await Task.sleep(nanoseconds: 150_000_000)
            if !(await Clicker.click(at: at, kind)) { BarModel.shared.reveal(); BarModel.shared.show(GuardedInput.refusal, error: true) } else { BarModel.shared.followUp() }
        }
    }

    /// Digits collect until no longer number is possible, so 3 of 25 waits for Return but 7 doesn't.
    static func key(_ digit: Int) {
        let n = (Int(state.typed) ?? 0) * 10 + digit
        guard n > 0, n <= state.count else { state.typed = ""; state.note = "There is no \(n)"; return }
        state.note = ""
        state.typed = "\(n)"
        if n * 10 > state.count { answer(.pick(n, .left)) }
    }
    static func enter() { if let n = Int(state.typed) { answer(.pick(n, .left)) } else { answer(.here(.left)) } }
}

@MainActor
final class OverlayState: ObservableObject {
    enum Kind { case numbers([CGPoint]), grid(GridPlace) }
    @Published var kind = Kind.numbers([])
    @Published var typed = ""
    @Published var note = ""
    private(set) var area = CGRect.zero
    var count: Int { if case .numbers(let p) = kind { return p.count }; return 9 }

    func start(_ k: Kind, area: CGRect) { kind = k; typed = ""; note = ""; self.area = area }
    func back() -> Bool {
        guard case .grid(var g) = kind, g.back() else { return false }
        kind = .grid(g)
        return true
    }
}

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown else { return super.sendEvent(event) }
        switch event.keyCode {
        case 53: NumberOverlay.answer(.close)
        case 36, 76: NumberOverlay.enter()
        case 51: if NumberOverlay.state.typed.isEmpty { NumberOverlay.answer(.back) } else { NumberOverlay.state.typed.removeLast() }
        default: if let n = Int(event.charactersIgnoringModifiers ?? "") { NumberOverlay.key(n) }
        }
    }
}

struct OverlayView: View {
    @ObservedObject var state: OverlayState
    let look: Look
    private var theme: Theme { look.theme }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.08).contentShape(Rectangle()).onTapGesture { NumberOverlay.answer(.close) }
            switch state.kind {
            case .numbers(let places):
                ForEach(Array(places.enumerated()), id: \.offset) { n, p in
                    let fits = state.typed.isEmpty || "\(n + 1)".hasPrefix(state.typed)
                    tag("\(n + 1)").opacity(fits ? 1 : 0.15).position(x: p.x - state.area.minX, y: p.y - state.area.minY)
                        .onTapGesture { NumberOverlay.answer(.pick(n + 1, .left)) }
                }
            case .grid(let g):
                let r = g.area.offsetBy(dx: -state.area.minX, dy: -state.area.minY)
                ForEach(1..<10) { n in
                    let c = GridPlace.cell(n, of: r)
                    Rectangle().strokeBorder(theme.accentColor.opacity(0.9), lineWidth: 1).background(Color.black.opacity(0.06))
                        .frame(width: c.width, height: c.height)
                        .overlay { if c.width > 34, c.height > 24 { tag("\(n)") } }
                        .position(x: c.midX, y: c.midY).onTapGesture { NumberOverlay.answer(.pick(n, .left)) }
                }
            }
            Text(line).font(look.font(15, .medium)).foregroundStyle(theme.textColor).padding(14).card(look)
                .frame(maxWidth: .infinity, alignment: .center).padding(.top, 44).allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    private var line: String {
        let start = state.note.isEmpty ? "" : state.note + ". "
        if !state.typed.isEmpty { return "\(start)\(state.typed): Return clicks it, or type another digit" }
        if case .grid = state.kind { return start + "Say or type a number to look closer, then \u{201C}click\u{201D} or Return. \u{201C}Back\u{201D} goes back, Escape cancels" }
        return start + "Say or type a number. \u{201C}Double click 4\u{201D} and \u{201C}right click 4\u{201D} work too. Escape cancels"
    }

    private func tag(_ t: String) -> some View {
        Text(t).font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(theme.onAccentColor)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(theme.accentColor)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.8)))
            .shadow(color: .black.opacity(0.4), radius: 2)
    }
}

/// Everything in an app's front window and menu bar that says it can be pressed or typed in.
enum Pressable {
    private static let roles: Set<String> = ["AXButton", "AXLink", "AXMenuItem", "AXMenuBarItem", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXDisclosureTriangle",
                                             "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox", "AXSlider", "AXIncrementor", "AXColorWell", "AXTab", "AXSwitch"]

    static func find(in pid: pid_t, area: CGRect) async -> [CGRect] {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                func read(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
                    var v: CFTypeRef?
                    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
                }
                func element(_ v: CFTypeRef?) -> AXUIElement? { v.flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil } }
                func box(_ e: AXUIElement) -> CGRect? {
                    guard let p = read(e, kAXPositionAttribute), let s = read(e, kAXSizeAttribute), CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
                    var o = CGPoint.zero, z = CGSize.zero
                    return AXValueGetValue(p as! AXValue, .cgPoint, &o) && AXValueGetValue(s as! AXValue, .cgSize, &z) ? CGRect(origin: o, size: z) : nil
                }
                let root = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(root, 0.3)
                // Apps built on Electron only describe their buttons after being asked to.
                if AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success { usleep(250_000) }
                var found: [CGRect] = [], queue: [(AXUIElement, CGRect)] = []
                if let w = element(read(root, kAXFocusedWindowAttribute)) ?? element(read(root, kAXMainWindowAttribute)) { queue.append((w, (box(w) ?? area).intersection(area))) }
                if let bar = element(read(root, kAXMenuBarAttribute)) { for item in read(bar, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let b = box(item) { found.append(b) } } }
                var next = 0
                let deadline = Date().addingTimeInterval(1.8)
                while next < queue.count, next < 5000, Date() < deadline {
                    let (e, seen) = queue[next]
                    next += 1
                    let role = read(e, kAXRoleAttribute) as? String ?? "", b = box(e)
                    if let b, roles.contains(role), (read(e, kAXEnabledAttribute) as? Bool) != false { found.append(b.intersection(seen)) }
                    // What scrolled out of view inside a scroll area isn't there to click.
                    let inside = role == "AXScrollArea" ? b.map { $0.intersection(seen) } ?? seen : seen
                    if inside.isNull || inside.isEmpty { continue }
                    let children = (read(e, "AXVisibleChildren") as? [AXUIElement]) ?? (read(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []
                    queue += children.map { ($0, inside) }
                }
                done.resume(returning: tidy(found, area: area))
            }
        }
    }

    /// Leaves out what is too small or on top of another, and counts from the top left down.
    static func tidy(_ all: [CGRect], area: CGRect) -> [CGRect] {
        var out: [CGRect] = []
        for r in all where !r.isNull && r.width > 5 && r.height > 5 && area.contains(CGPoint(x: r.midX, y: r.midY)) {
            if !out.contains(where: { abs($0.midX - r.midX) < 12 && abs($0.midY - r.midY) < 10 }) { out.append(r) }
        }
        let row = { (r: CGRect) in Int(r.midY / 14) }
        return Array(out.sorted { row($0) == row($1) ? $0.midX < $1.midX : row($0) < row($1) }.prefix(300))
    }
}

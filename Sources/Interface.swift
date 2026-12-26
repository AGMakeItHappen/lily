import AppKit
import SwiftUI

extension Color {
    init(hex: String) {
        let (r, g, b) = Theme.rgb(hex) ?? (0.5, 0.4, 0.8)
        self.init(.sRGB, red: r, green: g, blue: b)
    }
}

extension Theme {
    var surfaceColor: Color { Color(hex: surface) }
    var textColor: Color { Color(hex: text) }
    /// For lines and fills. Words use accentTextColor.
    var accentColor: Color { Color(hex: accent) }
    var secondColor: Color { Color(hex: second) }
    var accentTextColor: Color { Color(hex: accentText) }
    var onAccentColor: Color { Color(hex: onAccent) }
    var quietColor: Color { Color(hex: quiet) }
    var errorColor: Color { Color(hex: error) }
    var fieldColor: Color { Color(hex: field) }
    var buttonColor: Color { Color(hex: button) }
}

extension View {
    /// A solid card, for controls that must stay readable over anything.
    func card(_ look: Look) -> some View {
        let shape = RoundedRectangle(cornerRadius: look.rounded ? 16 : 0, style: .continuous), theme = look.theme
        return self
            .background(shape.fill(theme.surfaceColor.opacity(max(look.opacity, 0.9))))
            .overlay(shape.strokeBorder(theme.accentColor.opacity(0.35)))
            .overlay { if !look.rounded { Brackets().stroke(theme.secondColor, lineWidth: 2) } }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
    }

    /// A see-through panel of the display, with bright corner brackets.
    func hud(_ theme: Theme, opacity: Double) -> some View {
        let rounded = BarModel.shared.settings.roundedCorners, shape = RoundedRectangle(cornerRadius: rounded ? 14 : 0, style: .continuous)
        return self
            .clipShape(shape)
            .background(shape.fill(theme.surfaceColor.opacity(opacity)))
            .overlay(shape.strokeBorder(theme.accentColor.opacity(rounded ? 0.6 : 0.25), lineWidth: 1))
            .overlay { if !rounded { Brackets().stroke(theme.secondColor, lineWidth: 2).shadow(color: theme.secondColor.opacity(0.8), radius: 5) } }
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
            .tracked()
    }
}

struct Brackets: Shape {
    func path(in r: CGRect) -> Path {
        let n = min(16, r.width / 4, r.height / 4)
        var p = Path()
        for (x, y, dx, dy) in [(r.minX, r.minY, n, n), (r.maxX, r.minY, -n, n), (r.minX, r.maxY, n, -n), (r.maxX, r.maxY, -n, -n)] {
            p.move(to: CGPoint(x: x + dx, y: y))
            p.addLine(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x, y: y + dy))
        }
        return p
    }
}

/// A display spread across the whole screen: the command bar at the top, widgets down both sides, the assistant in the
/// bottom right corner, and petals drifting behind it all.
struct InterfaceView: View {
    @ObservedObject var model: BarModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var theme: Theme { model.theme }
    private var showsList: Bool { (!model.text.isEmpty || model.showingFiles) && !model.suggestions.isEmpty }
    /// Paused while nobody can see it and, if chosen, while it is pinned and another app is in use.
    private var paused: Bool { !model.visible || (model.settings.pinned && !model.settings.movesWhilePinned && !model.focused && !model.listening && !model.busy) }

    var body: some View {
        if model.active { full } else { resting }
    }

    private var resting: some View {
        InputBar(model: model).hud(theme, opacity: 0.8).padding(BarPanel.margin)
            .frame(width: BarPanel.restingSize.width, height: BarPanel.restingSize.height, alignment: .top)
    }

    private var full: some View {
        GeometryReader { geo in
            let side = min(max(geo.size.width * 0.19, 230), 330)
            ZStack {
                // Almost invisible rather than fully clear, so that clicks on empty space reach the panel, which decides about them.
                theme.surfaceColor.opacity(max(model.settings.backdrop, 0.004)).accessibilityHidden(true)
                if model.settings.drift() != .none {
                    PetalView(drift: model.settings.drift(), flower: model.settings.flower(), theme: theme, amount: model.settings.driftAmount, lively: model.listening, paused: paused, still: reduceMotion).allowsHitTesting(false).accessibilityHidden(true)
                }
                HStack(alignment: .top, spacing: 28) {
                    WidgetColumn(model: model, right: false).frame(width: side)
                    center.frame(maxWidth: .infinity)
                    VStack(spacing: 16) {
                        WidgetColumn(model: model, right: true)
                        CoreView(model: model, paused: paused, still: reduceMotion).frame(width: min(260, side), height: min(260, side)).tracked()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .frame(width: side)
                }
                .padding(28).padding(model.insets)
            }
            .foregroundStyle(theme.textColor)
        }
        .ignoresSafeArea()
        .onPreferenceChange(PanelFrames.self) { frames in MainActor.assumeIsolated { BarModel.shared.panelFrames = frames } }
    }

    private var center: some View {
        VStack(spacing: 20) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    InputBar(model: model)
                    if !model.message.isEmpty {
                        Text(model.message).font(.system(size: 13)).lineLimit(5).textSelection(.enabled)
                            .foregroundStyle(model.messageIsError ? theme.errorColor : theme.textColor.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.bottom, 12)
                    }
                    MicMissing(model: model, mics: .shared)
                    if !showsList { VoiceOffer(model: model) }
                    if showsList { list }
                }
                .hud(theme, opacity: min(model.settings.panelOpacity + 0.2, 0.95)).frame(maxWidth: 640)
                buttons
            }
            switch model.panel {
            case .videos(let topic): VideoPanel(model: model, topic: topic)
            case .spotify(let query): SpotifyPanel(model: model, query: query)
            case .terminal: TerminalPanel(model: model, terminal: .shared)
            case .card(let card): CardPanel(model: model, card: card); Spacer(minLength: 0)
            case nil:
                if model.choosingWidgets { WidgetChooser(model: model) }
                Spacer(minLength: 0)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: showsList)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            button(model.settings.micOn ? "Mic on" : "Mic off", model.settings.micOn ? "mic" : "mic.slash", on: model.settings.micOn,
                   help: model.settings.micOn ? "Turn the microphone off" : "Turn the microphone on") { model.setMic(!model.settings.micOn) }
            button(model.settings.pinned ? "Pinned" : "Pin", model.settings.pinned ? "pin.fill" : "pin", on: model.settings.pinned,
                   help: model.settings.pinned ? "Let it go away again" : "Keep it on the screen while you use other apps") { model.setPinned(!model.settings.pinned) }
            button("Widgets", "plus.square.on.square", on: model.choosingWidgets, help: "Add or remove widgets") {
                if !model.choosingWidgets { model.closePanel() }
                model.choosingWidgets.toggle()
            }
            button("Settings", "gearshape", on: false, help: "Open Lily's settings") { SettingsWindow.show(tab: 3) }
        }
        .fixedSize().padding(.horizontal, 6).frame(height: 56)
        .hud(theme, opacity: min(model.settings.panelOpacity + 0.2, 0.95))
    }

    private func button(_ title: String, _ symbol: String, on: Bool, help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(height: 18).foregroundStyle(on ? theme.accentTextColor : theme.textColor.opacity(0.75))
                Text(title).font(.system(size: 11)).lineLimit(1)
            }
            .frame(width: 56, height: 50).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }

    private var list: some View {
        VStack(spacing: 2) {
            ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { index, item in
                SuggestionRow(item: item, on: index == model.selected, theme: theme, more: Tools.more(item).isEmpty ? nil : { model.more(item) }).onTapGesture { model.run(item) }
                    .accessibilityElement(children: .contain).accessibilityAddTraits(.isButton)
            }
        }
        .padding(8)
    }
}

/// Where the panels are, so the window knows which clicks are for it.
struct PanelFrames: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}

extension View {
    func tracked() -> some View {
        background(GeometryReader { g in Color.clear.preference(key: PanelFrames.self, value: [g.frame(in: .global)]) })
    }
}

/// The assistant itself: a flower inside rings that turn slowly, and faster while it listens or works.
struct CoreView: View {
    @ObservedObject var model: BarModel
    @ObservedObject private var mics = Mics.shared
    let paused: Bool
    let still: Bool

    private var status: String {
        if model.listening { return "Listening" }
        if model.busy { return "Working" }
        if !model.settings.micOn { return "Mic off" }
        if let t = model.restsUntil { return "Resting until \(t.formatted(date: .omitted, time: .shortened))" }
        if mics.current == nil { return "No microphone" }
        return model.waiting ? "Say my name" : "Ready"
    }

    var body: some View {
        let lively = model.listening || model.busy
        ZStack {
            Circle().fill(RadialGradient(colors: [model.theme.surfaceColor.opacity(0.75), model.theme.surfaceColor.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 122))
            RingsView(theme: model.theme, flower: model.settings.flower(), lively: lively, paused: paused, still: still)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 1) {
                Text(model.settings.assistantName.isEmpty ? "Lily" : model.settings.assistantName)
                    .font(.system(size: 17, weight: .medium)).lineLimit(1).minimumScaleFactor(0.5)
                Group {
                    if let end = model.focusEnd, !lively {
                        TimelineView(.periodic(from: .now, by: 1)) { now in Text("Focus \(Interpreter.clock(end.timeIntervalSince(now.date)))").monospacedDigit() }
                    } else { Text(status) }
                }
                .font(.system(size: 12)).foregroundStyle(model.theme.quietColor).lineLimit(1).minimumScaleFactor(0.6)
            }
            // A plaque under the flower, so the words stay readable whatever blooms above them.
            .padding(.horizontal, 14).padding(.vertical, 6).frame(maxWidth: 150)
            .background(Capsule().fill(model.theme.surfaceColor.opacity(0.92))).overlay(Capsule().strokeBorder(model.theme.secondColor.opacity(0.7)))
            .fixedSize(horizontal: false, vertical: true).padding(.bottom, 14)
        }
        .contentShape(Circle()).onTapGesture { model.toggleListening() }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint("Speaks a command")
    }
}

struct InputBar: View {
    @ObservedObject var model: BarModel
    @FocusState private var focused: Bool
    private var theme: Theme { model.theme }
    private var prompt: String {
        if let a = model.asking { return a.label }
        return model.waiting ? "Say \u{201C}\(model.settings.assistantName)\u{201D} or type a command" : "Type a command"
    }

    var body: some View {
        HStack(spacing: 12) {
            if model.active {
                TextField("", text: $model.text, prompt: Text(prompt).foregroundStyle(theme.textColor.opacity(0.65)))
                    .textFieldStyle(.plain).font(.system(size: 21)).focused($focused).tint(theme.accentColor)
                    .onSubmit { model.submit(); focused = true }
            } else {
                Text(prompt).font(.system(size: 19)).opacity(0.8).frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.busy { ProgressView().controlSize(.small) }
            if model.settings.micOn { Button { model.toggleListening() } label: {
                Image(systemName: model.listening ? "waveform" : "mic.fill").font(.system(size: 16))
                    .foregroundStyle(model.listening ? theme.onAccentColor : theme.accentTextColor)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(theme.accentColor.opacity(model.listening ? 1 : 0.16)))
            }
            .buttonStyle(.plain).help("Speak a command").accessibilityLabel(model.listening ? "Stop listening" : "Speak a command") }
        }
        .foregroundStyle(theme.textColor)
        .padding(.leading, 18).padding(.trailing, 12).padding(.vertical, 11).frame(minHeight: 56)
        .onChange(of: model.focusRequest) { focused = true }
        .onChange(of: model.active) { focused = model.active }
        .onChange(of: focused) { model.barFocused = focused }
        .onAppear { focused = true }
    }
}

struct SuggestionRow: View {
    let item: Suggestion
    let on: Bool
    let theme: Theme
    var more: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 26, height: 26)
            Text(item.title).font(.system(size: 15)).lineLimit(1)
            Spacer(minLength: 12)
            Text(item.detail).font(.system(size: 12)).lineLimit(1).truncationMode(.middle).opacity(0.8)
            if let more {
                Button(action: more) { Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("More (Tab)").accessibilityLabel("More for \(item.title)")
            }
        }
        .foregroundStyle(on ? theme.onAccentColor : theme.textColor)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Rectangle().fill(on ? theme.accentColor : Color.clear))
        .contentShape(Rectangle())
    }

    @ViewBuilder private var icon: some View {
        if item.actions.count == 1, let path = filePath(item.actions[0]) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
        } else {
            Image(systemName: item.symbol).font(.system(size: 16))
        }
    }

    private func filePath(_ a: Action) -> String? {
        switch a {
        case .openApp(let app), .closeApp(let app), .forceQuit(let app): return app.path.isEmpty ? nil : app.path
        case .openPath(let p): return p
        default: return nil
        }
    }
}

struct VideoPanel: View {
    @ObservedObject var model: BarModel
    let topic: String

    var body: some View {
        if let url = Interpreter.videosURL(topic) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Text("Videos about \(topic)").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Button("Open in browser") { NSWorkspace.shared.open(url); model.closePanel(); model.hide() }
                    Button { model.closePanel() } label: { Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle()) }
                        .accessibilityLabel("Close videos")
                }
                .buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 10)
                WebPane(url: url, ownHosts: ["youtube.com"], signIn: "videos").overlay(alignment: .top) { SignInBanner(notes: .shared, model: model, panel: "videos") }.padding(.horizontal, 2).padding(.bottom, 2)
            }
            .hud(model.theme, opacity: 0.9)
        }
    }
}

/// The window behind the interface. In use it covers the screen; resting, it shrinks to the bar and sits on the
/// desktop behind everything else, so the desktop's icons stay clickable.
final class BarPanel: NSPanel {
    static let margin: CGFloat = 24
    static let restingSize = NSSize(width: 560 + margin * 2, height: 112)
    var onRestingClick: () -> Void = {}

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: BarPanel.restingSize),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        let host = NSHostingView(rootView: InterfaceView(model: .shared))
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { BarModel.shared.active }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func place(active: Bool, on screen: NSScreen) {
        let area = screen.visibleFrame, all = screen.frame
        let barTop = area.maxY - area.height * 0.14
        BarModel.shared.insets = EdgeInsets(top: all.maxY - area.maxY, leading: area.minX - all.minX,
                                            bottom: area.minY - all.minY, trailing: all.maxX - area.maxX)
        BarModel.shared.active = active
        if active {
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            setFrame(all, display: true)
        } else {
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            let size = BarPanel.restingSize
            setFrame(NSRect(x: all.midX - size.width / 2, y: barTop + BarPanel.margin - size.height,
                            width: size.width, height: size.height), display: true)
        }
    }

    /// Whether a point on the screen is on one of the panels rather than the empty space between them.
    private func isOnPanel(_ screenPoint: NSPoint) -> Bool {
        let p = convertPoint(fromScreen: screenPoint)
        return BarModel.shared.panelFrames.contains { $0.contains(CGPoint(x: p.x, y: frame.height - p.y)) }
    }

    /// Pinned, the empty space lets clicks through to the app behind.
    func updateClickThrough() {
        let s = BarModel.shared.settings
        let through = BarModel.shared.active && s.pinned && !s.pinnedBlocksClicks && !isOnPanel(NSEvent.mouseLocation)
        if ignoresMouseEvents != through { ignoresMouseEvents = through }
    }

    override func sendEvent(_ event: NSEvent) {
        if !BarModel.shared.active {
            if event.type == .leftMouseDown { onRestingClick() }
            return
        }
        if event.type == .leftMouseDown, !isOnPanel(convertPoint(toScreen: event.locationInWindow)) {
            if !BarModel.shared.settings.pinned { BarModel.shared.hide() }
            return
        }
        if event.type == .keyDown {
            // Arrow keys belong to the list only while typing in the bar, not while using a video.
            let typing = BarModel.shared.barFocused && firstResponder is NSText
            switch event.keyCode {
            case 125 where typing: if !BarModel.shared.recall(-1) { BarModel.shared.move(1) }; return
            case 126 where typing: if !BarModel.shared.recall(1) { BarModel.shared.move(-1) }; return
            case 49 where typing && BarModel.shared.preview(): return
            case 48 where typing && BarModel.shared.moreForSelected(): return
            case 53: BarModel.shared.escape(); return
            default: break
            }
        }
        super.sendEvent(event)
    }
}

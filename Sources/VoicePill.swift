import AppKit
import SwiftUI

/// A small bar at the top of the screen that shows it is listening while the interface itself is away. Clicks go through it.
@MainActor
enum VoicePill {
    final class State: ObservableObject {
        @Published var reply = ""
        @Published var isProblem = false
    }
    static let state = State()
    private static var panel: NSPanel?
    private static var turn = 0
    static var isShowing: Bool { panel?.isVisible ?? false }

    static func show() {
        turn += 1
        state.reply = ""
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let p = panel ?? make()
        panel = p
        let size = NSSize(width: 560, height: 70)
        p.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.maxY - size.height - 6, width: size.width, height: size.height), display: true)
        p.orderFrontRegardless()
    }

    static func hide() { turn += 1; panel?.orderOut(nil) }

    /// Shows the answer for as long as it takes to read.
    static func reply(_ text: String, problem: Bool) {
        if text.isEmpty { hide(); return }
        show()
        state.reply = text
        state.isProblem = problem
        let mine = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + min(max(Double(text.count) / 14, 1.8), 8)) { if turn == mine { hide() } }
    }

    private static func make() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false; p.ignoresMouseEvents = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: VoicePillView(model: .shared, state: state))
        host.sizingOptions = []
        p.contentView = host
        return p
    }
}

struct VoicePillView: View {
    @ObservedObject var model: BarModel
    @ObservedObject var state: VoicePill.State

    private var words: String {
        if !state.reply.isEmpty { return state.reply }
        if model.busy { return "Working\u{2026}" }
        if model.text.isEmpty { return model.dictating ? "Dictating. Say \u{201C}stop dictating\u{201D} to end" : model.following ? "Anything else?" : "Listening\u{2026}" }
        return model.text
    }

    var body: some View {
        let look = Look(model.settings)
        HStack(spacing: 10) {
            FlowerPicture(flower: look.flower, theme: look.theme, pixels: 96).frame(width: 30, height: 30)
            Text(words).font(look.font(15, .medium)).lineLimit(2).minimumScaleFactor(0.8)
                .foregroundStyle(!state.reply.isEmpty && state.isProblem ? look.theme.errorColor : look.theme.textColor)
            if state.reply.isEmpty, model.listening { Image(systemName: "waveform").foregroundStyle(look.theme.accentTextColor).symbolEffect(.variableColor.iterative) }
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(Capsule().fill(look.theme.surfaceColor.opacity(0.95))).overlay(Capsule().strokeBorder(look.theme.secondColor.opacity(0.8)))
        .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

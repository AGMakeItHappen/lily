import SwiftUI

/// Rings that close in on the pointer, for when it is lost on a big screen.
@MainActor
enum PointerFinder {
    private static var panel: NSPanel?
    private static let size: CGFloat = 420

    static func show() {
        panel?.orderOut(nil)
        let at = NSEvent.mouseLocation
        let p = NSPanel(contentRect: NSRect(x: at.x - size / 2, y: at.y - size / 2, width: size, height: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false; p.ignoresMouseEvents = true
        p.level = .screenSaver
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: PointerRings(from: Date(), still: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, color: BarModel.shared.theme.accentColor))
        host.sizingOptions = []
        p.contentView = host
        p.orderFrontRegardless()
        panel = p
        // It stays with the pointer while that moves.
        let t = Timer(timeInterval: 1 / 30, repeats: true) { t in
            MainActor.assumeIsolated {
                guard panel === p, p.isVisible else { t.invalidate(); return }
                let m = NSEvent.mouseLocation
                p.setFrameOrigin(NSPoint(x: m.x - size / 2, y: m.y - size / 2))
            }
        }
        RunLoop.main.add(t, forMode: .common)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { p.orderOut(nil); if panel === p { panel = nil } }
    }
}

private struct PointerRings: View {
    var from: Date, still: Bool, color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: still)) { time in
            Canvas { c, s in
                let past = still ? 0.6 : time.date.timeIntervalSince(from), middle = CGPoint(x: s.width / 2, y: s.height / 2)
                for n in 0..<3 {
                    let part = still ? 0.5 + Double(n) * 0.17 : (past * 0.9 + Double(n) / 3).truncatingRemainder(dividingBy: 1)
                    let r = 24 + (1 - part) * (s.width / 2 - 34)
                    let ring = Path(ellipseIn: CGRect(x: middle.x - r, y: middle.y - r, width: r * 2, height: r * 2))
                    // Dark under light, so it shows on any background.
                    c.stroke(ring, with: .color(.black.opacity(0.35 * part)), lineWidth: 9)
                    c.stroke(ring, with: .color(color.opacity(0.3 + 0.7 * part)), lineWidth: 5)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

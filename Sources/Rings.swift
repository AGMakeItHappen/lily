import AppKit
import SwiftUI

/// The blossom and its rings. They are layers that macOS turns by itself, so moving costs the app almost nothing.
struct RingsView: NSViewRepresentable {
    let theme: Theme
    let flower: Flower
    /// Turns faster and opens wider while it listens or works.
    let lively: Bool
    /// Stops where it is, and goes on from there.
    let paused: Bool
    let still: Bool

    func makeNSView(context: Context) -> Rings { Rings() }
    func updateNSView(_ view: Rings, context: Context) { view.show(theme, flower, lively: lively, still: still); Motion.pause(view.stage, paused) }

    final class Rings: NSView {
        private struct State: Equatable { var theme: Theme; var flower: Flower; var lively: Bool; var still: Bool }
        private var look: State?
        private var built: (theme: Theme, flower: Flower, size: CGSize)?
        /// What turns, and how many degrees a second.
        private var turning: [(layer: CALayer, speed: Double)] = []
        let stage = CALayer()
        private let blossom = CALayer(), halo = CAShapeLayer()

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); apply(changed: true) }

        func show(_ theme: Theme, _ flower: Flower, lively: Bool, still: Bool) {
            let new = State(theme: theme, flower: flower, lively: lively, still: still)
            if new == look { return }
            look = new
            apply(changed: true)
        }

        private func apply(changed: Bool) {
            wantsLayer = true
            if stage.superlayer == nil { layer?.addSublayer(stage) }
            guard let look, bounds.width > 40 else { return }
            if built?.theme != look.theme || built?.flower != look.flower || built?.size != bounds.size { build(look.theme, look.flower, in: stage); built = (look.theme, look.flower, bounds.size) }
            for (l, speed) in turning {
                let angle = (l.presentation() ?? l).value(forKeyPath: "transform.rotation.z") as? Double ?? 0
                l.removeAnimation(forKey: "turn")
                l.setValue(angle, forKeyPath: "transform.rotation.z")
                if look.still { continue }
                let turn = CABasicAnimation(keyPath: "transform.rotation.z")
                turn.fromValue = angle
                turn.toValue = angle + (speed < 0 ? -2 : 2) * Double.pi
                turn.duration = 360 / abs(speed) / (look.lively ? 3 : 1)
                turn.repeatCount = .infinity
                l.add(Motion.calm(turn), forKey: "turn")
            }
            blossom.setValue(look.lively ? 1.14 : 1, forKeyPath: "transform.scale")
            halo.opacity = look.lively ? 1 : 0
            halo.removeAllAnimations()
            if look.lively, !look.still {
                let breathe = CABasicAnimation(keyPath: "transform.scale")
                breathe.fromValue = 0.95
                breathe.toValue = 1.06
                breathe.duration = 0.6
                breathe.autoreverses = true
                breathe.repeatCount = .infinity
                halo.add(Motion.calm(breathe), forKey: "breathe")
            }
        }

        private func build(_ theme: Theme, _ flower: Flower, in root: CALayer) {
            let accent = NSColor(theme.accentColor), second = NSColor(theme.secondColor)
            root.sublayers?.forEach { $0.removeFromSuperlayer() }
            turning = []
            let middle = CGPoint(x: bounds.midX, y: bounds.midY), full = min(bounds.width, bounds.height) / 2 - 8
            let sharp = window?.backingScaleFactor ?? 2
            func center(_ l: CALayer) { l.bounds = bounds; l.position = middle }
            func line(_ path: CGPath, _ opacity: Double, _ width: Double, dash: [NSNumber]? = nil, glow: Bool = false, color: NSColor? = nil) -> CAShapeLayer {
                let l = CAShapeLayer(), color = color ?? accent
                center(l)
                l.path = path
                l.fillColor = nil
                l.strokeColor = color.withAlphaComponent(opacity).cgColor
                l.lineWidth = width
                l.lineDashPattern = dash
                l.contentsScale = sharp
                if glow {
                    l.shadowColor = color.cgColor; l.shadowOpacity = 0.9; l.shadowRadius = 5; l.shadowOffset = .zero
                    // Drawn once and then only turned.
                    l.shouldRasterize = true; l.rasterizationScale = sharp
                }
                return l
            }
            func arc(_ r: Double, _ from: Double, _ length: Double) -> CGPath {
                let p = CGMutablePath()
                p.addArc(center: middle, radius: r, startAngle: from * .pi / 180, endAngle: (from + length) * .pi / 180, clockwise: false)
                return p
            }
            func ticks(_ which: (Int) -> Bool, _ inner: Double) -> CGPath {
                let p = CGMutablePath()
                for i in 0..<72 where which(i) {
                    let a = Double(i) * 5 * .pi / 180
                    p.move(to: CGPoint(x: middle.x + cos(a) * full * inner, y: middle.y + sin(a) * full * inner))
                    p.addLine(to: CGPoint(x: middle.x + cos(a) * full * 0.985, y: middle.y + sin(a) * full * 0.985))
                }
                return p
            }
            func add(_ l: CALayer, _ speed: Double) { root.addSublayer(l); turning.append((l, speed)) }

            let marks = CALayer()
            center(marks)
            marks.addSublayer(line(ticks({ $0 % 6 == 0 }, 0.92), 0.9, 2))
            marks.addSublayer(line(ticks({ $0 % 6 != 0 }, 0.95), 0.4, 1))
            add(marks, 3)

            blossom.sublayers = nil
            blossom.transform = CATransform3DIdentity
            center(blossom)
            let size = full * 1.32
            for (n, picture) in FlowerArt.bloom(flower, theme, pixels: Int(size * sharp)).enumerated() {
                let l = CALayer()
                l.bounds = CGRect(x: 0, y: 0, width: size, height: size)
                l.position = middle
                l.contents = picture
                blossom.addSublayer(l)
                turning.append((l, n == 0 ? 4 : -4))
            }
            root.addSublayer(blossom)

            for (n, (r, from, length, opacity, width, speed)) in [(0.86, 0.0, 110.0, 1.0, 3.0, 14.0), (0.86, 180, 70, 0.7, 3, 14), (0.69, 0, 60, 1, 2, 30), (0.69, 140, 90, 0.8, 2, 30)].enumerated() {
                add(line(arc(full * r, from, length), opacity, width, glow: true, color: n < 2 ? second : accent), speed)
            }
            add(line(arc(full * 0.77, 0, 200), 0.55, 6, dash: [3, 5]), -22)

            let h = line(CGPath(ellipseIn: CGRect(x: middle.x - full * 0.62, y: middle.y - full * 0.62, width: full * 1.24, height: full * 1.24), transform: nil), 1, 2, glow: true)
            halo.path = h.path; halo.fillColor = nil; halo.strokeColor = h.strokeColor; halo.lineWidth = 2
            halo.contentsScale = sharp
            center(halo)
            root.addSublayer(halo)
        }
    }
}

import AppKit
import SwiftUI

/// Petals, leaves or snow drifting down behind the panels. Each is a small picture that macOS itself moves, which costs the app
/// almost nothing. They never take clicks.
struct PetalView: NSViewRepresentable {
    let drift: Drift
    let flower: Flower
    let theme: Theme
    /// A share of the usual number.
    var amount = 1.0
    /// More petals fall while it listens.
    let lively: Bool
    /// Stops where it is, and goes on from there.
    let paused: Bool
    /// For Reduce Motion.
    let still: Bool

    func makeNSView(context: Context) -> Field { Field() }
    func updateNSView(_ view: Field, context: Context) {
        view.show(Field.Kind(drift: drift, flower: flower, theme: theme, still: still), count: max(Int((lively ? 34 : 14) * amount), 1))
        Motion.pause(view.stage, paused)
    }

    final class Field: NSView {
        struct Kind: Equatable { var drift: Drift; var flower: Flower; var theme: Theme; var still: Bool }
        private var shown: (kind: Kind, count: Int, size: CGSize)?
        private var wanted: (kind: Kind, count: Int)?
        private var petals: [CALayer] = []
        let stage = CALayer()

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); rebuild() }

        func show(_ kind: Kind, count: Int) { wanted = (kind, count); rebuild() }

        private func rebuild() {
            wantsLayer = true
            if stage.superlayer == nil { layer?.addSublayer(stage) }
            guard let w = wanted, bounds.width > 50, bounds.height > 50 else { return }
            if let s = shown, s.kind == w.kind, s.size == bounds.size {
                if s.count == w.count { return }
                // Only the extra petals come or go, so the others don't jump.
                while petals.count > w.count { petals.removeLast().removeFromSuperlayer() }
            } else {
                petals.forEach { $0.removeFromSuperlayer() }
                petals = []
            }
            let pictures = FlowerArt.drifting(w.kind.drift, w.kind.flower, w.kind.theme)
            while petals.count < w.count, !pictures.isEmpty { petals.append(add(petals.count, pictures[petals.count % pictures.count], w.kind, to: stage)) }
            shown = (w.kind, w.count, bounds.size)
        }

        private func add(_ n: Int, _ picture: CGImage, _ kind: Kind, to layer: CALayer) -> CALayer {
            // Scattered, but the same every time.
            func pick(_ salt: Double) -> Double { let v = sin(Double(n) * 12.9898 + salt * 78.233) * 43758.5453; return v - v.rounded(.down) }
            let snow = kind.drift == .snow, w = bounds.width, h = bounds.height
            let tall = kind.drift == .petals ? 22 + pick(1) * 22 : kind.drift == .leaves ? 22 + pick(1) * 18 : 11 + pick(1) * 15
            // Two in five fall around the rings in the bottom right corner.
            let x = n % 5 < 2 ? w - min(330, w) + pick(2) * min(310, w) : pick(2) * w
            let petal = CALayer()
            petal.contents = picture
            petal.bounds = CGRect(x: 0, y: 0, width: tall * Double(picture.width) / Double(picture.height), height: tall)
            petal.opacity = Float(0.45 + pick(3) * 0.4)
            petal.position = CGPoint(x: x, y: pick(4) * h)
            petal.transform = CATransform3DMakeRotation(pick(5) * 6, 0, 0, 1)
            layer.addSublayer(petal)
            guard !kind.still else { return petal }

            let seconds = 16 + pick(6) * 14, sway = (30 + pick(7) * 50) * (snow ? 0.6 : 1)
            let fall = CAKeyframeAnimation(keyPath: "position")
            fall.values = (0...12).map { i -> NSValue in
                let t = Double(i) / 12
                return NSValue(point: NSPoint(x: x + sin(t * 9 + pick(8) * 6) * sway, y: -30 + t * (h + 60)))
            }
            fall.calculationMode = .cubic
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = pick(5) * 6
            spin.toValue = pick(5) * 6 + (n % 2 == 0 ? 5 : -5)
            let flutter = CAKeyframeAnimation(keyPath: "transform.scale.x")
            flutter.values = [1, 0.35, 1, 0.5, 1]
            let all = CAAnimationGroup()
            // Petals and leaves turn over as they fall; a snowflake stays flat.
            all.animations = snow ? [fall, spin] : [fall, spin, flutter]
            all.duration = seconds
            all.repeatCount = .infinity
            all.timeOffset = pick(4) * seconds
            petal.add(Motion.calm(all), forKey: "fall")
            return petal
        }
    }
}

/// Slow drifting needs few pictures a second, and every extra one makes macOS draw the whole screen again.
enum Motion {
    static var pace: Float = 20
    /// Freezes everything in a layer in place, or lets it go on from there without a jump.
    static func pause(_ layer: CALayer, _ on: Bool) {
        guard on != (layer.speed == 0) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if on {
            let now = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = now
        } else {
            let then = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - then
        }
        CATransaction.commit()
    }
    static func calm(_ a: CAAnimation) -> CAAnimation {
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: max(pace, 10), preferred: pace)
        (a as? CAAnimationGroup)?.animations?.forEach { _ = calm($0) }
        return a
    }
}

struct PetalShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY), control1: CGPoint(x: r.minX - r.width * 0.1, y: r.maxY - r.height * 0.35),
                   control2: CGPoint(x: r.minX, y: r.minY + r.height * 0.12))
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY), control1: CGPoint(x: r.maxX, y: r.minY + r.height * 0.12),
                   control2: CGPoint(x: r.maxX + r.width * 0.1, y: r.maxY - r.height * 0.35))
        return p
    }
}

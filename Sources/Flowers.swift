import AppKit
import SwiftUI

/// The flowers, leaves and snowflakes, all drawn here from shapes. Each is turned into a picture once and then only moved.
@MainActor
enum FlowerArt {
    /// One ring of petals: how many, how long and wide as a share of the radius, where they start, and which of the two colors.
    private struct Ring { var count: Int; var length: Double; var width: Double; var start: Double; var inner: Bool; var alpha = 1.0 }

    private static func rings(_ f: Flower) -> [Ring] {
        switch f {
        case .lily: return [Ring(count: 3, length: 1, width: 0.46, start: 60, inner: false), Ring(count: 3, length: 0.97, width: 0.56, start: 0, inner: false)]
        case .aster: return [Ring(count: 9, length: 1, width: 0.32, start: 0, inner: false, alpha: 0.3), Ring(count: 9, length: 0.8, width: 0.32, start: 20, inner: false, alpha: 0.42)]
        case .cherry: return [Ring(count: 5, length: 1, width: 0.86, start: 0, inner: false)]
        case .rose: return [Ring(count: 5, length: 1, width: 1.05, start: 0, inner: false), Ring(count: 5, length: 0.78, width: 0.85, start: 36, inner: true),
                            Ring(count: 4, length: 0.56, width: 0.66, start: 10, inner: false), Ring(count: 3, length: 0.36, width: 0.46, start: 40, inner: true)]
        case .sunflower: return [Ring(count: 16, length: 1, width: 0.27, start: 11, inner: false), Ring(count: 16, length: 0.88, width: 0.25, start: 0, inner: true)]
        case .lotus: return [Ring(count: 9, length: 1, width: 0.42, start: 0, inner: false), Ring(count: 9, length: 0.78, width: 0.36, start: 20, inner: true), Ring(count: 6, length: 0.5, width: 0.28, start: 10, inner: false)]
        case .daisy: return [Ring(count: 15, length: 1, width: 0.24, start: 12, inner: true), Ring(count: 15, length: 0.95, width: 0.23, start: 0, inner: false)]
        case .hibiscus: return [Ring(count: 5, length: 1, width: 0.98, start: 0, inner: false)]
        case .poinsettia: return [Ring(count: 7, length: 1, width: 0.42, start: 0, inner: false), Ring(count: 6, length: 0.68, width: 0.32, start: 25, inner: true)]
        }
    }

    /// A petal with its tip at the top of the box and its base at the bottom.
    static func petal(_ f: Flower, in r: CGRect) -> CGPath {
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.midX + x * r.width / 2, y: r.minY + y * r.height) }
        let p = CGMutablePath()
        p.move(to: at(0, 1))
        switch f {
        case .aster: return PetalShape().path(in: r).cgPath
        case .lily:
            // Long and pointed, with a tip that curls a little to one side.
            p.addCurve(to: at(0.1, 0), control1: at(-1.0, 0.72), control2: at(-1.2, 0.3))
            p.addCurve(to: at(0, 1), control1: at(1.05, 0.26), control2: at(1.05, 0.7))
        case .cherry:
            p.addCurve(to: at(-0.3, 0.02), control1: at(-0.75, 0.8), control2: at(-1.25, 0.2))
            p.addLine(to: at(0, 0.13))
            p.addLine(to: at(0.3, 0.02))
            p.addCurve(to: at(0, 1), control1: at(1.25, 0.2), control2: at(0.75, 0.8))
        case .rose:
            p.addCurve(to: at(0, 0), control1: at(-1.5, 0.7), control2: at(-1.1, -0.02))
            p.addCurve(to: at(0, 1), control1: at(1.1, -0.02), control2: at(1.5, 0.7))
        case .sunflower, .lotus:
            p.addCurve(to: at(0, 0), control1: at(-1.35, 0.7), control2: at(-0.95, 0.25))
            p.addCurve(to: at(0, 1), control1: at(0.95, 0.25), control2: at(1.35, 0.7))
        case .daisy:
            p.addCurve(to: at(0, 0), control1: at(-0.9, 0.55), control2: at(-1.35, 0))
            p.addCurve(to: at(0, 1), control1: at(1.35, 0), control2: at(0.9, 0.55))
        case .hibiscus:
            p.addCurve(to: at(-0.62, 0.12), control1: at(-0.6, 0.85), control2: at(-1.25, 0.4))
            p.addQuadCurve(to: at(-0.2, 0.03), control: at(-0.42, -0.04))
            p.addQuadCurve(to: at(0.2, 0.03), control: at(0, 0.1))
            p.addQuadCurve(to: at(0.62, 0.12), control: at(0.42, -0.04))
            p.addCurve(to: at(0, 1), control1: at(1.25, 0.4), control2: at(0.6, 0.85))
        case .poinsettia:
            p.addQuadCurve(to: at(-1, 0.48), control: at(-0.6, 0.78))
            p.addQuadCurve(to: at(0, 0), control: at(-0.4, 0.3))
            p.addQuadCurve(to: at(1, 0.48), control: at(0.4, 0.3))
            p.addQuadCurve(to: at(0, 1), control: at(0.6, 0.78))
        }
        p.closeSubpath()
        return p
    }

    private static func color(_ hex: String, _ alpha: Double = 1) -> CGColor {
        let (r, g, b) = Theme.rgb(hex) ?? (0.6, 0.5, 0.9)
        return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    /// A square or tall picture. Drawing starts in the middle, with up as up.
    private static func draw(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.translateBy(x: Double(w) / 2, y: Double(h) / 2)
        body(c)
        return c.makeImage()
    }

    private static func fill(_ c: CGContext, _ path: CGPath, from: CGColor, to: CGColor, start: CGPoint, end: CGPoint, edge: CGColor, line: Double) {
        c.saveGState()
        c.addPath(path)
        c.clip()
        if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [from, to] as CFArray, locations: [0, 1]) {
            c.drawLinearGradient(g, start: start, end: end, options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        }
        c.restoreGState()
        c.addPath(path)
        c.setStrokeColor(edge)
        c.setLineWidth(line)
        c.strokePath()
    }

    private static var made: [String: [CGImage]] = [:]
    private static func once(_ key: String, _ make: () -> [CGImage]) -> [CGImage] {
        if let old = made[key] { return old }
        if made.count > 60 { made = [:] } // Trying out custom colors would otherwise fill this up.
        let new = make()
        made[key] = new
        return new
    }

    /// The open flower. An aster comes as two pictures, whose rings of petals turn against each other.
    static func bloom(_ f: Flower, _ theme: Theme, pixels: Int) -> [CGImage] {
        once("bloom \(f) \(theme.accent) \(theme.isDark) \(pixels)") {
            let list = rings(f), groups = f == .aster ? list.map { [$0] } : [list]
            return groups.compactMap { group in
                draw(pixels, pixels) { c in
                    let full = Double(pixels) / 2 * 0.97, line = max(Double(pixels) / 260, 0.6)
                    for ring in group {
                        let (outer, inner) = f.petals ?? (theme.accent, theme.accent)
                        let main = ring.inner ? inner : outer
                        let shade = Theme.mix(main, f == .daisy ? "#8C93B8" : f.middle, f == .aster ? 0 : 0.45)
                        let edge = f == .aster ? color(main, 0.6) : color(Theme.mix(main, f == .daisy ? "#5F678F" : f.middle, 0.6), 0.55)
                        let long = full * ring.length, wide = full * ring.width
                        for i in 0..<ring.count {
                            c.saveGState()
                            c.rotate(by: (Double(i) / Double(ring.count) * 360 + ring.start) * .pi / 180)
                            c.scaleBy(x: 1, y: -1)
                            let base = f == .aster ? long * 0.78 : long
                            fill(c, petal(f, in: CGRect(x: -wide / 2, y: -long, width: wide, height: base)), from: color(main, ring.alpha), to: color(shade, ring.alpha),
                                 start: CGPoint(x: 0, y: -long * 0.75), end: CGPoint(x: 0, y: -long * 0.1), edge: edge, line: line)
                            c.restoreGState()
                        }
                    }
                    middle(f, c, full)
                }
            }
        }
    }

    private static func middle(_ f: Flower, _ c: CGContext, _ full: Double) {
        func dot(_ x: Double, _ y: Double, _ r: Double, _ hex: String) { c.setFillColor(color(hex)); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
        func scatter(_ n: Int, _ reach: Double, _ size: Double, _ hex: String) {
            // The spiral that sunflower seeds follow.
            for i in 0..<n { let a = Double(i) * 2.39996, d = reach * (Double(i) / Double(n)).squareRoot(); dot(cos(a) * d, sin(a) * d, size, hex) }
        }
        switch f {
        case .aster, .rose: break
        case .lily:
            // A pink line down each petal, freckles, and six long stamens.
            for i in 0..<6 {
                let a = Double(i) / 6 * 2 * .pi + .pi / 2
                c.setStrokeColor(color("#D9568C", 0.45)); c.setLineWidth(full * 0.022); c.setLineCap(.round)
                c.move(to: .zero); c.addLine(to: CGPoint(x: cos(a) * full * 0.72, y: sin(a) * full * 0.72)); c.strokePath()
                for k in 0..<5 { let d = full * (0.24 + Double(k) * 0.07), s = a + (k % 2 == 0 ? 0.16 : -0.16); dot(cos(s) * d, sin(s) * d, full * 0.013, "#C23B74") }
            }
            for i in 0..<6 {
                let a = Double(i) / 6 * 2 * .pi + .pi / 3, d = full * 0.4
                c.setStrokeColor(color("#A9CF8E")); c.setLineWidth(full * 0.02)
                c.move(to: .zero); c.addLine(to: CGPoint(x: cos(a) * d, y: sin(a) * d)); c.strokePath()
                dot(cos(a) * d, sin(a) * d, full * 0.045, "#C46A25")
            }
            dot(0, 0, full * 0.07, "#8DB34A")
        case .cherry:
            for i in 0..<12 {
                let a = Double(i) / 12 * 2 * .pi, d = full * (i % 2 == 0 ? 0.36 : 0.27)
                c.setStrokeColor(color(f.middle, 0.8)); c.setLineWidth(full * 0.014)
                c.move(to: .zero); c.addLine(to: CGPoint(x: cos(a) * d, y: sin(a) * d)); c.strokePath()
                dot(cos(a) * d, sin(a) * d, full * 0.032, "#F7C948")
            }
            dot(0, 0, full * 0.07, f.middle)
        case .sunflower: dot(0, 0, full * 0.4, f.middle); scatter(90, full * 0.36, full * 0.018, "#C98A35")
        case .daisy: dot(0, 0, full * 0.25, f.middle); scatter(40, full * 0.21, full * 0.017, "#C98A1C")
        case .lotus: dot(0, 0, full * 0.17, f.middle); scatter(12, full * 0.13, full * 0.018, "#A66E12")
        case .hibiscus:
            dot(0, 0, full * 0.13, "#8E1538")
            c.setStrokeColor(color("#FBE3A2")); c.setLineWidth(full * 0.05); c.setLineCap(.round)
            c.move(to: .zero); c.addLine(to: CGPoint(x: full * 0.3, y: full * 0.42)); c.strokePath()
            for i in 0..<9 { let t = 0.55 + Double(i) * 0.05; dot(full * (0.3 * t + (i % 2 == 0 ? 0.05 : -0.05)), full * (0.42 * t + (i % 2 == 0 ? -0.04 : 0.04)), full * 0.028, f.middle) }
        case .poinsettia:
            for i in 0..<6 { let a = Double(i) / 6 * 2 * .pi; dot(cos(a) * full * 0.09, sin(a) * full * 0.09, full * 0.05, i % 2 == 0 ? f.middle : "#8DB34A") }
            dot(0, 0, full * 0.055, f.middle)
        }
    }

    /// What drifts down the screen, in a few versions so that not all look the same.
    static func drifting(_ d: Drift, _ f: Flower, _ theme: Theme) -> [CGImage] {
        once("drift \(d) \(f) \(theme.accent) \(theme.isDark)") {
            switch d {
            case .none: return []
            case .petals:
                let colors = f.petals.map { [$0.0, $0.1] } ?? [theme.accent]
                let slim = [Flower.sunflower, .daisy, .aster].contains(f)
                return colors.compactMap { hex in
                    draw(slim ? 52 : 76, 88) { c in
                        let w = slim ? 46.0 : 70
                        let light = f == .aster ? Theme.mix(hex, "#FFFFFF", 0.5) : Theme.mix(hex, f.middle, 0.3)
                        fill(c, petal(f, in: CGRect(x: -w / 2, y: -41, width: w, height: 82)), from: color(hex), to: color(light), start: CGPoint(x: 0, y: -40), end: CGPoint(x: 12, y: 44),
                             edge: color(f == .daisy ? "#8C93B8" : hex, f == .daisy ? 0.7 : 0.4), line: 1.5)
                    }
                }
            case .leaves:
                return ["#E39A2D", "#C4501F", "#93391B", "#D9702A"].compactMap { hex in
                    draw(96, 96) { c in
                        let path = CGMutablePath(), side = [(0.09, 0.80), (0.20, 0.86), (0.16, 0.58), (0.30, 0.73), (0.335, 0.66), (0.47, 0.69), (0.43, 0.56), (0.50, 0.51), (0.27, 0.31), (0.30, 0.22), (0.025, 0.26), (0.02, 0.0)]
                        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * 90, y: (y - 0.5) * 90) }
                        path.move(to: at(0, 1))
                        side.forEach { path.addLine(to: at($0.0, $0.1)) }
                        side.reversed().forEach { path.addLine(to: at(-$0.0, $0.1)) }
                        path.closeSubpath()
                        fill(c, path, from: color(hex), to: color(Theme.mix(hex, "#5A2412", 0.35)), start: at(0.2, 1), end: at(-0.2, 0.1), edge: color("#5A2412", 0.45), line: 1.2)
                        c.setStrokeColor(color("#5A2412", 0.45)); c.setLineWidth(1.4)
                        for (x, y) in [(0.0, 0.85), (0.32, 0.62), (-0.32, 0.62), (0.2, 0.33), (-0.2, 0.33)] { c.move(to: at(0, 0.25)); c.addLine(to: at(x, y)); c.strokePath() }
                    }
                }
            case .snow:
                // White would vanish over a white page, so the light themes use a soft blue.
                return (0..<3).compactMap { kind in
                    draw(72, 72) { c in
                        c.setStrokeColor(color(theme.isDark ? "#F4FAFF" : "#7DB3DE")); c.setLineWidth(3.4); c.setLineCap(.round)
                        c.setShadow(offset: .zero, blur: 3, color: color("#3E7FB8", 0.6))
                        for _ in 0..<6 {
                            c.rotate(by: .pi / 3)
                            c.move(to: .zero); c.addLine(to: CGPoint(x: 0, y: 32))
                            for (y, long) in [[(14.0, 8.0), (22, 7)], [(18, 10)], [(10, 5), (17, 7), (24, 5)]][kind] {
                                c.move(to: CGPoint(x: -long, y: y + long * 0.7)); c.addLine(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: long, y: y + long * 0.7))
                            }
                            c.strokePath()
                        }
                    }
                }
            }
        }
    }
}

/// A flower that holds still, for windows and buttons.
struct FlowerPicture: View {
    let flower: Flower
    let theme: Theme
    var pixels = 128

    var body: some View {
        ZStack { ForEach(Array(FlowerArt.bloom(flower, theme, pixels: pixels).enumerated()), id: \.offset) { Image(decorative: $0.element, scale: 1).resizable().interpolation(.high) } }
            .aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

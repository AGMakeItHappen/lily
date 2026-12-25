import AppKit

// Draws AppIcon.icns from the app's own lily. Run Icon/make.sh after changing the flower.
@main
enum MakeIcon {
    @MainActor static func main() {
        let out = URL(fileURLWithPath: CommandLine.arguments[1]), theme = Theme.named("lily", custom: "")
        func color(_ h: String) -> CGColor { let c = Theme.rgb(h)!; return CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1) }
        for size in [16, 32, 128, 256, 512] { for scale in [1, 2] {
            let px = size * scale, s = Double(px)
            let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.interpolationQuality = .high
            let box = CGRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
            c.addPath(CGPath(roundedRect: box, cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil)); c.clip()
            c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [color("#2F6B57"), color("#10231D")] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: box.maxY), end: CGPoint(x: 0, y: box.minY), options: [])
            for layer in FlowerArt.bloom(.lily, theme, pixels: max(px, 64)) { c.draw(layer, in: box.insetBy(dx: box.width * 0.07, dy: box.width * 0.07)) }
            let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
            try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
        } }
    }
}

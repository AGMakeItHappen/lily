import AppKit

extension FindJob {
    @MainActor
    func run() async -> Outcome {
        let home = NSHomeDirectory()
        let (code, text) = await Runner.process("/usr/bin/mdfind", ["-onlyin", home, query], limit: 15)
        guard code == 0 else { return .failed("Spotlight didn't answer") }
        let key: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let found = await Task.detached { () -> [String] in
            let mine = text.split(separator: "\n").map(String.init).filter { !$0.hasPrefix(home + "/Library/") && !$0.contains("/node_modules/") && !$0.contains("/.") }.prefix(3000)
            let known = mine.map { p -> (String, Double) in
                let v = try? URL(fileURLWithPath: p).resourceValues(forKeys: key)
                return (p, big ? Double(v?.fileSize ?? 0) : v?.contentModificationDate?.timeIntervalSince1970 ?? 0)
            }
            return known.sorted { $0.1 > $1.1 }.prefix(10).map(\.0)
        }.value
        return found.isEmpty ? .failed(about.isEmpty ? "Nothing was found" : "No \(kind.rawValue) about \u{201C}\(about)\u{201D} were found") : .files(found)
    }
}

/// The Mac's own magnifying glass for colors.
@MainActor
enum Eyedropper {
    private static var sampler: NSColorSampler?

    static func pick() async -> Outcome {
        BarModel.shared.hide()
        let s = NSColorSampler()
        sampler = s
        let color: NSColor? = await withCheckedContinuation { c in s.show { c.resume(returning: $0) } }
        sampler = nil
        guard let code = color.flatMap(hex) else { return .done("") }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        BarModel.shared.reveal()
        return .done("Copied \(code)")
    }

    static func hex(_ c: NSColor) -> String? {
        guard let c = c.usingColorSpace(.sRGB) else { return nil }
        func part(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(c.redComponent), part(c.greenComponent), part(c.blueComponent))
    }
}

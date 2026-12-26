import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Pictures and PDFs selected in the Finder. Every change becomes a new file, so the first one is never touched.
enum PictureJob: Hashable {
    enum Format: String, Hashable, CaseIterable { case jpg, png, heic, tiff, pdf }
    enum Turn: Hashable { case left, right, around }
    case convert(Format), percent(Int), width(Int), turn(Turn), combine, text, forgetPlace

    static func parse(_ raw: String) -> PictureJob? {
        let text = raw.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        let one = "(?:the |my |this |that |these |those |all )?(?:these |those )?(?:selected )?", kind = "(?:pictures?|images?|photos?|pics?|screenshots?)", file = "(?:\(kind)|files?|pdfs?|documents?|scans?|heics?|pngs?|jpe?gs?)"
        let some = "(?:\(one)\(kind)|this|these|it|that|those)"
        if let g = groups("(?:convert|change|turn|save|export|make) (?:\(one)\(file)|this|these|it|that|those) (?:(?:to|into|as|in) )?(?:an? )?(?:single |one )?(jpe?gs?|pngs?|heics?|tiffs?|pdfs?)(?: (?:file|format|image|picture)s?)?") {
            let f = g[1].hasSuffix("s") ? String(g[1].dropLast()) : g[1]
            return Format(rawValue: f == "jpeg" ? "jpg" : f).map { .convert($0) }
        }
        if groups("(?:combine|merge|join|put together) (?:\(one)\(file)|these|those|this)(?: together)?(?: (?:to|into|in|as) (?:an? |one |a single )*(?:pdf|file|document))?|(?:make|create) (?:an? |one |a single )*pdf (?:out of|from|of|with) (?:\(one)\(file)|these|those|this)") != nil { return .combine }
        if let g = groups("(?:resize|scale|shrink|make|reduce) \(some) (?:down )?(?:to )?(?:(half) (?:the |its |their )?(?:size)?|([0-9]{1,3}) ?(?:%|percent)(?: of (?:the |its )?(?:original )?size)?|([0-9]{2,5}) ?(?:px|pixels?)(?: wide)?|(smaller))") {
            if !g[3].isEmpty { return Int(g[3]).flatMap { (16...20_000).contains($0) ? .width($0) : nil } }
            if !g[2].isEmpty { return Int(g[2]).flatMap { (1...99).contains($0) ? .percent($0) : nil } }
            return groups(".* \(kind).*") != nil || g[1] == "half" && text.hasPrefix("resize") ? .percent(50) : nil
        }
        if groups("(?:resize|shrink|scale down) \(one)\(kind)") != nil { return .percent(50) }
        if let g = groups("(?:rotate|turn|flip) (?:\(one)(?:\(kind)|pdfs?|scans?))(?: (?:to the )?(left|right|around|upside down|clockwise|counter ?clockwise|anti ?clockwise))?(?: by)?(?: (?:90|ninety) degrees)?") {
            return .turn(["left", "counterclockwise", "counter clockwise", "anticlockwise", "anti clockwise"].contains(g[1]) ? .left : ["around", "upside down"].contains(g[1]) ? .around : .right)
        }
        if groups("(?:copy|get|extract|pull|grab|read) (?:out )?(?:all )?(?:the )?(?:text|words) (?:out )?(?:from|of|in|on|out of) (?:\(one)(?:\(kind)|pdfs?|scans?|files?))") != nil { return .text }
        if groups("(?:remove|delete|strip|erase|take out) (?:the )?(?:location|gps|place)(?: data| info| information)? (?:from|of|in|out of) (?:\(some))") != nil { return .forgetPlace }
        return nil
    }

    var title: String {
        switch self {
        case .convert(let f): return "Save the selected files as \(f.rawValue.uppercased())"
        case .percent(let n): return "Make the selected pictures \(n)% of their size"
        case .width(let n): return "Make the selected pictures \(n) pixels at most"
        case .turn(let t): return t == .left ? "Turn the selected pictures left" : t == .right ? "Turn the selected pictures right" : "Turn the selected pictures upside down"
        case .combine: return "Make one PDF of the selected files"
        case .text: return "Copy the text in the selected files"
        case .forgetPlace: return "Take the location out of the selected pictures"
        }
    }
}

enum Pictures {
    private static func bad(_ f: URL, _ why: String) -> Files.Problem { .init(text: "\(f.lastPathComponent) \(why)") }
    private static func isPDF(_ f: URL) -> Bool { f.pathExtension.lowercased() == "pdf" }

    private static func open(_ f: URL) throws -> CGImageSource {
        guard let s = CGImageSourceCreateWithURL(f as CFURL, nil), CGImageSourceGetCount(s) > 0, !isPDF(f) else { throw bad(f, "isn't a picture I can read") }
        return s
    }
    /// Upright, the way it is meant to be seen.
    private static func image(_ s: CGImageSource, _ f: URL, longest: Int? = nil) throws -> CGImage {
        let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], w = p?[kCGImagePropertyPixelWidth] as? Int ?? 0, h = p?[kCGImagePropertyPixelHeight] as? Int ?? 0
        guard w > 0, h > 0, w * h < 400_000_000 else { throw bad(f, "is too big") }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: min(longest ?? max(w, h), max(w, h))]
        guard let i = CGImageSourceCreateThumbnailAtIndex(s, 0, o as CFDictionary) else { throw bad(f, "couldn't be read") }
        return i
    }
    private static func type(_ f: URL, _ s: CGImageSource) -> (UTType, String) {
        let own = (CGImageSourceGetType(s) as String?).flatMap { UTType($0) }
        // Camera files and others that can't be written become JPEG.
        let can = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        return own.flatMap { can.contains($0.identifier) ? ($0, f.pathExtension) : nil } ?? (.jpeg, "jpg")
    }
    private static func write(_ i: CGImage, _ t: UTType, from s: CGImageSource, to: URL) throws {
        var i = i
        // JPEG has no see-through parts. They would turn black.
        if t == .jpeg, ![.none, .noneSkipFirst, .noneSkipLast].contains(i.alphaInfo),
           let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            let all = CGRect(x: 0, y: 0, width: i.width, height: i.height)
            c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); c.fill(all); c.draw(i, in: all)
            i = c.makeImage() ?? i
        }
        guard let d = CGImageDestinationCreateWithURL(to as CFURL, t.identifier as CFString, 1, nil) else { throw bad(to, "couldn't be made") }
        // The day it was taken and the camera stay. It is upright now, so nothing may turn it again.
        let old = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] ?? [:]
        var keep: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85, kCGImagePropertyOrientation: 1]
        for k in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary] { if let v = old[k] { keep[k] = v } }
        if var v = old[kCGImagePropertyTIFFDictionary] as? [CFString: Any] { v[kCGImagePropertyTIFFOrientation] = 1; keep[kCGImagePropertyTIFFDictionary] = v }
        CGImageDestinationAddImage(d, i, keep as CFDictionary)
        guard CGImageDestinationFinalize(d) else { try? FileManager.default.removeItem(at: to); throw bad(to, "couldn't be written") }
    }

    static func pdf(_ files: [URL], to: URL) throws {
        let out = PDFDocument()
        for f in files {
            if isPDF(f) {
                guard let d = PDFDocument(url: f), !d.isLocked else { throw bad(f, "is locked or can't be read") }
                for n in 0..<d.pageCount { if let p = d.page(at: n) { out.insert(p.copy() as? PDFPage ?? p, at: out.pageCount) } }
            } else {
                let i = try image(try open(f), f, longest: 4000)
                // As wide as a sheet of paper, not as many points as it has pixels.
                let scale = min(1, 842 / Double(max(i.width, i.height))), size = CGSize(width: Double(i.width) * scale, height: Double(i.height) * scale)
                guard let p = PDFPage(image: NSImage(cgImage: i, size: size)) else { throw bad(f, "couldn't be put in a PDF") }
                out.insert(p, at: out.pageCount)
            }
        }
        guard out.pageCount > 0, out.write(to: to) else { throw bad(to, "couldn't be written") }
    }

    /// The new files. All of them or none.
    static func change(_ files: [URL], _ job: PictureJob) throws -> [URL] {
        var made: [URL] = []
        func new(_ f: URL, _ more: String, _ ext: String) -> URL { let u = Files.free(f.deletingPathExtension().lastPathComponent + more + "." + ext, in: f.deletingLastPathComponent()); made.append(u); return u }
        do {
            switch job {
            case .combine:
                guard files.count > 1 else { throw Files.Problem(text: "Select more than one file") }
                // The Finder's order is the one they were clicked in. Names with numbers read better as page 2, page 10.
                try pdf(files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }, to: new(files[0].deletingLastPathComponent().appendingPathComponent("Combined.pdf"), "", "pdf"))
            case .convert(.pdf):
                for f in files { if isPDF(f) { throw bad(f, "is a PDF already") }; try pdf([f], to: new(f, "", "pdf")) }
            case .convert(let to):
                let t: UTType = to == .png ? .png : to == .heic ? .heic : to == .tiff ? .tiff : .jpeg
                for f in files {
                    if isPDF(f) {
                        guard let d = PDFDocument(url: f), !d.isLocked, d.pageCount <= 200 else { throw bad(f, "is locked, very long or can't be read") }
                        for n in 0..<d.pageCount {
                            guard let p = d.page(at: n) else { continue }
                            let b = p.bounds(for: .cropBox).size, turned = p.rotation % 180 != 0, big = 2000 / max(b.width, b.height, 1)
                            let shown = p.thumbnail(of: CGSize(width: (turned ? b.height : b.width) * big, height: (turned ? b.width : b.height) * big), for: .cropBox)
                            guard let data = shown.tiffRepresentation, let s = CGImageSourceCreateWithData(data as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { throw bad(f, "couldn't be drawn") }
                            try write(i, t, from: s, to: new(f, d.pageCount > 1 ? " page \(n + 1)" : "", to.rawValue))
                        }
                    } else {
                        let s = try open(f)
                        if CGImageSourceGetType(s) as String? == t.identifier { throw bad(f, "is a \(to.rawValue.uppercased()) already") }
                        try write(try image(s, f), t, from: s, to: new(f, "", to.rawValue))
                    }
                }
            case .percent, .width:
                for f in files {
                    let s = try open(f), i = try image(s, f), long = max(i.width, i.height)
                    var goal = long, name = " small"
                    if case .percent(let n) = job { goal = max(1, long * n / 100) }
                    if case .width(let n) = job { guard n < long else { throw bad(f, "is smaller than that already") }; goal = n; name = " \(n)" }
                    let (t, ext) = type(f, s)
                    try write(try image(s, f, longest: goal), t, from: s, to: new(f, name, ext))
                }
            case .turn(let way):
                for f in files {
                    if isPDF(f) {
                        guard let d = PDFDocument(url: f), !d.isLocked else { throw bad(f, "is locked or can't be read") }
                        for n in 0..<d.pageCount { if let p = d.page(at: n) { p.rotation = (p.rotation + (way == .left ? 270 : way == .right ? 90 : 180)) % 360 } }
                        let to = new(f, " turned", "pdf")
                        guard d.write(to: to) else { throw bad(to, "couldn't be written") }
                        continue
                    }
                    let s = try open(f), i = try image(s, f), (t, ext) = type(f, s), side = way != .around
                    // Its own colors where that is possible. Gray and print colors need another space.
                    let space = i.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.displayP3)!
                    guard let c = CGContext(data: nil, width: side ? i.height : i.width, height: side ? i.width : i.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw bad(f, "is too big") }
                    c.translateBy(x: CGFloat(c.width) / 2, y: CGFloat(c.height) / 2)
                    c.rotate(by: way == .left ? .pi / 2 : way == .right ? -.pi / 2 : .pi)
                    c.draw(i, in: CGRect(x: -CGFloat(i.width) / 2, y: -CGFloat(i.height) / 2, width: CGFloat(i.width), height: CGFloat(i.height)))
                    guard let r = c.makeImage() else { throw bad(f, "couldn't be turned") }
                    try write(r, t, from: s, to: new(f, " turned", ext))
                }
            case .forgetPlace:
                for f in files {
                    let s = try open(f), to = new(f, " without location", f.pathExtension)
                    // The picture itself is copied as it is, so it loses nothing. What it says about itself has to be handed over, or it forgets which side is up.
                    guard let t = CGImageSourceGetType(s), let about = CGImageSourceCopyMetadataAtIndex(s, 0, nil), let d = CGImageDestinationCreateWithURL(to as CFURL, t, 1, nil), CGImageDestinationCopyImageSource(d, s, [kCGImageDestinationMetadata: about, kCGImageMetadataShouldExcludeGPS: true] as CFDictionary, nil), place(to) == false
                    else { throw bad(f, "can't be saved without its location") }
                }
            case .text: break
            }
            return made
        } catch { for u in made { try? FileManager.default.removeItem(at: u) }; throw error }
    }

    /// Whether the picture says where it was taken.
    static func place(_ f: URL) -> Bool {
        guard let s = CGImageSourceCreateWithURL(f as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return false }
        return p[kCGImagePropertyGPSDictionary] != nil
    }

    static func text(_ files: [URL]) throws -> String {
        try files.map { f in
            if isPDF(f) {
                guard let d = PDFDocument(url: f), !d.isLocked else { throw bad(f, "is locked or can't be read") }
                if let t = d.string?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
                // A scan is only pictures of pages.
                return try (0..<min(d.pageCount, 30)).compactMap { d.page(at: $0) }.map { p in
                    let b = p.bounds(for: .cropBox).size, big = 2200 / max(b.width, b.height, 1)
                    return try p.thumbnail(of: CGSize(width: b.width * big, height: b.height * big), for: .cropBox).cgImage(forProposedRect: nil, context: nil, hints: nil).map(read) ?? ""
                }.joined(separator: "\n\n")
            }
            return try read(try image(try open(f), f, longest: 6000))
        }.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static func read(_ i: CGImage) throws -> String {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        r.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: i).perform([r])
        return (r.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

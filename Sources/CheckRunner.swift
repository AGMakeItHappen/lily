import AppKit
import CoreImage
import ScreenCaptureKit
import Vision

@MainActor
enum CheckRunner {
    static func run(_ job: CheckJob) async -> Outcome {
        switch job {
        case .storage:
            let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
            guard let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys), let free = v.volumeAvailableCapacityForImportantUsage, let all = v.volumeTotalCapacity, all > 0 else { return .failed("I can't tell how much space there is") }
            func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
            return .done("\(size(free)) of \(size(Int64(all))) is free" + (Double(free) / Double(all) < 0.1 ? ". That is getting low. \u{201C}Empty the trash\u{201D} may help" : ""))
        case .busy(let memory):
            let (code, text) = await Runner.process("/bin/ps", ["-Aceo", "pcpu,rss,comm"], limit: 10)
            let top = CheckJob.heaviest(text, memory: memory)
            guard code == 0, !top.isEmpty else { return .done("Nothing stands out right now") }
            // One processor core is 100, so say it as a share of the whole Mac.
            let cores = Double(max(ProcessInfo.processInfo.activeProcessorCount, 1))
            let said = top.map { "\($0.name) \(memory ? ByteCountFormatter.string(fromByteCount: Int64($0.amount), countStyle: .memory) : "\(max(1, Int(($0.amount / cores).rounded())))%")" }.joined(separator: ", ")
            return .done(memory ? "Most memory: \(said)" : "Busiest right now: \(said) of the processor")
        case .address:
            guard let a = address() else { return .failed("This Mac isn't on a network") }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(a, forType: .string)
            return .done("\(a) on your own network. It's copied")
        case .online:
            guard address() != nil else { return .failed("This Mac isn't on a network. Is Wi-Fi switched on?") }
            // The page macOS itself asks for to see whether a network leads anywhere.
            var r = URLRequest(url: URL(string: "https://captive.apple.com/hotspot-detect.html")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
            r.httpMethod = "GET"
            let from = Date()
            guard let (d, _) = try? await URLSession(configuration: .ephemeral).data(for: r) else { return .failed("You're on a network, but the internet doesn't answer") }
            guard String(decoding: d.prefix(500), as: UTF8.self).contains("Success") else { return .failed("This network wants you to sign in first. Open any page in your browser") }
            let ms = Int(Date().timeIntervalSince(from) * 1000)
            return .done("The internet works" + (ms > 1500 ? ", but it answers slowly" : "") + ". Say \u{201C}how fast is my internet\u{201D} to measure it")
        case .speed:
            BarModel.shared.show("Measuring for up to half a minute\u{2026}", error: false)
            let (code, text) = await Runner.process("/usr/bin/networkQuality", ["-c"], limit: 60)
            guard code == 0, let said = CheckJob.speed(text) else { return .failed("It couldn't be measured. Is the internet working?") }
            return .done(said)
        case .system:
            let v = ProcessInfo.processInfo.operatingSystemVersion
            return .done("macOS \(v.majorVersion).\(v.minorVersion)\(v.patchVersion > 0 ? ".\(v.patchVersion)" : "")")
        case .model:
            func ask(_ key: String) -> String {
                var size = 0
                guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 1 else { return "" }
                var bytes = [CChar](repeating: 0, count: size)
                return sysctlbyname(key, &bytes, &size, nil, 0) == 0 ? String(cString: bytes) : ""
            }
            let chip = ask("machdep.cpu.brand_string"), model = ask("hw.model")
            return .done("\(chip.isEmpty ? "A Mac" : "A Mac with \(chip)"), \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB of memory\(model.isEmpty ? "" : ". Its model is \(model)")")
        case .screen:
            guard let s = NSScreen.main else { return .failed("No screen was found") }
            let k = s.backingScaleFactor, n = NSScreen.screens.count
            return .done("\(Int(s.frame.width * k)) by \(Int(s.frame.height * k)) pixels, shown as \(Int(s.frame.width)) by \(Int(s.frame.height))\(n > 1 ? ". There are \(n) screens" : "")")
        case .name: return .done(Host.current().localizedName ?? "This Mac has no name")
        case .uptime:
            var t = timeval(), n = MemoryLayout<timeval>.size
            guard sysctlbyname("kern.boottime", &t, &n, nil, 0) == 0 else { return .failed("I can't tell") }
            let on = Date(timeIntervalSince1970: Double(t.tv_sec)), f = DateComponentsFormatter()
            f.unitsStyle = .full; f.maximumUnitCount = 2; f.allowedUnits = [.day, .hour, .minute]
            return .done("This Mac was started \(f.string(from: on, to: Date()) ?? "a while") ago")
        }
    }

    /// The address on the local network. Nothing is asked on the internet.
    static func address() -> String? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return nil }
        defer { freeifaddrs(first) }
        var found: [String: String] = [:], at = first
        while let i = at?.pointee {
            defer { at = i.ifa_next }
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), i.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING), i.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(a, socklen_t(a.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 { found[String(cString: i.ifa_name)] = String(cString: text) }
        }
        return found.filter { $0.key.hasPrefix("en") }.min { $0.key < $1.key }?.value ?? found.min { $0.key < $1.key }?.value
    }

    static func password(_ count: Int) -> Outcome {
        secretly(Password.make(count))
        return .done("Copied a new password with \(count) characters. Paste it where you need it, and let your password manager keep it")
    }

    /// Marked so that clipboard histories, mine too, leave it out.
    private static func secretly(_ s: String) {
        let b = NSPasteboard.general
        b.clearContents()
        b.setString(s, forType: .string)
        b.setString("", forType: .init("org.nspasteboard.ConcealedType"))
    }

    // MARK: QR codes

    static func run(_ job: CodeJob) async -> Outcome {
        switch job {
        case .make(let said):
            let text = said.isEmpty ? NSPasteboard.general.string(forType: .string) ?? "" : said
            guard !text.isEmpty else { return .failed("Copy something first, or say what the code is for") }
            guard let picture = make(CodeJob.content(text)) else { return .failed("That is too long for a QR code") }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("QR code.png")
            guard let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]), (try? png.write(to: file)) != nil else { return .failed("The code couldn't be made") }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setData(png, forType: .png)
            Preview.shared.show(file.path)
            return .done("Here is the code. It's copied too")
        case .scan:
            guard CGPreflightScreenCaptureAccess() else {
                CGRequestScreenCaptureAccess()
                return .failed("To read a code, Lily needs to see your screen. Allow it in System Settings > Privacy & Security > Screen Recording, then quit and reopen Lily")
            }
            BarModel.shared.hide()
            try? await Task.sleep(nanoseconds: 300_000_000)
            defer { BarModel.shared.reveal() }
            do {
                let mouse = NSEvent.mouseLocation
                guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main, let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return .failed("No screen was found") }
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first(where: { $0.displayID == number }) else { return .failed("The screen couldn't be read") }
                let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }, setup = SCStreamConfiguration()
                setup.width = Int(screen.frame.width * screen.backingScaleFactor)
                setup.height = Int(screen.frame.height * screen.backingScaleFactor)
                setup.showsCursor = false
                let picture = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingApplications: own, exceptingWindows: []), configuration: setup)
                let codes = try await read(picture)
                guard let first = codes.first else { return .failed("I don't see a QR code on this screen") }
                let links = codes.compactMap(CodeJob.link)
                // Never opened by itself: a code can lead anywhere.
                if !links.isEmpty { return .list("Return opens it. Look at the site's name first", links.map { Suggestion(title: $0.host, detail: $0.url.absoluteString, symbol: "qrcode", actions: [.openURL($0.url)]) }) }
                if first.uppercased().hasPrefix("WIFI:") { secretly(first); return .done("It holds the details of a Wi-Fi network. I copied them") }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(first, forType: .string)
                return .done("It says \u{201C}\(first.prefix(200))\u{201D}. It's copied")
            } catch { return .failed("The screen couldn't be read: \(error.localizedDescription)") }
        }
    }

    /// Sharp edges, and the white border that phones need around it.
    nonisolated static func make(_ text: String) -> CGImage? {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(text.utf8), forKey: "inputMessage")
        f.setValue("M", forKey: "inputCorrectionLevel")
        guard let out = f.outputImage, out.extent.width > 1, let small = CIContext().createCGImage(out, from: out.extent) else { return nil }
        let dot = max(8, 800 / (small.width + 8)), side = (small.width + 8) * dot
        guard let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(.white)
        c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        c.interpolationQuality = .none
        c.draw(small, in: CGRect(x: 4 * dot, y: 4 * dot, width: small.width * dot, height: small.height * dot))
        return c.makeImage()
    }

    nonisolated static func read(_ picture: CGImage) async throws -> [String] {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.qr]
                do { try VNImageRequestHandler(cgImage: picture).perform([request]) } catch { done.resume(throwing: error); return }
                var seen = Set<String>()
                done.resume(returning: (request.results ?? []).compactMap(\.payloadStringValue).filter { !$0.isEmpty && seen.insert($0).inserted })
            }
        }
    }
}

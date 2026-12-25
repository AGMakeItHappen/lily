import AppKit
import ApplicationServices
import ScreenCaptureKit
import SwiftUI
import Vision

/// Finds a word or button on the screen. The picture of the screen is read on this Mac and never saved or sent anywhere.
@MainActor
enum ScreenReader {
    static func click(_ wanted: String, _ kind: ClickKind) async -> Outcome {
        guard Clicker.isAllowed else { return Clicker.askForPermission() }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            return .failed("To find words, Lily needs to see your screen. Allow it in System Settings > Privacy & Security > Screen Recording, then quit and reopen Lily")
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main, let main = NSScreen.screens.first,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { return .failed("No screen was found") }
        BarModel.shared.hide()
        try? await Task.sleep(nanoseconds: 350_000_000)

        let f = screen.frame
        let area = CGRect(x: f.minX, y: main.frame.maxY - f.maxY, width: f.width, height: f.height)
        var found: [ScreenTarget] = [], near: [ScreenTarget] = []
        if AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication, app != .current {
            (found, near) = await buttons(of: app.processIdentifier, wanted: wanted, area: area)
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == number }) else { return .failed("The screen couldn't be read") }
            let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            let setup = SCStreamConfiguration()
            setup.width = Int(f.width * screen.backingScaleFactor)
            setup.height = Int(f.height * screen.backingScaleFactor)
            setup.showsCursor = false
            let picture = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(display: display, excludingApplications: own, exceptingWindows: []), configuration: setup)
            var seen = try await words(in: picture, wanted: wanted, area: area)
            // Small or faint words are often missed at first, so look again more closely before giving up.
            if found.isEmpty, seen.exact.isEmpty { seen = try await words(in: picture, wanted: wanted, area: area, closely: true) }
            found += seen.exact
            near += seen.near
        } catch { return .failed("The screen couldn't be read: \(error.localizedDescription)") }

        let best = ScreenTarget.best(found)
        if best.isEmpty {
            // The closest things are only ever offered, never clicked by themselves.
            let close = ScreenTarget.closest(near), missing = "I couldn't see \u{201C}\(wanted)\u{201D} on the screen"
            guard !close.isEmpty, !Runner.unattended else { return .failed(missing) }
            guard let target = await TargetChooser.choose(from: close, screen: f, area: area, title: "\(missing). These are the closest. Click one or press its number, or Escape to cancel.") else { return .done("") }
            return await Clicker.click(at: CGPoint(x: target.x, y: target.y), kind) ? .done("") : .failed(GuardedInput.refusal)
        }
        // Several equally good matches: guessing could press the wrong thing, so ask.
        guard let target = best.count == 1 ? best[0] : await TargetChooser.choose(from: best, screen: f, area: area) else { return .done("") }
        return await Clicker.click(at: CGPoint(x: target.x, y: target.y), kind) ? .done("") : .failed(GuardedInput.refusal)
    }

    /// The places where the words are, and things that come close. Looking closely enlarges the picture a part at a time.
    nonisolated static func words(in picture: CGImage, wanted: String, area: CGRect, closely: Bool = false) async throws -> (exact: [ScreenTarget], near: [ScreenTarget]) {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                var exact: [ScreenTarget] = [], near: [ScreenTarget] = []
                // The parts overlap, so that a word on the edge of one is whole in the next.
                let parts = closely ? [0.0, 0.3, 0.6].flatMap { y in [0.0, 0.3, 0.6].map { CGRect(x: $0, y: y, width: 0.4, height: 0.4) } } : [CGRect(x: 0, y: 0, width: 1, height: 1)]
                for part in parts {
                    guard let image = closely ? enlarged(picture, part) : picture else { continue }
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    request.usesLanguageCorrection = false
                    do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch { done.resume(throwing: error); return }
                    for line in request.results ?? [] {
                        func target(_ text: VNRecognizedText, _ range: Range<String.Index>, _ score: Int) -> ScreenTarget {
                            // Boxes are fractions of the picture, counted up from the bottom.
                            let box = (try? text.boundingBox(for: range))??.boundingBox ?? line.boundingBox
                            return ScreenTarget(text: String(text.string[range]), x: area.minX + (part.minX + box.midX * part.width) * area.width,
                                                y: area.minY + (part.minY + (1 - box.midY) * part.height) * area.height, score: score)
                        }
                        // Its second and third guesses are often right about a single misread letter.
                        let guesses = line.topCandidates(3)
                        if let (n, hit) = guesses.enumerated().compactMap({ n, t in ScreenTarget.match(wanted, in: t.string).map { (n, $0) } }).max(by: { ($0.1.1, $1.0) < ($1.1.1, $0.0) }) {
                            exact.append(target(guesses[n], hit.0, hit.1 - (n > 0 ? 3 : 0)))
                        } else if let text = guesses.first, let (range, score) = ScreenTarget.near(wanted, in: text.string) {
                            near.append(target(text, range, score))
                        }
                    }
                }
                done.resume(returning: (exact, near))
            }
        }
    }

    nonisolated private static func enlarged(_ picture: CGImage, _ part: CGRect) -> CGImage? {
        let w = Double(picture.width), h = Double(picture.height)
        guard let cut = picture.cropping(to: CGRect(x: part.minX * w, y: part.minY * h, width: part.width * w, height: part.height * h)),
              let c = CGContext(data: nil, width: cut.width * 2, height: cut.height * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(cut, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
        return c.makeImage()
    }

    /// Buttons that describe themselves to assistive tools, which includes ones that only show an icon.
    nonisolated private static func buttons(of pid: pid_t, wanted: String, area: CGRect) async -> (exact: [ScreenTarget], near: [ScreenTarget]) {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let pressable: Set<String> = ["AXButton", "AXLink", "AXMenuItem", "AXMenuBarItem", "AXCheckBox", "AXRadioButton",
                                              "AXPopUpButton", "AXMenuButton", "AXDisclosureTriangle"]
                func read(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
                    var v: CFTypeRef?
                    return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
                }
                let root = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(root, 0.3)
                // Apps built on Electron, such as Discord, only describe their buttons after being asked to.
                if AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success { usleep(250_000) }
                var queue = [root], next = 0, found: [ScreenTarget] = [], near: [ScreenTarget] = []
                let deadline = Date().addingTimeInterval(1.5)
                while next < queue.count, next < 4000, Date() < deadline {
                    let e = queue[next]
                    next += 1
                    if let role = read(e, kAXRoleAttribute) as? String, pressable.contains(role),
                       let p = read(e, kAXPositionAttribute), let s = read(e, kAXSizeAttribute),
                       CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() {
                        var origin = CGPoint.zero, size = CGSize.zero
                        AXValueGetValue(p as! AXValue, .cgPoint, &origin)
                        AXValueGetValue(s as! AXValue, .cgSize, &size)
                        let middle = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
                        if size.width > 1, size.height > 1, area.contains(middle) {
                            let names = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXValueAttribute].compactMap { read(e, $0) as? String }
                            if let hit = names.compactMap({ n in ScreenTarget.match(wanted, in: n).map { (n, $0.1) } }).max(by: { $0.1 < $1.1 }) {
                                found.append(ScreenTarget(text: hit.0, x: middle.x, y: middle.y, score: hit.1 + ScreenTarget.buttonBonus))
                            } else if let hit = names.compactMap({ n in ScreenTarget.near(wanted, in: n).map { (n, $0.1) } }).max(by: { $0.1 < $1.1 }) {
                                near.append(ScreenTarget(text: hit.0, x: middle.x, y: middle.y, score: hit.1 + ScreenTarget.buttonBonus))
                            }
                        }
                    }
                    if let children = read(e, kAXChildrenAttribute) as? [AXUIElement] { queue += children }
                }
                done.resume(returning: (found, near))
            }
        }
    }
}

/// Numbers the matches on the screen. Click one or press its number; Escape cancels.
@MainActor
enum TargetChooser {
    private static var panel: ChooserPanel?
    private static var answer: ((ScreenTarget?) -> Void)?
    static var isOpen: Bool { panel != nil }
    static func pick(_ n: Int) { panel?.pick(n - 1) }

    static func choose(from targets: [ScreenTarget], screen: CGRect, area: CGRect, title: String = "Which one? Click it or press its number. Escape cancels.") async -> ScreenTarget? {
        finish(nil)
        let list = Array(targets.prefix(9))
        let chosen: ScreenTarget? = await withCheckedContinuation { done in
            answer = { done.resume(returning: $0) }
            let p = ChooserPanel(contentRect: screen, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.isReleasedWhenClosed = false
            p.hidesOnDeactivate = false
            p.level = .popUpMenu
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.pick = { n in if list.indices.contains(n) { finish(list[n]) } }
            let host = NSHostingView(rootView: ChooserView(targets: list, area: area, look: Look(BarModel.shared.settings), title: title) { finish($0) })
            host.sizingOptions = []
            p.contentView = host
            p.setFrame(screen, display: true)
            panel = p
            p.makeKeyAndOrderFront(nil)
            BarModel.shared.listenOn()
        }
        // Give the app underneath a moment to get its focus back before the click.
        try? await Task.sleep(nanoseconds: 150_000_000)
        return chosen
    }

    static func finish(_ target: ScreenTarget?) {
        panel?.orderOut(nil)
        panel = nil
        let done = answer
        answer = nil
        done?(target)
    }
}

private final class ChooserPanel: NSPanel {
    var pick: (Int) -> Void = { _ in }
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if event.keyCode == 53 { TargetChooser.finish(nil) }
            else if let n = Int(event.charactersIgnoringModifiers ?? "") { pick(n - 1) }
            return
        }
        super.sendEvent(event)
    }
}

private struct ChooserView: View {
    let targets: [ScreenTarget]
    let area: CGRect
    let look: Look
    let title: String
    private var theme: Theme { look.theme }
    let pick: (ScreenTarget?) -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.18).contentShape(Rectangle()).onTapGesture { pick(nil) }
            Text(title).font(look.font(15, .medium))
                .foregroundStyle(theme.textColor).padding(14).card(look).padding(.top, 60)
            ForEach(Array(targets.enumerated()), id: \.offset) { index, t in
                Button { pick(t) } label: {
                    Text("\(index + 1)").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.onAccentColor)
                        .frame(width: 30, height: 30).background(Circle().fill(theme.accentColor))
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2)).shadow(radius: 4)
                }
                .buttonStyle(.plain).position(x: t.x - area.minX, y: t.y - area.minY)
            }
        }
        .ignoresSafeArea()
    }
}

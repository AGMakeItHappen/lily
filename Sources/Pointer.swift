import AppKit

/// Moves the mouse, drags and scrolls by voice, by a distance or until told to stop.
@MainActor
final class Pointer {
    static let shared = Pointer()
    private var glide: Timer?
    private var way = CGVector.zero, scrolls = false, speed = 1.0, began = Date(), expected = CGPoint.zero
    var isMoving: Bool { glide != nil }

    func run(_ m: PointerMove) async -> Outcome {
        guard Clicker.isAllowed else { return Clicker.askForPermission() }
        switch m {
        case .faster, .slower:
            guard isMoving else { return .failed("Nothing is moving") }
            speed = min(max(speed * (m == .faster ? 1.6 : 1 / 1.6), 0.25), 6)
            return .done("")
        default: break
        }
        halt()
        let model = BarModel.shared
        if model.active { model.hide(); try? await Task.sleep(nanoseconds: 300_000_000) }
        model.staysAway = true
        let here = CGEvent(source: nil)?.location ?? .zero
        switch m {
        case .move(let v): return await travel(from: here, by: v, dragging: false)
        case .drag(let v): return await travel(from: here, by: v, dragging: true)
        case .scroll(let v, let times):
            for _ in 0..<(12 * times) {
                guard scroll(CGVector(dx: v.dx * 45, dy: v.dy * 45), at: here) else { return .failed(GuardedInput.refusal) }
                try? await Task.sleep(nanoseconds: 12_000_000)
            }
        case .keepMoving(let v), .keepScrolling(let v):
            way = v; speed = 1; began = Date(); expected = here
            if case .keepScrolling = m { scrolls = true } else { scrolls = false }
            let t = Timer(timeInterval: 1 / 40, repeats: true) { _ in MainActor.assumeIsolated { Pointer.shared.tick() } }
            RunLoop.main.add(t, forMode: .common)
            glide = t
        case .faster, .slower: break
        }
        return .done("")
    }

    @discardableResult
    func halt() -> Bool {
        defer { glide?.invalidate(); glide = nil }
        return isMoving
    }

    private func tick() {
        let now = CGEvent(source: nil)?.location ?? .zero
        // A hand on the mouse always wins, and nothing goes on for ever.
        if hypot(now.x - expected.x, now.y - expected.y) > (scrolls ? 25 : 6) || Date().timeIntervalSince(began) > (scrolls ? 180 : 20) { halt(); return }
        if scrolls {
            if !scroll(CGVector(dx: way.dx * 3 * speed, dy: way.dy * 3 * speed), at: now) { halt() }
        } else {
            expected = stay(CGPoint(x: now.x + way.dx * 5 * speed, y: now.y + way.dy * 5 * speed), near: now)
            move(to: expected, .mouseMoved)
        }
    }

    /// From one place on the screen to another.
    func drag(_ a: CGPoint, _ b: CGPoint) async -> Outcome {
        guard Clicker.isAllowed else { return Clicker.askForPermission() }
        move(to: a, .mouseMoved)
        try? await Task.sleep(nanoseconds: 60_000_000)
        return await travel(from: a, by: CGVector(dx: b.x - a.x, dy: b.y - a.y), dragging: true)
    }

    private func travel(from a: CGPoint, by v: CGVector, dragging: Bool) async -> Outcome {
        let b = stay(CGPoint(x: a.x + v.dx, y: a.y + v.dy), near: a), steps = 20
        func button(_ kind: CGEventType, _ p: CGPoint, letsGo: Bool = false) -> Bool {
            GuardedInput.send(CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: p, mouseButton: .left), to: .point(p), letsGo: letsGo)
        }
        if dragging {
            // Both ends have to be allowed before the button goes down.
            guard !GuardedInput.isProtected(at: b), button(.leftMouseDown, a) else { return .failed(GuardedInput.refusal) }
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        for n in 1...steps {
            let t = Double(n) / Double(steps), p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            move(to: p, dragging ? .leftMouseDragged : .mouseMoved)
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        if dragging { try? await Task.sleep(nanoseconds: 120_000_000); _ = button(.leftMouseUp, b, letsGo: true) }
        return .done("")
    }

    private func move(to p: CGPoint, _ kind: CGEventType) {
        _ = GuardedInput.send(CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: p, mouseButton: .left), to: .pointer)
    }
    private func scroll(_ v: CGVector, at p: CGPoint) -> Bool {
        GuardedInput.send(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(v.dy.rounded(.awayFromZero)), wheel2: Int32(v.dx.rounded(.awayFromZero)), wheel3: 0), to: .point(p))
    }

    /// Keeps the pointer on a display.
    private func stay(_ p: CGPoint, near old: CGPoint) -> CGPoint {
        guard let main = NSScreen.screens.first else { return old }
        let all = NSScreen.screens.map { CGRect(x: $0.frame.minX, y: main.frame.maxY - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        if all.contains(where: { $0.contains(p) }) { return p }
        let a = all.first { $0.contains(old) } ?? all[0]
        return CGPoint(x: min(max(p.x, a.minX), a.maxX - 1), y: min(max(p.y, a.minY), a.maxY - 1))
    }
}

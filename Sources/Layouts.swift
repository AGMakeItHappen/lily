import AppKit

/// Puts apps side by side, and remembers where windows were.
@MainActor
enum Layouts {
    struct Spot: Codable, Equatable {
        var app: String, name: String
        /// Shares of the display it is on, so that it still fits when the display changes.
        var display: Int, x: Double, y: Double, width: Double, height: Double
    }
    private static var file: URL { BarModel.shared.store.root.appendingPathComponent("layouts.json") }
    static func saved() -> [String: [Spot]] { (try? JSONDecoder().decode([String: [Spot]].self, from: Data(contentsOf: file))) ?? [:] }
    private static func write(_ all: [String: [Spot]]) throws {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(all).write(to: file, options: .atomic)
    }

    static func run(_ r: LayoutRequest) async -> Outcome {
        do {
            switch r {
            case .save(let name):
                guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
                let spots = current()
                guard !spots.isEmpty else { return .failed("No windows are open") }
                var all = saved()
                if all[name] != nil, !Runner.confirm("Replace the layout \u{201C}\(name)\u{201D}?", "The windows open now will take its place.", button: "Replace") { return .done("Kept the old one") }
                all[name] = spots
                try write(all)
                return .done("Saved \(spots.count) window\(spots.count == 1 ? "" : "s"). Say \u{201C}\(name) layout\u{201D} to bring \(spots.count == 1 ? "it" : "them") back")
            case .restore(let name):
                guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
                guard let spots = saved()[name] else { return .failed("No layout is called \(name). Say \u{201C}save this layout as \(name)\u{201D} first") }
                return await restore(spots)
            case .forget(let name):
                var all = saved()
                guard let old = all[name] else { return .failed("No layout is called \(name)") }
                guard Runner.confirm("Delete the layout \u{201C}\(name)\u{201D}?", "It holds \(old.count) window\(old.count == 1 ? "" : "s"). The windows themselves stay.", button: "Delete") else { return .done("Kept it") }
                all[name] = nil
                try write(all)
                return .done("Deleted the layout \(name)")
            case .list:
                let all = saved()
                guard !all.isEmpty else { return .done("You have no layouts yet. Arrange your windows and say \u{201C}save this layout as work\u{201D}") }
                return .list("Return puts the windows back", all.keys.sorted().map { n in
                    Suggestion(title: n.prefix(1).uppercased() + n.dropFirst(), detail: ListRequest.join(Array(Set(all[n]!.map(\.name))).sorted()), symbol: "rectangle.3.group.fill", actions: [.tool(.ability(.layout(.restore(n))))], key: "layout" + n)
                })
            }
        } catch { return .failed("Couldn't save it: \(error.localizedDescription)") }
    }

    private static func current() -> [Spot] {
        let areas = Windows.areas()
        return AppCatalog.runningApps.filter { !$0.isHidden && $0 != .current }.flatMap { app in
            Windows.standing(app.processIdentifier).compactMap { w -> Spot? in
                guard let f = Windows.frame(w), let id = app.bundleIdentifier, f.width > 60, f.height > 60 else { return nil }
                let n = areas.firstIndex { $0.contains(CGPoint(x: f.midX, y: f.midY)) } ?? 0, a = areas[n]
                return Spot(app: id, name: app.localizedName ?? id, display: n, x: (f.minX - a.minX) / a.width, y: (f.minY - a.minY) / a.height, width: f.width / a.width, height: f.height / a.height)
            }
        }
    }

    private static func restore(_ spots: [Spot]) async -> Outcome {
        BarModel.shared.hide()
        BarModel.shared.staysAway = true
        let areas = Windows.areas()
        var missing: [String] = []
        for (id, places) in Dictionary(grouping: spots, by: \.app) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), let pid = await Windows.ready(url) else { missing.append(places[0].name); continue }
            for (s, w) in zip(places, Windows.standing(pid)) {
                let a = areas.indices.contains(s.display) ? areas[s.display] : areas[0]
                _ = Windows.set(w, CGRect(x: a.minX + s.x * a.width, y: a.minY + s.y * a.height, width: s.width * a.width, height: s.height * a.height))
            }
        }
        return missing.isEmpty ? .done("") : .failed("\(ListRequest.join(missing)) didn't open a window")
    }

    /// "Safari on the left and Notes on the right"
    static func place(_ all: [AppPlace]) async -> Outcome {
        guard AXIsProcessTrusted() else { return Clicker.askForPermission() }
        BarModel.shared.hide()
        BarModel.shared.staysAway = true
        var problems: [String] = []
        for p in all {
            guard let pid = await Windows.ready(URL(fileURLWithPath: p.app.path)), let w = Windows.standing(pid).first, let old = Windows.frame(w) else { problems.append(p.app.name); continue }
            guard let new = p.place.frame(for: old, in: Windows.areas()), Windows.set(w, new) else { problems.append(p.app.name); continue }
            Windows.front(w, pid)
        }
        return problems.isEmpty ? .done("") : .failed("\(ListRequest.join(problems)) couldn't be moved")
    }
}

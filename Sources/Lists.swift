import AppKit

/// Notes and lists, kept as plain text files with one thing on each line.
@MainActor
enum Lists {
    static var folder: URL { BarModel.shared.store.root.appendingPathComponent("Lists", isDirectory: true) }
    private static func file(_ name: String) -> URL { folder.appendingPathComponent(ListRequest.fileName(name) + ".txt") }

    static func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".txt") && !$0.hasPrefix(".") }.map { String($0.dropLast(4)) }.sorted()
    }
    static func items(_ name: String) -> [String] {
        ((try? String(contentsOf: file(name), encoding: .utf8)) ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    private static func write(_ items: [String], _ name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try items.map { $0 + "\n" }.joined().write(to: file(name), atomically: true, encoding: .utf8)
    }
    private static func called(_ name: String) -> String { name == ListRequest.notes ? "notes" : "\(name) list" }

    static func run(_ r: ListRequest) -> Outcome {
        let model = BarModel.shared
        do {
            switch r {
            case .add(let new, let name):
                let old = items(name), fresh = new.filter { n in !old.contains { $0.lowercased() == n.lowercased() } }
                guard !fresh.isEmpty else { return .done("\(new.count == 1 ? "That is" : "Those are") already on your \(called(name))") }
                try write(old + fresh, name)
                return .done(name == ListRequest.notes ? "Noted" : "Added \(ListRequest.join(fresh)) to your \(called(name))")
            case .show(let name):
                let all = items(name)
                guard !all.isEmpty else { return .done(name == ListRequest.notes ? "You have no notes. Say \u{201C}note call the bank\u{201D} to make one" : "There is nothing on your \(called(name)). Say \u{201C}add milk to my \(name) list\u{201D}") }
                guard model.active else { return .done("\(all.count) on your \(called(name)): \(ListRequest.join(Array(all.suffix(12))))") }
                Speaker.shared.say(ListRequest.join(all))
                return .list(name == ListRequest.notes ? "Your notes. Return copies one" : "Your \(called(name)). Return takes one off", all.reversed().prefix(12).map {
                    Suggestion(title: $0, detail: "", symbol: name == ListRequest.notes ? "note.text" : "circle", actions: [name == ListRequest.notes ? .tool(.copy($0, "the note")) : .tool(.ability(.list(.remove($0, name))))], key: name + "|" + $0)
                })
            case .remove(let item, let name):
                var all = items(name)
                let key = item.lowercased()
                guard let i = all.firstIndex(where: { $0.lowercased() == key }) ?? all.firstIndex(where: { $0.lowercased().contains(key) }) else { return .failed("\u{201C}\(item)\u{201D} isn't on your \(called(name))") }
                let gone = all.remove(at: i)
                try write(all, name)
                return .done("Took \(gone) off your \(called(name))")
            case .keep: return .done("")
            case .find(let words):
                let key = words.lowercased(), hits = items(ListRequest.notes).filter { $0.lowercased().contains(key) }
                guard !hits.isEmpty else { return .failed("No note mentions \u{201C}\(words)\u{201D}") }
                guard model.active else { return .done(hits.suffix(3).joined(separator: ". ")) }
                return .list("Notes about \(words). Return copies one", hits.reversed().prefix(12).map { Suggestion(title: $0, detail: "", symbol: "note.text", actions: [.tool(.copy($0, "the note"))], key: "note:" + $0) })
            case .removeLast(let name):
                var all = items(name)
                guard let gone = all.popLast() else { return .failed("There is nothing on your \(called(name))") }
                try write(all, name)
                return .done("Took \u{201C}\(gone.prefix(80))\u{201D} off your \(called(name))")
            case .clear(let name):
                let n = items(name).count
                guard n > 0 else { return .done("There is nothing on your \(called(name))") }
                guard Runner.confirm("Clear your \(called(name))?", "\(n == 1 ? "The one thing" : "All \(n) things") on it will be moved to the Trash.", button: "Clear") else { return .done("Your \(called(name)) \(name == ListRequest.notes ? "are" : "is") as before") }
                try model.store.discard(file(name))
                return .done("Cleared your \(called(name))")
            case .all:
                let all = names()
                guard !all.isEmpty else { return .done("You have no lists yet. Say \u{201C}add milk to my shopping list\u{201D}") }
                return .list("Your lists", all.map { n in
                    let things = items(n)
                    return Suggestion(title: called(n).prefix(1).uppercased() + called(n).dropFirst(), detail: "\(things.count): \(ListRequest.join(Array(things.prefix(4))))", symbol: "list.bullet", actions: [.tool(.ability(.list(.show(n))))], key: "list" + n)
                })
            }
        } catch { return .failed("Couldn't save it: \(error.localizedDescription)") }
    }
}

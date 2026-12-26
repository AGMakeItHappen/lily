import Foundation

/// Leaving something to chance.
enum ChoiceJob: Hashable {
    case pick([String], Int), roll(Int, Int), shuffle([String]), joke

    static func parse(_ raw: String) -> ChoiceJob? {
        let text = raw.replacingOccurrences(of: "\u{2019}", with: "'")
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        func number(_ s: String) -> Int? { s.isEmpty ? nil : Int(s) ?? SpokenNumber.parse(s.lowercased()) }
        if groups("(?:(?:tell|give) (?:me|us) |say |do you know |got )?(?:a |another |any )(?:\\w+ )?jokes?|make me laugh|(?:tell me |say )something funny") != nil { return .joke }
        if let g = groups("(?:roll|throw) (?:(a|an|the|[0-9]{1,2}|two|three|four|five|six|seven|eight|nine|ten) )?(?:d([0-9]{1,3})|([0-9]{1,3})[- ]sided (?:dice|die)|dice)s?") {
            let count = number(g[1]) ?? 1, sides = Int(g[2] + g[3]) ?? 6
            // One ordinary die has its own command.
            guard (1...20).contains(count), (2...100).contains(sides), count > 1 || sides != 6 else { return nil }
            return .roll(count, sides)
        }
        if let g = groups("(?:shuffle|mix up|put in (?:a )?random order)[: ]+(.+)"), let all = list(g[1]), all.count > 2 { return .shuffle(all) }
        if let g = groups("(?:pick|choose|decide|select|draw)(?: for me)?(?: (one|two|three|four|five|[0-9]|a (?:random )?(?:name|one|winner)|a random \\w+|randomly))?(?: at random)?(?: for me)? (?:from|between|out of|among|of)[: ]+(.+)|(?:should (?:i|we) (?:have|get|pick|choose|do|eat|play|watch) )(.+ or .+)") {
            guard let all = list(g[2] + g[3]) else { return nil }
            let n = number(g[1]) ?? 1
            return n < all.count ? .pick(all, n) : nil
        }
        if let g = groups("(?:help me )?(?:pick|choose|decide)(?: for me)?[:,]? (.+ or .+)"), let all = list(g[1]) { return .pick(all, 1) }
        return nil
    }

    /// "Anna, Ben and Carl". Numbers alone belong to "a number between 1 and 10".
    static func list(_ s: String) -> [String]? {
        let all = s.replacingOccurrences(of: #",? (?:and|or) |, ?"#, with: "\u{1}", options: [.regularExpression, .caseInsensitive]).split(separator: "\u{1}").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ?.")) }.filter { !$0.isEmpty }
        guard (2...50).contains(all.count), !all.allSatisfy({ Double($0) != nil }), all.allSatisfy({ $0.count <= 40 }) else { return nil }
        return all
    }

    var title: String {
        switch self {
        case .pick(let all, let n): return "Pick \(n == 1 ? "one" : "\(n)") of \(all.count): \(ListRequest.join(all))"
        case .roll(let n, let s): return "Roll \(n) \(n == 1 ? "die" : "dice") with \(s) sides"
        case .shuffle: return "Put them in a random order"
        case .joke: return "Tell a joke"
        }
    }

    func answer() -> String {
        switch self {
        case .pick(let all, let n): return ListRequest.join(Array(all.shuffled().prefix(n)))
        case .shuffle(let all): return all.shuffled().joined(separator: ", ")
        case .roll(let n, let sides):
            let r = (0..<n).map { _ in Int.random(in: 1...sides) }
            return n == 1 ? "You rolled \(r[0])" : "You rolled \(ListRequest.join(r.map(String.init))), \(r.reduce(0, +)) in all"
        case .joke: return ChoiceJob.jokes.randomElement()!
        }
    }

    static let jokes = [
        "I told my Mac I needed a break. It went to sleep.", "Why was the computer cold? Somebody left its Windows open.", "I would tell you a joke about UDP, but you might not get it.",
        "Why do programmers mix up Halloween and Christmas? Because Oct 31 equals Dec 25.", "My calendar's days are numbered.", "I only know a few jokes about elevators, but they work on many levels.",
        "Why did the scarecrow get a prize? It was outstanding in its field.", "I used to hate facial hair, but then it grew on me.", "What do you call a fish with no eyes? A fsh.", "Parallel lines have so much in common. It's a shame they'll never meet.",
        "Why can't a bicycle stand up by itself? It is two tired.", "What is a computer's favorite snack? Microchips.",
    ]
}

import Foundation

// How your voice says the name. Like Core.swift this is plain logic without an interface, so it can be tested on its own.

/// What was learned from you saying the names a few times. It holds measurements of the sound, not recordings: they can be
/// compared with something said later, but not played.
struct VoiceProfile: Codable, Equatable {
    struct Take: Codable, Equatable {
        /// What speech recognition made of it.
        var heard: String
        var sound: [[Float]]
    }
    struct Name: Codable, Equatable { var name: String; var takes: [Take] }
    var names: [Name] = []

    static let wanted = 5

    func takes(of name: String) -> [Take] { names.first { Interpreter.squash($0.name) == Interpreter.squash(name) }?.takes ?? [] }
    /// Whether every one of these names was said often enough.
    func covers(_ list: [String]) -> Bool { !list.isEmpty && list.allSatisfy { takes(of: $0).count >= VoiceProfile.wanted } }

    /// The misheard forms of the names in use, such as "lilac" for "Lily". They only count together with the sound.
    func misheard(for list: [String]) -> [String] {
        var out: [String] = []
        let real = Set(list.map(Interpreter.squash))
        for n in names where real.contains(Interpreter.squash(n.name)) {
            for t in n.takes {
                let h = Interpreter.squash(t.heard)
                if h.count >= 2, h.count <= 24, !real.contains(h), !out.contains(where: { Interpreter.squash($0) == h }) { out.append(t.heard) }
            }
        }
        return out
    }

    /// Whether one of the names in use can be heard in this sound.
    func matches(_ samples: [Int16], names list: [String]) -> Bool {
        let real = Set(list.map(Interpreter.squash)), window = VoiceSound.features(samples)
        return names.contains { n in
            guard real.contains(Interpreter.squash(n.name)) else { return false }
            let sounds = n.takes.map(\.sound), limit = VoiceSound.limit(sounds)
            return VoiceSound.score(window, sounds) <= limit
        }
    }
}

/// Measures speech the way recognizers traditionally do (mel cepstra) and compares two pieces of it, allowing for one being
/// said faster than the other (dynamic time warping).
enum VoiceSound {
    static let rate = 16000
    private static let size = 512, frame = 400, hop = 160, bands = 26, kept = 12

    private static let hamming: [Float] = (0..<frame).map { 0.54 - 0.46 * cos(2 * .pi * Float($0) / Float(frame - 1)) }
    private static let twiddle: [(Float, Float)] = (0..<size / 2).map { let a = -2 * Float.pi * Float($0) / Float(size); return (cos(a), sin(a)) }
    private static let mel: [[(Int, Float)]] = {
        func up(_ f: Double) -> Double { 2595 * log10(1 + f / 700) }
        func down(_ m: Double) -> Double { 700 * (pow(10, m / 2595) - 1) }
        let low = up(120), high = up(7000)
        let edges = (0..<bands + 2).map { down(low + (high - low) * Double($0) / Double(bands + 1)) * Double(size) / Double(rate) }
        return (0..<bands).map { b in
            (0..<size / 2).compactMap { k in
                let x = Double(k), up = (x - edges[b]) / (edges[b + 1] - edges[b]), down = (edges[b + 2] - x) / (edges[b + 2] - edges[b + 1])
                let w = min(up, down)
                return w > 0 ? (k, Float(w)) : nil
            }
        }
    }()
    private static let cosines: [[Float]] = (1...kept).map { c in
        // The higher ones are small but matter as much, which the sine takes care of.
        let lift = 1 + 11 * sin(Float.pi * Float(c) / 22)
        return (0..<bands).map { cos(Float.pi * Float(c) * (Float($0) + 0.5) / Float(bands)) * lift }
    }

    private static func fft(_ re: inout [Float], _ im: inout [Float]) {
        var j = 0
        for i in 1..<size {
            var bit = size >> 1
            while j & bit != 0 { j ^= bit; bit >>= 1 }
            j ^= bit
            if i < j { re.swapAt(i, j); im.swapAt(i, j) }
        }
        var length = 2
        while length <= size {
            let half = length / 2, step = size / length
            for start in stride(from: 0, to: size, by: length) {
                for k in 0..<half {
                    let (c, s) = twiddle[k * step], a = start + k, b = a + half
                    let x = re[b] * c - im[b] * s, y = re[b] * s + im[b] * c
                    re[b] = re[a] - x; im[b] = im[a] - y; re[a] += x; im[a] += y
                }
            }
            length *= 2
        }
    }

    /// One row of numbers for every hundredth of a second. How loud it was is left out.
    static func features(_ samples: [Int16]) -> [[Float]] {
        guard samples.count >= frame else { return [] }
        var out: [[Float]] = []
        out.reserveCapacity(samples.count / hop)
        var re = [Float](repeating: 0, count: size), im = re, bandsNow = [Float](repeating: 0, count: bands)
        for start in stride(from: 0, through: samples.count - frame, by: hop) {
            for i in 0..<size {
                im[i] = 0
                guard i < frame else { re[i] = 0; continue }
                let now = Float(samples[start + i]), before = start + i > 0 ? Float(samples[start + i - 1]) : now
                re[i] = (now - 0.97 * before) * hamming[i]
            }
            fft(&re, &im)
            for b in 0..<bands {
                var sum: Float = 0
                for (k, w) in mel[b] { sum += w * (re[k] * re[k] + im[k] * im[k]) }
                bandsNow[b] = log(sum + 20000) // The floor keeps silence from being compared as if it were speech.
            }
            out.append(cosines.map { row in var s: Float = 0; for b in 0..<bands { s += row[b] * bandsNow[b] }; return s / Float(bands) })
        }
        return out
    }

    /// How differently the template and the closest stretch of the window sound. 0 is the same.
    static func distance(_ template: [[Float]], in window: [[Float]]) -> Float {
        let n = template.count, m = window.count
        guard n > 5, m > n / 2 else { return .infinity }
        // A start anywhere in the window is free. Each step moves on by one or two, so neither can be more than twice as fast.
        var older = [Float](repeating: .infinity, count: m), last = older, now = older
        for i in 0..<n {
            let t = template[i]
            for j in 0..<m {
                var d: Float = 0
                let w = window[j]
                for k in 0..<kept { let x = t[k] - w[k]; d += x * x }
                d = d.squareRoot()
                if i == 0 { now[j] = d; continue }
                var best = j > 0 ? last[j - 1] : .infinity
                if j > 1 { best = min(best, last[j - 2] + d * 0.5) }
                if i > 1, j > 0 { best = min(best, older[j - 1] + d * 0.5) }
                now[j] = best + d
            }
            (older, last, now) = (last, now, older)
        }
        return (last.min() ?? .infinity) / Float(n)
    }

    /// The middle one of the distances to each template, so one odd take doesn't decide.
    static func score(_ window: [[Float]], _ templates: [[[Float]]]) -> Float {
        let all = templates.map { distance($0, in: window) }.sorted()
        return all.isEmpty ? .infinity : all[all.count / 2]
    }

    /// How far off it may be, going by how much the takes differ from each other.
    static func limit(_ templates: [[[Float]]]) -> Float {
        guard templates.count >= 3 else { return 0 }
        let own = templates.indices.map { i in score(templates[i], templates.indices.filter { $0 != i }.map { templates[$0] }) }
        // Said in a sentence it differs more than on its own, and people vary more than these few takes show. In trials the
        // name came out below 4.5 and other words above it. Very short names overlap more, which is why the spelling has to be
        // close as well.
        return min(max((own.max() ?? 0) * 1.6, 4.4), 4.6)
    }
    /// Above this, a take isn't the same word as the ones before.
    static let different: Float = 4.8

    /// The part of a recording with speech in it, or nil if there is none that stands out from the background.
    static func speech(in samples: [Int16]) -> Range<Int>? {
        let step = hop
        let loud = stride(from: 0, to: samples.count - step, by: step).map { s -> Float in
            var e: Float = 0
            for i in s..<s + step { let x = Float(samples[i]); e += x * x }
            return (e / Float(step)).squareRoot()
        }
        guard loud.count > 10, let peak = loud.max() else { return nil }
        let quiet = loud.sorted()[loud.count / 10], line = max(quiet * 3, peak * 0.08, 60)
        guard peak > line * 1.5, let first = loud.firstIndex(where: { $0 > line }), let last = loud.lastIndex(where: { $0 > line }) else { return nil }
        return max(0, first - 4) * step..<min(samples.count, (last + 5) * step)
    }
}

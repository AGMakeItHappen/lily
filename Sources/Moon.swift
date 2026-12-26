import Foundation

/// When the moon is new and full, worked out on the Mac. The main terms of Jean Meeus's method, good to within a few minutes.
enum Moon {
    /// The new moon (or full moon) with this number, counted from January 2000.
    static func moment(_ number: Double, full: Bool) -> Date {
        let k: Double = number + (full ? 0.5 : 0), t: Double = k / 1236.85, rad: Double = .pi / 180
        var jd: Double = 2451550.09766 + 29.530588861 * k
        jd += 0.00015437 * t * t
        let e: Double = 1 - 0.002516 * t
        let sun: Double = (2.5534 + 29.1053567 * k) * rad
        let moon: Double = (201.5643 + 385.81693528 * k + 0.0107582 * t * t) * rad
        let node: Double = (160.7108 + 390.67050284 * k - 0.0016118 * t * t) * rad
        jd += (full ? -0.40614 : -0.40720) * sin(moon)
        jd += (full ? 0.17302 : 0.17241) * e * sin(sun)
        jd += (full ? 0.01614 : 0.01608) * sin(2 * moon)
        jd += (full ? 0.01043 : 0.01039) * sin(2 * node)
        jd += (full ? 0.00734 : 0.00739) * e * sin(moon - sun)
        jd -= (full ? 0.00515 : 0.00514) * e * sin(moon + sun)
        jd += (full ? 0.00209 : 0.00208) * e * e * sin(2 * sun)
        jd -= 0.00111 * sin(moon - 2 * node)
        // About 70 seconds between the clock of the planets and ours.
        return Date(timeIntervalSince1970: (jd - 2440587.5) * 86400 - 70)
    }

    static func next(full: Bool, after now: Date) -> Date {
        let days: Double = (now.timeIntervalSince1970 - 947182440) / 86400
        var n: Double = (days / 29.530588861).rounded(.down) - 2
        while moment(n, full: full) <= now { n += 1 }
        return moment(n, full: full)
    }

    static func phase(_ now: Date) -> String {
        let new = next(full: false, after: now), full = next(full: true, after: now), day = 86400.0
        let lastNew = next(full: false, after: now.addingTimeInterval(-31 * day)), lastFull = next(full: true, after: now.addingTimeInterval(-31 * day))
        func near(_ d: Date) -> Bool { abs(d.timeIntervalSince(now)) < 0.75 * day }
        if near(new) || near(lastNew) { return "New moon" }
        if near(full) || near(lastFull) { return "Full moon" }
        let growing = full < new, start = growing ? new.addingTimeInterval(-29.53 * day) : full.addingTimeInterval(-29.53 * day), age = now.timeIntervalSince(start) / day
        if abs(age - 7.38) < 0.75 { return growing ? "First quarter" : "Last quarter" }
        return age < 7.38 ? (growing ? "Waxing crescent" : "Waning gibbous") : (growing ? "Waxing gibbous" : "Waning crescent")
    }

    static func answer(_ raw: String, now: Date) -> String? {
        let t = raw.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " ?."))
        if let g = Interpreter.groups("(?:when(?:'s| is| will)?|what day is|how long (?:until|till)) (?:the |there be a |it be |a )?(?:next )?(full|new) moon(?: be)?|next (full|new) moon", t) {
            let d = next(full: g[1] + g[2] == "full", after: now), f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "EEEE d MMMM"
            let c = Calendar.current, days = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: d)).day ?? 0
            return days == 0 ? "Today" : days == 1 ? "Tomorrow, \(f.string(from: d))" : "\(f.string(from: d)), in \(days) days"
        }
        if Interpreter.groups("(?:what(?:'s| is) )?(?:the )?(?:(?:current )?(?:moon phase|phase of the moon)|moon (?:like )?(?:doing )?)(?: today| tonight| now)?|what phase is the moon(?: in)?(?: today| tonight| now)?|is (?:it|there|the moon) (?:a )?full(?: moon)?(?: today| tonight)?|how(?:'s| is) the moon(?: tonight)?", t) != nil { return phase(now) }
        return nil
    }
}

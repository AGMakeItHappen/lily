import Foundation

/// Asks the free services Lily uses. Only what the question needs is sent, such as a city or two currencies.
enum Online {
    static func get<T: Decodable>(_ host: String, _ path: String, _ query: [String: String]) async throws -> T {
        var c = URLComponents()
        c.scheme = "https"; c.host = host; c.path = path
        c.queryItems = query.isEmpty ? nil : query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: c.url!, timeoutInterval: 12)
        request.setValue("Lily (open source Mac app)", forHTTPHeaderField: "User-Agent")
        let (data, answer) = try await URLSession.shared.data(for: request)
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// Short answers from Wikipedia.
@MainActor
enum Encyclopedia {
    private struct Answer: Decodable {
        struct Page: Decodable { var title: String; var extract: String?; var index: Int?; var pageprops: [String: String]? }
        struct Query: Decodable { var pages: [String: Page]? }
        var query: Query?
    }

    static func answer(_ topic: String) async -> Outcome {
        let base = ["action": "query", "format": "json", "prop": "extracts|pageprops", "ppprop": "disambiguation", "exintro": "1", "explaintext": "1", "exsentences": "4", "exlimit": "max", "redirects": "1"]
        func ask(_ more: [String: String]) async throws -> Answer.Page? {
            let a: Answer = try await Online.get("en.wikipedia.org", "/w/api.php", base.merging(more) { $1 })
            return a.query?.pages?.values.filter { $0.extract?.isEmpty == false && $0.pageprops?["disambiguation"] == nil }.min { x, y in
                // "Mercury (planet)" before "Freddie Mercury"
                func rank(_ p: Answer.Page) -> Int { (p.index ?? 0) + (p.title.lowercased().hasPrefix(topic.lowercased()) ? 0 : 100) }
                return rank(x) < rank(y)
            }
        }
        do {
            // The page with that name, or else what a search finds first. Only titles that share a word are close enough.
            var page = try await ask(["titles": topic.prefix(1).uppercased() + topic.dropFirst()])
            if page == nil { page = try await ask(["titles": topic.capitalized]) }
            if page == nil, let found = try await ask(["generator": "search", "gsrsearch": topic, "gsrlimit": "3"]), Encyclopedia.fits(topic, found.title) { page = found }
            guard let page, let text = page.extract else { return .failed("Wikipedia has nothing short about \u{201C}\(topic)\u{201D}. Try \u{201C}search \(topic)\u{201D}") }
            let tidy = Encyclopedia.tidy(text), model = BarModel.shared
            let first = Encyclopedia.firstSentence(tidy)
            guard model.active else { return .done(first) }
            model.open(.card(Card(title: page.title, text: tidy, rows: [.init(symbol: "text.book.closed", title: "From Wikipedia", detail: "Say \u{201C}search wikipedia for \(page.title)\u{201D} for the rest")])))
            Speaker.shared.say(first)
            return .done("")
        } catch { return .failed("I couldn't reach Wikipedia. Is this Mac online?") }
    }

    nonisolated static func fits(_ topic: String, _ title: String) -> Bool {
        let t = title.lowercased()
        return topic.lowercased().split { !$0.isLetter && !$0.isNumber }.contains { $0.count > 3 && t.contains($0) }
    }
    /// Takes out how it is pronounced, which can't be read aloud.
    nonisolated static func tidy(_ text: String) -> String {
        var t = text.replacingOccurrences(of: #"\s*\((?:[^()]|\([^()]*\))*(?:/|\[|;|listen|pronounced|lit\.)(?:[^()]|\([^()]*\))*\)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s*\(\s*\)"#, with: "", options: .regularExpression)
        return t.replacingOccurrences(of: #"\s*\n+\s*"#, with: "\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    nonisolated static func firstSentence(_ t: String) -> String {
        var first = ""
        t.enumerateSubstrings(in: t.startIndex..., options: .bySentences) { s, _, _, stop in
            first += s ?? ""
            // "Augusta Ada King, Countess of Lovelace, b." isn't the end yet.
            stop = first.count > 40
        }
        return first.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Exchange rates from frankfurter.dev, which collects them from central banks. They change once a day.
@MainActor
enum Money {
    private struct Rate: Decodable { var date: String; var rate: Double }
    private static var known: [String: (rate: Double, date: String, at: Date)] = [:]

    static func convert(_ m: MoneyQuestion) async -> Outcome {
        let to = m.to ?? Locale.current.currency?.identifier ?? "USD", pair = m.from + to
        if m.from == to { return .failed("That is already in \(Currency.name(to))") }
        if known[pair].map({ Date().timeIntervalSince($0.at) > 3600 }) ?? true {
            guard let r: [Rate] = try? await Online.get("api.frankfurter.dev", "/v2/rates", ["base": m.from, "quotes": to]), let f = r.first else { return .failed("The exchange rate isn't available right now") }
            known[pair] = (f.rate, f.date, Date())
        }
        guard let k = known[pair] else { return .failed("The exchange rate isn't available right now") }
        return .done("\(Currency.show(m.amount, m.from)) is \(Currency.show(m.amount * k.rate, to)), at the rate of \(k.date)")
    }
}

/// Answers about the weather, from open-meteo.com.
@MainActor
enum Sky {
    private struct Places: Decodable {
        struct Place: Decodable { var name: String; var country: String?; var latitude: Double; var longitude: Double; var timezone: String? }
        var results: [Place]?
    }
    private struct Forecast: Decodable {
        struct Now: Decodable { var temperature_2m: Double; var apparent_temperature: Double; var weather_code: Int; var relative_humidity_2m: Double?; var wind_speed_10m: Double?; var wind_gusts_10m: Double?; var wind_direction_10m: Double? }
        struct Days: Decodable { var time: [String]; var weather_code: [Int]; var temperature_2m_max: [Double]; var temperature_2m_min: [Double]; var precipitation_probability_max: [Double?]; var sunrise: [String]; var sunset: [String]; var apparent_temperature_max: [Double?]?; var uv_index_max: [Double?]?; var wind_speed_10m_max: [Double?]?; var relative_humidity_2m_mean: [Double?]? }
        var current: Now
        var daily: Days
    }

    private struct Air: Decodable {
        struct Now: Decodable { var us_aqi: Double? }
        var current: Now
    }

    /// The time in a smaller place, by looking up where it is.
    static func clock(_ place: String) async -> Outcome {
        guard let found: Places = try? await Online.get("geocoding-api.open-meteo.com", "/v1/search", ["name": place, "count": "1"]) else { return .failed("I couldn't look up \(place). Is this Mac online?") }
        guard let p = found.results?.first, let z = TimeZone(identifier: p.timezone ?? "") else { return .failed("No place called \(place) was found") }
        return .done(WorldClock.answer(p.name, z))
    }

    private static func weekday(_ s: String) -> Int? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: s).map { Calendar.current.component(.weekday, from: $0) }
    }
    /// "2026-12-26T17:42", the time there, as this Mac writes times.
    private static func hour(_ s: String) -> String? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd'T'HH:mm"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: s)?.formatted(date: .omitted, time: .shortened)
    }

    static func answer(_ asked: WeatherQuestion) async -> Outcome {
        var q = asked
        let model = BarModel.shared, s = model.settings
        let city = q.city ?? (s.homeCity.isEmpty ? s.widgets.first { $0.kind == .weather && !$0.value.isEmpty }?.value : s.homeCity) ?? ""
        guard !city.isEmpty else { return .failed("Which city? Say \u{201C}weather in Paris\u{201D}, or \u{201C}my city is Paris\u{201D} once and I'll remember") }
        do {
            let places: Places = try await Online.get("geocoding-api.open-meteo.com", "/v1/search", ["name": city, "count": "1"])
            guard let p = places.results?.first else { return .failed("No place called \(city) was found") }
            let us = Locale.current.measurementSystem == .us
            let f: Forecast = try await Online.get("api.open-meteo.com", "/v1/forecast", [
                "latitude": "\(p.latitude)", "longitude": "\(p.longitude)", "current": "temperature_2m,apparent_temperature,weather_code,relative_humidity_2m,wind_speed_10m,wind_gusts_10m,wind_direction_10m", "wind_speed_unit": us ? "mph" : "kmh",
                "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,apparent_temperature_max,uv_index_max,wind_speed_10m_max,relative_humidity_2m_mean", "forecast_days": "7", "timezone": "auto", "temperature_unit": us ? "fahrenheit" : "celsius"])
            let d = f.daily
            if let w = q.weekday, let n = d.time.indices.first(where: { weekday(d.time[$0]) == w }) { q.day = n }
            guard d.time.indices.contains(q.day), d.weather_code.count == d.time.count, d.temperature_2m_max.count == d.time.count, d.temperature_2m_min.count == d.time.count, d.precipitation_probability_max.count == d.time.count else { return .failed("The forecast isn't available right now") }
            func deg(_ x: Double) -> String { "\(Int(x.rounded()))\u{00B0}" }
            func words(_ n: Int) -> (String, String) { WeatherCenter.words(d.weather_code[n]) }
            func rain(_ n: Int) -> Int { Int((d.precipitation_probability_max[n] ?? 0).rounded()) }
            let day = q.day == 0 ? "today" : q.day == 1 ? "tomorrow" : q.weekday.map { "on " + Calendar.current.weekdaySymbols[$0 - 1] } ?? "in \(q.day) days"
            let line: String
            switch q.kind {
            case .rain:
                let r = rain(q.day)
                line = "\(r >= 60 ? "Yes, probably" : r >= 30 ? "Maybe" : "Probably not"). The chance of rain in \(p.name) \(day) is \(r)%"
            case .sun:
                guard d.sunrise.indices.contains(q.day), d.sunset.indices.contains(q.day), let up = hour(d.sunrise[q.day]), let down = hour(d.sunset[q.day]) else { return .failed("I can't tell for \(p.name)") }
                line = "In \(p.name) the sun comes up at \(up) and goes down at \(down) \(day)"
            case .wind:
                let unit = us ? "mph" : "km/h", strong = us ? 25.0 : 40
                guard let most = d.wind_speed_10m_max.flatMap({ $0.indices.contains(q.day) ? $0[q.day] : nil }) else { return .failed("I can't tell for \(p.name)") }
                if q.day == 0, let v = f.current.wind_speed_10m {
                    line = "The wind in \(p.name) is \(Int(v.rounded())) \(unit) from the \(WeatherQuestion.from(f.current.wind_direction_10m ?? 0)), with gusts of \(Int((f.current.wind_gusts_10m ?? v).rounded())). It reaches \(Int(most.rounded())) \(unit) today\(most >= strong ? ", which is strong" : "")"
                } else { line = "The wind in \(p.name) reaches \(Int(most.rounded())) \(unit) \(day)\(most >= strong ? ", which is strong" : "")" }
            case .damp:
                let then = d.relative_humidity_2m_mean.flatMap { $0.indices.contains(q.day) ? $0[q.day] : nil }
                guard let v = q.day == 0 ? f.current.relative_humidity_2m : then else { return .failed("I can't tell for \(p.name)") }
                line = "The humidity in \(p.name) \(q.day == 0 ? "is" : "will be about") \(Int(v.rounded()))%\(q.day == 0 ? "" : " " + day)"
            case .uv:
                guard let v = d.uv_index_max.flatMap({ $0.indices.contains(q.day) ? $0[q.day] : nil }) else { return .failed("I can't tell for \(p.name)") }
                line = "The UV index in \(p.name) reaches \(Int(v.rounded())) \(day). That is \(WeatherQuestion.burn(v))"
            case .air:
                guard q.day == 0 else { return .failed("I can only tell how the air is now") }
                let air: Air = try await Online.get("air-quality-api.open-meteo.com", "/v1/air-quality", ["latitude": "\(p.latitude)", "longitude": "\(p.longitude)", "current": "us_aqi"])
                guard let v = air.current.us_aqi else { return .failed("I can't tell for \(p.name)") }
                line = "The air in \(p.name) is \(WeatherQuestion.breath(Int(v.rounded()))), at \(Int(v.rounded())) on the US index"
            case .wear:
                let then = d.apparent_temperature_max.flatMap { $0.indices.contains(q.day) ? $0[q.day] : nil }
                let feels: Double = q.day == 0 ? f.current.apparent_temperature : then ?? d.temperature_2m_max[q.day]
                let gust: Double = d.wind_speed_10m_max.flatMap { $0.indices.contains(q.day) ? $0[q.day] : nil } ?? 0
                line = "It \(q.day == 0 ? "feels like" : "will feel like up to") \(deg(feels)) in \(p.name)\(q.day == 0 ? "" : " " + day). " + WeatherQuestion.clothes(us ? (feels - 32) / 1.8 : feels, rain: rain(q.day), windy: gust >= (us ? 25 : 40))
            case .general where q.day == 0:
                line = "\(deg(f.current.temperature_2m)) in \(p.name), \(WeatherCenter.words(f.current.weather_code).0.lowercased()). It feels like \(deg(f.current.apparent_temperature)). \(deg(d.temperature_2m_min[0])) to \(deg(d.temperature_2m_max[0])) today, with a \(rain(0))% chance of rain"
            case .general:
                line = "\(words(q.day).0) in \(p.name) \(day), \(deg(d.temperature_2m_min[q.day])) to \(deg(d.temperature_2m_max[q.day])), with a \(rain(q.day))% chance of rain"
            }
            // Out of the way, one sentence is enough. In front of you, the week fits too.
            guard model.active, q.kind == .general else { return .done(line) }
            let read = DateFormatter(), write = DateFormatter()
            read.dateFormat = "yyyy-MM-dd"; read.locale = Locale(identifier: "en_US_POSIX"); write.dateFormat = "EEEE"
            let rows = d.time.indices.map { n in
                Card.Row(symbol: words(n).1, title: n == 0 ? "Today" : read.date(from: d.time[n]).map(write.string) ?? d.time[n], detail: "\(deg(d.temperature_2m_min[n])) to \(deg(d.temperature_2m_max[n])), rain \(rain(n))%")
            }
            model.open(.card(Card(title: "\(p.name)\(p.country.map { ", \($0)" } ?? "")", text: line, rows: rows)))
            Speaker.shared.say(line)
            return .done("")
        } catch { return .failed("The weather isn't available right now. Is this Mac online?") }
    }
}

/// Looks for a newer Lily, only when asked to. It never installs anything by itself.
@MainActor
enum Updates {
    private struct Release: Decodable { var tag_name: String; var html_url: String; var body: String? }

    static func check() async -> Outcome {
        guard let r: Release = try? await Online.get("api.github.com", "/repos/AGMakeItHappen/lily/releases/latest", [:]) else { return .failed("I couldn't reach GitHub. Is this Mac online?") }
        let mine = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0", new = r.tag_name.replacingOccurrences(of: "v", with: "")
        guard Version.isNewer(new, than: mine) else { return .done("You have the newest version, \(mine)") }
        guard let page = URL(string: r.html_url), page.host == "github.com" else { return .failed("Version \(new) is out, but its page couldn't be found") }
        return .list("Version \(new) is out, and you have \(mine). Return opens its page", [Suggestion(title: "Get Lily \(new)", detail: page.absoluteString, symbol: "arrow.down.circle.fill", actions: [.openURL(page)], key: "update")])
    }
}

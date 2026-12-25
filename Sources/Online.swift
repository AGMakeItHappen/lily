import Foundation

/// Asks the free services Lily uses. Only what the question needs is sent, such as a city or two currencies.
enum Online {
    static func get<T: Decodable>(_ host: String, _ path: String, _ query: [String: String]) async throws -> T {
        var c = URLComponents()
        c.scheme = "https"; c.host = host; c.path = path
        c.queryItems = query.isEmpty ? nil : query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, answer) = try await URLSession.shared.data(for: URLRequest(url: c.url!, timeoutInterval: 12))
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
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
        struct Place: Decodable { var name: String; var country: String?; var latitude: Double; var longitude: Double }
        var results: [Place]?
    }
    private struct Forecast: Decodable {
        struct Now: Decodable { var temperature_2m: Double; var apparent_temperature: Double; var weather_code: Int }
        struct Days: Decodable { var time: [String]; var weather_code: [Int]; var temperature_2m_max: [Double]; var temperature_2m_min: [Double]; var precipitation_probability_max: [Double?] }
        var current: Now
        var daily: Days
    }

    static func answer(_ q: WeatherQuestion) async -> Outcome {
        let model = BarModel.shared, s = model.settings
        let city = q.city ?? (s.homeCity.isEmpty ? s.widgets.first { $0.kind == .weather && !$0.value.isEmpty }?.value : s.homeCity) ?? ""
        guard !city.isEmpty else { return .failed("Which city? Say \u{201C}weather in Paris\u{201D}, or \u{201C}my city is Paris\u{201D} once and I'll remember") }
        do {
            let places: Places = try await Online.get("geocoding-api.open-meteo.com", "/v1/search", ["name": city, "count": "1"])
            guard let p = places.results?.first else { return .failed("No place called \(city) was found") }
            let us = Locale.current.measurementSystem == .us
            let f: Forecast = try await Online.get("api.open-meteo.com", "/v1/forecast", [
                "latitude": "\(p.latitude)", "longitude": "\(p.longitude)", "current": "temperature_2m,apparent_temperature,weather_code",
                "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max", "forecast_days": "7", "timezone": "auto", "temperature_unit": us ? "fahrenheit" : "celsius"])
            let d = f.daily
            guard d.time.indices.contains(q.day), d.weather_code.count == d.time.count, d.temperature_2m_max.count == d.time.count, d.temperature_2m_min.count == d.time.count, d.precipitation_probability_max.count == d.time.count else { return .failed("The forecast isn't available right now") }
            func deg(_ x: Double) -> String { "\(Int(x.rounded()))\u{00B0}" }
            func words(_ n: Int) -> (String, String) { WeatherCenter.words(d.weather_code[n]) }
            func rain(_ n: Int) -> Int { Int((d.precipitation_probability_max[n] ?? 0).rounded()) }
            let day = q.day == 0 ? "today" : q.day == 1 ? "tomorrow" : "that day"
            let line: String
            switch q.kind {
            case .rain:
                let r = rain(q.day)
                line = "\(r >= 60 ? "Yes, probably" : r >= 30 ? "Maybe" : "Probably not"). The chance of rain in \(p.name) \(day) is \(r)%"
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

import AppKit
import SwiftUI

// The panels down the sides of the interface.

struct WidgetColumn: View {
    @ObservedObject var model: BarModel
    let right: Bool

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 16) {
                ForEach(model.settings.widgets.filter { $0.right == right }) { WidgetView(model: model, item: $0) }
            }
            .padding(6) // Room for the glow of the corners.
        }
        .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).padding(-6)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct WidgetView: View {
    @ObservedObject var model: BarModel
    let item: WidgetItem

    var body: some View {
        switch item.kind {
        case .clock: ClockPanel(model: model)
        case .stats: StatsPanel(model: model)
        case .apps: OpenAppsPanel(model: model)
        case .actions: ActionsPanel(model: model)
        case .commands: CommandsPanel(model: model)
        case .calendar: CalendarPanel(model: model, events: .shared)
        case .screenshots: ScreenshotsPanel(model: model, shelf: .shared)
        case .notes: NotesPanel(model: model, item: item)
        case .timer: TimerPanel(model: model)
        case .links: LinksPanel(model: model)
        case .calculator: CalculatorPanel(model: model)
        case .weather: WeatherPanel(model: model, item: item, weather: .shared)
        case .spotify: SpotifyWidget(model: model, item: item, center: .shared)
        case .custom: ScriptPanel(model: model, item: item, scripts: .shared)
        }
    }
}

/// Opens under the command bar to add and remove widgets.
struct WidgetChooser: View {
    @ObservedObject var model: BarModel

    var body: some View {
        HUDPanel(model: model, title: "Add a widget", opacity: 0.88) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8)], spacing: 4) {
                ForEach(WidgetKind.allCases, id: \.self) { kind in
                    let here = model.settings.widgets.contains { $0.kind == kind }
                    Button { model.toggleWidget(kind) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: kind.symbol).font(.system(size: 15)).frame(width: 24).foregroundStyle(model.theme.accentTextColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(kind.label).font(.system(size: 13, weight: .medium))
                                Text(kind.about).font(.system(size: 11)).opacity(0.8)
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: here && !kind.canRepeat ? "checkmark.circle.fill" : "plus.circle").foregroundStyle(model.theme.accentTextColor)
                        }
                        .padding(.vertical, 7).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(here && !kind.canRepeat ? "Remove \(kind.label)" : "Add \(kind.label)")
                }
            }
            HStack {
                Button("Arrange widgets") { model.choosingWidgets = false; SettingsWindow.show(tab: 4) }
                Spacer()
                Button("Done") { model.choosingWidgets = false }
            }
            .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(model.theme.accentTextColor)
        }
        .frame(maxWidth: 720)
    }
}


struct HUDPanel<Content: View>: View {
    @ObservedObject var model: BarModel
    let title: String?
    var opacity: Double?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(model.theme.accentTextColor) }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .hud(model.theme, opacity: opacity ?? model.settings.panelOpacity)
    }
}

struct ClockPanel: View {
    @ObservedObject var model: BarModel

    var body: some View {
        HUDPanel(model: model, title: nil) {
            TimelineView(.everyMinute) { now in
                VStack(alignment: .leading, spacing: 2) {
                    Text(now.date.formatted(date: .omitted, time: .shortened)).font(.system(size: 40, weight: .thin)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(now.date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 13)).opacity(0.85)
                }
            }
        }
    }
}

struct StatsPanel: View {
    @ObservedObject var model: BarModel

    var body: some View {
        HUDPanel(model: model, title: "This Mac") {
            HStack {
                gauge("Processor", model.stats.cpu)
                Spacer(minLength: 4)
                gauge("Memory", model.stats.memory)
                if let b = model.stats.battery {
                    Spacer(minLength: 4)
                    gauge("Battery", b)
                }
            }
        }
    }

    private func gauge(_ name: String, _ value: Double) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(model.theme.accentColor.opacity(0.2), lineWidth: 4)
                Circle().trim(from: 0, to: min(max(value, 0), 1)).stroke(model.theme.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int((value * 100).rounded()))").font(.system(size: 15, weight: .medium)).monospacedDigit()
            }
            .frame(width: 50, height: 50)
            Text(name).font(.system(size: 11)).opacity(0.85).lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(name) \(Int((value * 100).rounded())) percent")
    }
}

struct OpenAppsPanel: View {
    @ObservedObject var model: BarModel

    var body: some View {
        HUDPanel(model: model, title: "Open now") {
            let running = model.interpreter.running
            if running.isEmpty { Text("No apps are open").font(.system(size: 13)).opacity(0.8) }
            VStack(spacing: 4) {
                ForEach(running.prefix(8), id: \.self) { app in
                    HStack(spacing: 8) {
                        Button { model.run(model.interpreter.describe([.openApp(app)])) } label: {
                            HStack(spacing: 8) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 22, height: 22)
                                Text(app.name).font(.system(size: 13)).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        Button { model.runHere(.closeApp(app)) } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).opacity(0.75)
                                .frame(width: 24, height: 24).contentShape(Rectangle())
                        }
                        .help("Close \(app.name)").accessibilityLabel("Close \(app.name)")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct ActionsPanel: View {
    @ObservedObject var model: BarModel

    var body: some View {
        HUDPanel(model: model, title: "Set up") {
            VStack(spacing: 4) {
                action("Custom clicks", "cursorarrow.click.2") { ClickPicker.show() }
                action("New command", "plus") { SettingsWindow.show(addingCommand: true) }
                action("Customize", "paintpalette") { SettingsWindow.show(tab: 2) }
            }
        }
    }

    private func action(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 22).foregroundStyle(model.theme.accentTextColor)
                Text(title).font(.system(size: 14))
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct CommandsPanel: View {
    @ObservedObject var model: BarModel

    var body: some View {
        HUDPanel(model: model, title: "Your commands") {
            let commands = model.interpreter.commands
            if commands.isEmpty { Text("Press New command to add one").font(.system(size: 13)).opacity(0.8) }
            VStack(spacing: 6) {
                ForEach(commands.prefix(7)) { c in
                    Button { model.run(model.interpreter.describe(c)) } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.command.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Text(c.command.phrases.first ?? "").font(.system(size: 11)).lineLimit(1).opacity(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 2).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct NotesPanel: View {
    @ObservedObject var model: BarModel
    let item: WidgetItem

    var body: some View {
        HUDPanel(model: model, title: "Notes") {
            TextEditor(text: Binding(get: { item.value }, set: { model.setWidgetValue(item.id, $0) }))
                .font(.system(size: 13)).scrollContentBackground(.hidden).frame(height: 120).padding(.leading, -5)
                .overlay(alignment: .topLeading) {
                    if item.value.isEmpty { Text("Write something").font(.system(size: 13)).opacity(0.65).allowsHitTesting(false) }
                }
        }
    }
}

struct TimerPanel: View {
    @ObservedObject var model: BarModel
    @ObservedObject var timers = Timers.shared

    var body: some View {
        HUDPanel(model: model, title: "Timers") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(timers.items.prefix(4)) { t in
                    HStack {
                        TimelineView(.periodic(from: .now, by: 1)) { now in
                            Text(Interpreter.clock(t.left(now.date))).font(.system(size: timers.items.count == 1 ? 30 : 20, weight: .thin)).monospacedDigit()
                        }
                        Text(t.paused != nil ? "Paused" : t.name).lineLimit(1).opacity(0.8)
                        Spacer()
                        Button("Stop") { timers.stop(t.id) }.accessibilityLabel("Stop the \(t.title)")
                    }
                }
                if timers.items.count > 4 { Text("and \(timers.items.count - 4) more").opacity(0.8) }
                if timers.items.isEmpty {
                    HStack {
                        ForEach([1, 5, 10, 25], id: \.self) { m in
                            Button("\(m) min") { timers.start(Double(m) * 60, name: "") }
                            if m != 25 { Spacer(minLength: 2) }
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain).font(.system(size: 13, weight: .medium))
    }
}

struct LinksPanel: View {
    @ObservedObject var model: BarModel

    var body: some View {
        HUDPanel(model: model, title: "Quick links") {
            let links = model.settings.websites.sorted { $0.key < $1.key }.prefix(12)
            if links.isEmpty { Text("Add websites in Customize").font(.system(size: 13)).opacity(0.8) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(links, id: \.key) { name, address in
                    Button { if let u = URL(string: address) { model.run(model.interpreter.describe([.openURL(u)])) } } label: {
                        Text(name.capitalized).font(.system(size: 13)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(address)
                }
            }
        }
    }
}

struct CalculatorPanel: View {
    @ObservedObject var model: BarModel

    var body: some View {
        HUDPanel(model: model, title: "Calculator") {
            TextField("", text: $model.sum, prompt: Text("12 * (3 + 4)").foregroundStyle(model.theme.textColor.opacity(0.6)))
                .textFieldStyle(.plain).font(.system(size: 15)).monospacedDigit()
                .onSubmit { if let v = Calculator.result(model.sum) { model.sum = Calculator.show(v) } }
            Text(Calculator.result(model.sum).map { "= " + Calculator.show($0) } ?? " ").font(.system(size: 20, weight: .light)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5).textSelection(.enabled)
        }
    }
}

// MARK: - Weather

/// Asks Open-Meteo, a free service without accounts, about the city that was typed. It is only contacted while a weather
/// widget with a city is showing.
@MainActor
final class WeatherCenter: ObservableObject {
    static let shared = WeatherCenter()
    struct Report { var place: String; var degrees: Double; var unit: String; var high: Double; var low: Double; var code: Int; var at: Date }
    @Published private(set) var reports: [String: Report] = [:]
    @Published private(set) var problems: [String: String] = [:]
    /// What is being typed, by widget.
    @Published var drafts: [String: String] = [:]
    private var asking: Set<String> = []

    private struct Places: Decodable {
        struct Place: Decodable { var name: String; var latitude: Double; var longitude: Double }
        var results: [Place]?
    }
    private struct Forecast: Decodable {
        struct Now: Decodable { var temperature_2m: Double; var weather_code: Int }
        struct Days: Decodable { var temperature_2m_max: [Double]; var temperature_2m_min: [Double] }
        var current: Now
        var daily: Days
    }

    func update(_ city: String) async {
        if let r = reports[city], Date().timeIntervalSince(r.at) < 900 { return }
        guard !city.isEmpty, asking.insert(city).inserted else { return }
        defer { asking.remove(city) }
        do {
            func get<T: Decodable>(_ host: String, _ path: String, _ query: [String: String]) async throws -> T {
                var c = URLComponents()
                c.scheme = "https"; c.host = host; c.path = path
                c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
                let (data, _) = try await URLSession.shared.data(for: URLRequest(url: c.url!, timeoutInterval: 15))
                return try JSONDecoder().decode(T.self, from: data)
            }
            let places: Places = try await get("geocoding-api.open-meteo.com", "/v1/search", ["name": city, "count": "1"])
            guard let p = places.results?.first else { problems[city] = "No place called \(city) was found"; return }
            let warm = Locale.current.measurementSystem == .us
            let f: Forecast = try await get("api.open-meteo.com", "/v1/forecast", [
                "latitude": "\(p.latitude)", "longitude": "\(p.longitude)", "current": "temperature_2m,weather_code",
                "daily": "temperature_2m_max,temperature_2m_min", "forecast_days": "1", "timezone": "auto",
                "temperature_unit": warm ? "fahrenheit" : "celsius"])
            problems[city] = nil
            reports[city] = Report(place: p.name, degrees: f.current.temperature_2m, unit: warm ? "F" : "C", high: f.daily.temperature_2m_max.first ?? 0,
                                   low: f.daily.temperature_2m_min.first ?? 0, code: f.current.weather_code, at: Date())
        } catch { if reports[city] == nil { problems[city] = "The weather isn't available right now" } }
    }

    static func words(_ code: Int) -> (String, String) {
        switch code {
        case 0: return ("Clear", "sun.max")
        case 1, 2: return ("Partly cloudy", "cloud.sun")
        case 3: return ("Cloudy", "cloud")
        case 45, 48: return ("Fog", "cloud.fog")
        case 51...57: return ("Drizzle", "cloud.drizzle")
        case 61...67, 80...82: return ("Rain", "cloud.rain")
        case 71...77, 85, 86: return ("Snow", "cloud.snow")
        case 95...99: return ("Thunderstorm", "cloud.bolt.rain")
        default: return ("", "cloud")
        }
    }
}

struct WeatherPanel: View {
    @ObservedObject var model: BarModel
    let item: WidgetItem
    @ObservedObject var weather: WeatherCenter

    var body: some View {
        HUDPanel(model: model, title: "Weather") {
            if item.value.isEmpty {
                TextField("", text: Binding(get: { weather.drafts[item.id] ?? "" }, set: { weather.drafts[item.id] = $0 }),
                          prompt: Text("Type a city, then Return").foregroundStyle(model.theme.textColor.opacity(0.6)))
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .onSubmit { model.setWidgetValue(item.id, (weather.drafts[item.id] ?? "").trimmingCharacters(in: .whitespaces)) }
            } else if let r = weather.reports[item.value] {
                let (words, symbol) = WeatherCenter.words(r.code)
                HStack(spacing: 12) {
                    Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(model.theme.accentTextColor)
                    Text("\(Int(r.degrees.rounded()))\u{00B0}\(r.unit)").font(.system(size: 30, weight: .thin)).monospacedDigit()
                    Spacer(minLength: 0)
                    change
                }
                Text("\(r.place). \(words)\(words.isEmpty ? "" : ", ")\(Int(r.low.rounded()))\u{00B0} to \(Int(r.high.rounded()))\u{00B0} today").font(.system(size: 12)).opacity(0.85)
            } else {
                HStack {
                    Text(weather.problems[item.value] ?? "Checking \(item.value)\u{2026}").font(.system(size: 13)).opacity(0.85)
                    Spacer(minLength: 0)
                    change
                }
            }
        }
        .task(id: item.value) {
            while !Task.isCancelled, !item.value.isEmpty {
                await weather.update(item.value)
                try? await Task.sleep(nanoseconds: 900_000_000_000)
            }
        }
    }

    private var change: some View {
        Button { model.setWidgetValue(item.id, "") } label: { Image(systemName: "pencil").frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).help("Change the city").accessibilityLabel("Change the city")
    }
}

// MARK: - Your own widget

@MainActor
final class ScriptCenter: ObservableObject {
    static let shared = ScriptCenter()
    @Published fileprivate(set) var output: [String: String] = [:]

    fileprivate func refresh(_ item: WidgetItem) async {
        let (code, text) = await Runner.process("/bin/zsh", ["-lc", item.value], limit: 60)
        let short = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1200))
        output[item.id] = code == 0 ? short : short.isEmpty ? "The script failed (code \(code))" : short
    }
}

struct ScriptPanel: View {
    @ObservedObject var model: BarModel
    let item: WidgetItem
    @ObservedObject var scripts: ScriptCenter

    var body: some View {
        HUDPanel(model: model, title: item.title.isEmpty ? "Your own widget" : item.title) {
            if item.value.isEmpty {
                Button("Set it up in Customize") { SettingsWindow.show(tab: 4) }.buttonStyle(.plain).font(.system(size: 13))
            } else if !ScriptApproval.isApproved(item.value) {
                Button("Allow its script to run") { if ScriptApproval.check(item.value) { model.objectWillChange.send() } }.buttonStyle(.plain).font(.system(size: 13))
            } else {
                Text(scripts.output[item.id] ?? "Running\u{2026}").font(.system(size: 13)).lineLimit(12).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task(id: "\(item.value)|\(item.interval)|\(ScriptApproval.isApproved(item.value))") {
            while !Task.isCancelled, !item.value.isEmpty, ScriptApproval.isApproved(item.value) {
                await scripts.refresh(item)
                try? await Task.sleep(nanoseconds: UInt64(max(item.interval, 5) * 1_000_000_000))
            }
        }
    }
}

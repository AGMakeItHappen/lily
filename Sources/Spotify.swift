import AppKit
import SwiftUI
import WebKit

/// Spotify's own pages, as Spotify serves them. Nothing loads until the widget or the panel is showing.
///
/// The player page is opened by itself rather than in a frame: inside a frame WebKit keeps Spotify's own
/// memory from it. Signing in happens in the browser, and full songs play there or in the Spotify app.
@MainActor
final class SpotifyCenter: ObservableObject {
    static let shared = SpotifyCenter()
    enum Place { case widget, panel }
    @Published var draft = ""
    @Published var note = ""
    private var views: [Place: WKWebView] = [:]
    private var addresses: [Place: URL] = [:]
    private let guide = WebPane.Coordinator(ownHosts: ["spotify.com"], signIn: "spotify", onAddress: { _ in })

    func isLoaded(_ place: Place) -> Bool { views[place] != nil }
    /// Replaced in tests.
    static var find: () -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: SpotifyApp.id) }
    static var app: URL? { find() }

    func view(_ place: Place, _ url: URL) -> WKWebView {
        let v = views[place] ?? {
            // The shared store lets the panel and the widget remember the same things.
            let v = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
            v.uiDelegate = guide
            v.navigationDelegate = guide
            views[place] = v
            return v
        }()
        if addresses[place] != url { addresses[place] = url; if place == .panel || views[.panel] == nil { guide.requested = Spotify.isPlayer(url) ? Spotify.page(url.absoluteString) ?? url : url }; v.load(URLRequest(url: url)) }
        return v
    }

    func free(_ place: Place) {
        guard let v = views.removeValue(forKey: place) else { return }
        addresses[place] = nil
        v.stopLoading()
        // Drops the page at once, even where macOS holds on to the empty view a little longer.
        v.loadHTMLString("", baseURL: nil)
        v.removeFromSuperview()
    }

    /// Put away, music goes on, and a player that isn't playing is freed.
    func interfaceHidden() {
        for (place, v) in views {
            v.requestMediaPlaybackState { [weak self] state in
                MainActor.assumeIsolated {
                    guard let self, state != .playing, !BarModel.shared.active else { return }
                    self.free(place)
                }
            }
        }
    }
}

/// Talks to the Spotify app, which did its own signing in. Only the widget being visible keeps this going.
@MainActor
final class SpotifyApp: ObservableObject {
    static let shared = SpotifyApp()
    nonisolated static let id = "com.spotify.client"
    enum State: Equatable { case closed, needsPermission, refused, idle, playing(NowPlaying) }
    @Published var state = State.closed
    @Published var art: NSImage?
    private var artAddress = ""
    private var listener: NSObjectProtocol?

    static var isOpen: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }

    /// Asks macOS whether Lily may control Spotify. Only `ask` can bring up its question, which waits for an answer.
    private static func permission(ask: Bool) async -> OSStatus {
        await Task.detached {
            guard let target = NSAppleEventDescriptor(bundleIdentifier: id).aeDesc else { return OSStatus(procNotFound) }
            return AEDeterminePermissionToAutomateTarget(target, typeWildCard, typeWildCard, ask)
        }.value
    }

    /// Never starts Spotify by itself.
    private static func tell(_ words: String) -> NSAppleEventDescriptor? {
        guard isOpen else { return nil }
        var problem: NSDictionary?
        let answer = NSAppleScript(source: script(words))?.executeAndReturnError(&problem)
        return problem == nil ? answer : nil
    }
    static func script(_ words: String) -> String { "with timeout of 3 seconds\ntell application id \"\(id)\"\n\(words)\nend tell\nend timeout" }
    static let question = """
    if player state is stopped then return {}
    set t to current track
    return {(player state is playing), name of t, artist of t, duration of t, player position, id of t, artwork url of t}
    """

    func refresh() async {
        guard SpotifyApp.isOpen else { state = .closed; return }
        switch await SpotifyApp.permission(ask: false) {
        case noErr: break
        case OSStatus(errAEEventNotPermitted): state = .refused; return
        case OSStatus(procNotFound): state = .closed; return
        default: state = .needsPermission; return
        }
        guard let r = SpotifyApp.tell(SpotifyApp.question), r.numberOfItems >= 7 else { state = SpotifyApp.isOpen ? .idle : .closed; return }
        func text(_ n: Int) -> String { r.atIndex(n)?.stringValue ?? "" }
        state = .playing(NowPlaying(playing: r.atIndex(1)?.booleanValue ?? false, title: text(2), artist: text(3), length: (r.atIndex(4)?.doubleValue ?? 0) / 1000, position: r.atIndex(5)?.doubleValue ?? 0, at: Date(), track: text(6)))
        await picture(text(7))
    }

    private func picture(_ address: String) async {
        guard address != artAddress else { return }
        artAddress = address
        art = nil
        guard let u = URL(string: address), u.scheme == "https", u.host?.hasSuffix(".scdn.co") == true || u.host?.hasSuffix(".spotifycdn.com") == true,
              let (data, _) = try? await URLSession.shared.data(from: u), artAddress == address else { return }
        art = NSImage(data: data)
    }

    /// Spotify says when something changes, so it only has to be asked now and then.
    func follow() async {
        listener = DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] note in
            let now = NowPlaying(note.userInfo ?? [:])
            MainActor.assumeIsolated {
                guard let self, self.state != .needsPermission, self.state != .refused else { return }
                if let now, case .playing(let old) = self.state, old.track == now.track { self.state = .playing(now) } else { Task { await self.refresh() } }
            }
        }
        while !Task.isCancelled {
            if BarModel.shared.visible { await refresh() }
            try? await Task.sleep(nanoseconds: 15_000_000_000)
        }
        if let listener { DistributedNotificationCenter.default().removeObserver(listener) }
        listener = nil
    }

    func connect() async { _ = await SpotifyApp.permission(ask: true); await refresh() }

    func control(_ key: MediaKey) async -> Outcome {
        guard SpotifyCenter.app != nil else { return .failed("The Spotify app isn't installed") }
        guard SpotifyApp.isOpen else { return .failed("The Spotify app isn't open. Type \u{201C}open Spotify\u{201D} first") }
        guard await SpotifyApp.permission(ask: true) == noErr else { return .failed("Allow Lily to control Spotify in System Settings > Privacy & Security > Automation") }
        guard SpotifyApp.tell(key == .next ? "next track" : key == .previous ? "previous track" : "playpause") != nil else { return .failed("Spotify didn't answer") }
        await refresh()
        return .done("")
    }
}

struct SpotifyPlayer: View {
    @ObservedObject var model: BarModel
    @ObservedObject var player: SpotifyApp
    let link: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch player.state {
            case .playing(let now): playing(now)
            case .idle: line("Nothing is playing")
            case .closed: line("Spotify is closed")
            case .needsPermission:
                line("Lily can show and control what plays.")
                Button("Connect to Spotify") { Task { await player.connect() } }.buttonStyle(ThemedButton(main: true))
            case .refused: line("Allow Lily to control Spotify in System Settings > Privacy & Security > Automation")
            }
            HStack(spacing: 14) {
                Button(player.state == .closed ? "Open Spotify" : "Show Spotify") { if let a = SpotifyCenter.app { NSWorkspace.shared.openApplication(at: a, configuration: NSWorkspace.OpenConfiguration()) } }
                if let u = Spotify.appLink(link) { Button("My link") { NSWorkspace.shared.open(u) }.help("Opens the link you saved here, in Spotify") }
            }
            .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(model.theme.accentTextColor)
        }
        .environment(\.look, Look(model.settings))
        .task { await player.follow() }
    }

    private func line(_ t: String) -> some View { Text(t).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true) }

    private func playing(_ now: NowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    model.theme.accentColor.opacity(0.2)
                    if let art = player.art { Image(nsImage: art).resizable().scaledToFill() } else { Image(systemName: "music.note").font(.system(size: 20)).foregroundStyle(model.theme.accentTextColor) }
                }
                .frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(now.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    Text(now.artist).font(.system(size: 12)).opacity(0.85).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            TimelineView(.periodic(from: .now, by: now.playing && model.visible ? 1 : 3600)) { time in
                let at = now.position(on: time.date)
                VStack(spacing: 4) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(model.theme.textColor.opacity(0.2))
                            Capsule().fill(model.theme.accentColor).frame(width: g.size.width * (now.length > 0 ? at / now.length : 0))
                        }
                    }
                    .frame(height: 4)
                    HStack { Text(Interpreter.clock(at)); Spacer(); Text(Interpreter.clock(now.length)) }.font(.system(size: 11)).monospacedDigit().opacity(0.8)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(Interpreter.clock(at)) of \(Interpreter.clock(now.length))")
            }
            HStack(spacing: 22) {
                Spacer()
                key("backward.fill", "Previous", 15, .previous)
                key(now.playing ? "pause.fill" : "play.fill", now.playing ? "Pause" : "Play", 22, .playPause)
                key("forward.fill", "Next", 15, .next)
                Spacer()
            }
        }
    }

    private func key(_ symbol: String, _ name: String, _ size: Double, _ key: MediaKey) -> some View {
        Button { Task { if case .failed(let why) = await player.control(key) { model.show(why, error: true) } } } label: { Image(systemName: symbol).font(.system(size: size)).frame(width: 34, height: 34).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(model.theme.accentTextColor).help(name).accessibilityLabel(name)
    }
}

/// Holds a player that outlives the view around it.
struct SpotifyPane: NSViewRepresentable {
    let place: SpotifyCenter.Place
    let url: URL
    func makeNSView(context: Context) -> NSView {
        let box = Box()
        show(in: box)
        return box
    }
    /// SwiftUI also calls this while taking the view away, when a player that was just freed must not come back.
    func updateNSView(_ box: NSView, context: Context) { if SpotifyCenter.shared.isLoaded(place) { show(in: box) } }

    /// Spotify's player needs 300 points across, so a narrower widget zooms it out, as a browser would.
    private final class Box: NSView {
        override func layout() {
            super.layout()
            for case let v as WKWebView in subviews where bounds.width > 0 {
                let zoom = min(1, bounds.width / 300)
                if abs(v.pageZoom - zoom) > 0.005 { v.pageZoom = zoom }
            }
        }
    }

    private func show(in box: NSView) {
        let v = SpotifyCenter.shared.view(place, url)
        guard v.superview !== box else { return }
        v.frame = box.bounds
        v.autoresizingMask = [.width, .height]
        box.addSubview(v)
        box.needsLayout = true
    }
}

struct SpotifyWidget: View {
    @ObservedObject var model: BarModel
    let item: WidgetItem
    @ObservedObject var center: SpotifyCenter

    var body: some View {
        HUDPanel(model: model, title: "Spotify") {
            if SpotifyCenter.app != nil {
                SpotifyPlayer(model: model, player: .shared, link: item.value)
            } else if let url = Spotify.embed(item.value) {
                SpotifyPane(place: .widget, url: url).aspectRatio(300 / 155, contentMode: .fit).frame(maxHeight: 155).clipShape(RoundedRectangle(cornerRadius: 12))
                HStack(spacing: 14) {
                    Button("Search") { model.open(.spotify("")) }.help("Find music")
                    Button("Get Spotify") { NSWorkspace.shared.open(URL(string: "https://www.spotify.com/download")!) }.help("Opens Spotify's download page in your browser")
                    if let u = Spotify.page(item.value) { Button("Open in browser") { NSWorkspace.shared.open(u) }.help("Sign in and play full songs there") }
                    Spacer(minLength: 0)
                    Button { center.free(.widget); center.draft = ""; model.setWidgetValue(item.id, "") } label: { Image(systemName: "pencil").frame(width: 24, height: 24).contentShape(Rectangle()) }
                        .help("Choose something else").accessibilityLabel("Choose something else")
                }
                .buttonStyle(.plain).font(.system(size: 13))
            } else {
                TextField("", text: $center.draft, prompt: Text("Paste a Spotify link, then Return").foregroundStyle(model.theme.textColor.opacity(0.6)))
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .onSubmit {
                        if Spotify.embed(center.draft) != nil { center.note = ""; model.setWidgetValue(item.id, center.draft.trimmingCharacters(in: .whitespacesAndNewlines)) }
                        else { center.note = "That isn't a link to a song, album, playlist, artist or podcast" }
                    }
                Text(center.note.isEmpty ? "In Spotify, choose Share > Copy link" : center.note).font(.system(size: 11)).foregroundStyle(center.note.isEmpty ? model.theme.quietColor : model.theme.errorColor)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Find something to play") { model.open(.spotify("")) }.buttonStyle(.plain).font(.system(size: 13))
            }
        }
    }
}

struct SpotifyPanel: View {
    @ObservedObject var model: BarModel
    let query: String

    var body: some View {
        if let url = Spotify.search(query) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Text(query.isEmpty ? "Spotify" : "\(query) on Spotify").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Button("Open in browser") { NSWorkspace.shared.open(url) }.help("Sign in and play full songs in your browser")
                    Button("Get Spotify") { NSWorkspace.shared.open(URL(string: "https://www.spotify.com/download")!) }
                    Button { model.closePanel() } label: { Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle()) }
                        .help("Close and stop playing").accessibilityLabel("Close Spotify")
                }
                .buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 10)
                SpotifyPane(place: .panel, url: url).overlay(alignment: .top) { SignInBanner(notes: .shared, model: model, panel: "spotify") }.padding(.horizontal, 2).padding(.bottom, 2)
            }
            .hud(model.theme, opacity: 0.9)
        }
    }
}

import AppKit
import SwiftUI

/// Shown once, before anything listens, opens at login or takes a keyboard shortcut. Everything in it starts switched off.
@MainActor
enum WelcomeWindow {
    private static var window: NSWindow?
    private static let closer = Closer()
    static var isOpen: Bool { window?.isVisible ?? false }

    private final class Closer: NSObject, NSWindowDelegate {
        // Closing it is an answer too: everything stays off, and it doesn't come back.
        func windowWillClose(_ notification: Notification) {
            WelcomeWindow.window = nil
            if !BarModel.shared.settings.welcomed { BarModel.shared.change { $0.welcomed = true } }
            BarModel.shared.reveal()
        }
    }

    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Welcome to Lily"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: WelcomeView(model: .shared, finish: { w.performClose(nil) }))
            w.delegate = closer
            Look(BarModel.shared.settings).dress(w)
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct WelcomeView: View {
    @ObservedObject var model: BarModel
    let finish: () -> Void
    @ObservedObject private var choices = Choices.shared

    /// SwiftUI's @State only builds with the full Xcode, so the answers live here.
    @MainActor
    final class Choices: ObservableObject {
        static let shared = Choices()
        @Published var voice = false
        @Published var login = false
        @Published var hotkey = ""
        @Published var problem = ""
    }

    private var look: Look { Look(model.settings) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                FlowerPicture(flower: look.flower, theme: look.theme, pixels: 256).frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hello, I'm Lily").font(look.font(24, .light))
                    Text("Type or say what you want done. Nothing is switched on until you choose it here, and all of it can be changed later in Settings.")
                        .foregroundStyle(look.theme.quietColor).fixedSize(horizontal: false, vertical: true)
                }
            }
            choice("Listen for \u{201C}Lily\u{201D}", "Say \u{201C}Lily, open Safari\u{201D} at any time. Your Mac turns speech into text by itself while it waits for the name. macOS will ask for the microphone and speech recognition, and shows its orange dot.", $choices.voice)
            choice("Open when I log in", "Lily is ready as soon as your Mac is.", $choices.login)
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Keyboard shortcut").font(look.font(14, .semibold))
                    Text("Shows and hides Lily from any app").font(look.font(12)).foregroundStyle(look.theme.quietColor)
                }
                Spacer()
                ThemedPicker(title: "Keyboard shortcut", options: Hotkey.choices.map { ($0.id, $0.label) }, selection: $choices.hotkey, width: 210)
            }
            .padding(14).background(look.shape.fill(look.theme.fieldColor.opacity(0.6)))
            Text("Without a shortcut, open Lily from the Dock or the flower in the menu bar.").font(look.font(12)).foregroundStyle(look.theme.quietColor)
            if !choices.problem.isEmpty { Text(choices.problem).foregroundStyle(look.theme.errorColor).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
            HStack {
                Text("Not sure what to say? Try \u{201C}start the lesson\u{201D}.").foregroundStyle(look.theme.quietColor)
                Spacer()
                Button("Start") { start() }.buttonStyle(ThemedButton(main: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 560, height: 560, alignment: .topLeading).background(look.theme.surfaceColor).themed(look)
    }

    private func choice(_ title: String, _ about: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(look.font(14, .semibold))
                Text(about).font(look.font(12)).foregroundStyle(look.theme.quietColor).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14).background(look.shape.fill(look.theme.fieldColor.opacity(0.6)))
    }

    private func start() {
        let c = choices
        if c.login, let why = LoginItem.set(true) { c.problem = why; c.login = false; return }
        if !Hotkey.shared.register(c.hotkey, f4: false, talk: false) { c.problem = "Another app already uses \(Hotkey.label(c.hotkey)). Pick a different one."; return }
        model.change { $0.hotkey = c.hotkey; $0.micOn = c.voice; $0.listensForName = c.voice; $0.welcomed = true }
        finish()
    }
}

import AppKit
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--check") { SelfCheck.run() }
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}

/// "Lily --check" draws every window in memory and quits. It shows nothing, listens to nothing and tells whether this Mac can run it.
@MainActor
enum SelfCheck {
    static func run() -> Never {
        NSApp.setActivationPolicy(.prohibited)
        let model = BarModel.shared, state = SettingsState()
        state.load()
        func draw<V: View>(_ name: String, _ view: V) {
            let host = NSHostingView(rootView: view.frame(width: 1200, height: 800))
            host.sizingOptions = []
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("Couldn't draw \(name)"); exit(1) }
            host.cacheDisplay(in: host.bounds, to: rep)
            print("Drew \(name)")
        }
        model.active = true
        model.text = "open safari"
        guard !model.suggestions.isEmpty else { print("Understood nothing"); exit(1) }
        draw("the interface", InterfaceView(model: model))
        // How long this Mac thinks about a sentence of the usual kind, and about the longest list there is.
        for words in ["open safari and turn it up", "open a, b, c, d, e, f, g, h, i, j, k, l"] {
            _ = model.interpreter.suggestions("mute")
            let began = Date()
            _ = model.interpreter.suggestions(words)
            print(String(format: "Understood %d words in %.3f seconds", words.split(separator: " ").count, Date().timeIntervalSince(began)))
        }
        for tab in 0..<8 { state.tab = tab; draw("settings \(tab + 1)", SettingsView(state: state)) }
        draw("the welcome window", WelcomeView(model: model, finish: {}))
        let v = ProcessInfo.processInfo.operatingSystemVersion
        print("Lily works on macOS \(v.majorVersion).\(v.minorVersion)")
        exit(0)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var panel: BarPanel!
    private var statusItem: NSStatusItem!
    private let listenItem = NSMenuItem(title: "", action: #selector(toggleName), keyEquivalent: "")
    private let micItem = NSMenuItem(title: "Microphone", action: #selector(toggleMic), keyEquivalent: "")
    private let pinItem = NSMenuItem(title: "Pin the Interface", action: #selector(togglePin), keyEquivalent: "")
    /// At startup other apps are opening and taking focus, so the bar stays until it has been used.
    private var staysOpen = true
    private var screenOff = false, locked = false
    private var talkDown: Date?
    /// The app to go back to when the interface is put away.
    private var previousApp: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let login = Scheduler.openedAtLogin()
        LastApp.shared.start()
        NSApp.mainMenu = makeMenu()
        panel = BarPanel()
        panel.delegate = self
        panel.onRestingClick = { [weak self] in self?.showBar() }
        BarModel.shared.hide = { [weak self] in self?.hideBar() }
        BarModel.shared.settingsChanged = { [weak self] in self?.rest(); self?.panel.updateClickThrough() }
        BarModel.shared.panelsMoved = { [weak self] in self?.panel.updateClickThrough() }
        // Watching the pointer needs no permission. It decides whether a pinned interface or the app behind gets the clicks.
        _ = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseUp]) { [weak self] _ in
            MainActor.assumeIsolated { self?.panel.updateClickThrough() }
        }
        _ = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.panel.updateClickThrough() }
            return event
        }
        for (name, off) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.screenOff = off; self?.updateVisible() } }
        }
        for (name, on) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.locked = on; self?.updateVisible() } }
        }
        BarModel.shared.reveal = { [weak self] in self?.showBar() }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.macro", accessibilityDescription: "Lily")
        let menu = NSMenu()
        for (title, action) in [("Show Lily", #selector(showFromMenu)), ("Speak a Command", #selector(speakFromMenu)),
                                ("Commands and Settings\u{2026}", #selector(openSettings))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        for item in [micItem, listenItem, pinItem] { item.target = self; menu.addItem(item) }
        menu.delegate = self
        menu.autoenablesItems = false
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Lily", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        statusItem.menu = menu

        Hotkey.shared.pressed = { [weak self] number in
            guard let self else { return }
            if number >= 100 { BarModel.shared.useShortcut(Int(number) - 100); return }
            if number == 2 { self.speak(small: true); self.talkDown = Date(); BarModel.shared.listener.hold() } else if self.panel.isKeyWindow { self.hideBar() } else { self.showBar() }
        }
        Hotkey.shared.released = { [weak self] number in
            guard number == 2, let down = self?.talkDown else { return }
            self?.talkDown = nil
            BarModel.shared.listener.letGo(after: Date().timeIntervalSince(down))
        }
        if BarModel.shared.settings.welcomed { showBar() } else { WelcomeWindow.show() }
        let hotkey = BarModel.shared.settings.hotkey
        if !Hotkey.shared.register(hotkey, f4: BarModel.shared.settings.opensWithF4, talk: BarModel.shared.settings.talkShortcut) {
            BarModel.shared.show("Another app already uses \(Hotkey.label(hotkey)). Pick a different shortcut in settings.", error: true)
        }

        BarModel.shared.waitForName()
        Clipboard.shared.update(on: BarModel.shared.settings.clipboardOn)
        TimeKeeper.shared.update()
        TriggerKeeper.shared.load()
        _ = Hotkey.shared.bind(BarModel.shared.settings.shortcuts)
        Scheduler.shared.start()
        Timers.shared.load()
        // A moment later, so that the desktop is there.
        if login { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { BarModel.shared.runStartup() } }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if WelcomeWindow.isOpen { WelcomeWindow.show() } else { showBar() }
        return true
    }

    private func showBar() {
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { previousApp = front }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        panel.place(active: true, on: screen)
        panel.makeKeyAndOrderFront(nil)
        BarModel.shared.appear()
        panel.updateClickThrough()
    }

    private func hideBar() {
        guard BarModel.shared.active else { return }
        staysOpen = false
        BarModel.shared.active = false
        BarModel.shared.putPanelsAway()
        BarModel.shared.stopListening()
        panel.orderOut(nil)
        rest()
        // Opened from the Dock, Lily is the front app; hand that back unless one of its windows is in use.
        if NSApp.isActive, !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }) { previousApp?.activate() }
    }

    /// Leaves the bar on the desktop, or nowhere, depending on the setting.
    private func rest() {
        guard !BarModel.shared.active else { return }
        guard BarModel.shared.settings.staysOnDesktop, let screen = NSScreen.screens.first else { panel.orderOut(nil); return }
        panel.place(active: false, on: screen)
        panel.updateClickThrough()
        panel.orderFrontRegardless()
    }

    @objc private func screensChanged() {
        if BarModel.shared.active { showBar() } else { rest() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let s = BarModel.shared.settings
        listenItem.title = "Listen for \u{201C}\(s.assistantName)\u{201D}"
        listenItem.state = s.listensForName && s.micOn ? .on : .off
        listenItem.isEnabled = s.micOn
        micItem.state = s.micOn ? .on : .off
        pinItem.state = s.pinned ? .on : .off
    }

    @objc private func toggleMic() { BarModel.shared.setMic(!BarModel.shared.settings.micOn) }
    @objc private func togglePin() {
        BarModel.shared.setPinned(!BarModel.shared.settings.pinned)
        if BarModel.shared.settings.pinned { showBar() }
    }

    @objc private func toggleName() {
        var s = BarModel.shared.settings
        s.listensForName.toggle()
        BarModel.shared.apply(s)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { updateVisible() }

    /// The animations rest while nobody can see them.
    private func updateVisible() { BarModel.shared.visible = panel.occlusionState.contains(.visible) && !screenOff && !locked }

    func windowDidBecomeKey(_ notification: Notification) { BarModel.shared.focused = true }

    func windowDidResignKey(_ notification: Notification) {
        BarModel.shared.focused = false
        if BarModel.shared.settings.pinned { return }
        // Permission questions and confirmations take focus for a moment; don't vanish under them.
        if !staysOpen, !BarModel.shared.listening, !BarModel.shared.busy, !Preview.isOpen { hideBar() }
    }

    @objc private func showFromMenu() { showBar() }
    @objc private func openSettings() { SettingsWindow.show() }
    @objc private func speakFromMenu() { speak(small: false) }
    private func speak(small: Bool) {
        let model = BarModel.shared
        // The shortcut is for talking while something else is in front, so it needn't cover the screen.
        if !model.active { if small, model.settings.smallWhenCalled, model.settings.micOn { VoicePill.show() } else { showBar() } }
        model.toggleListening()
    }

    /// An app without an Edit menu doesn't get copy, paste and undo in its text boxes.
    private func makeMenu() -> NSMenu {
        let main = NSMenu(), appMenu = NSMenu(), edit = NSMenu(title: "Edit"), window = NSMenu(title: "Window")
        appMenu.addItem(withTitle: "Quit Lily", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        for m in [appMenu, edit, window] {
            let item = NSMenuItem()
            item.submenu = m
            main.addItem(item)
        }
        return main
    }
}

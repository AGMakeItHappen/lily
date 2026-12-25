import AppKit
import SwiftUI

/// One typed command at a time, with its output shown as it arrives.
@MainActor
final class TerminalRun: ObservableObject {
    static let shared = TerminalRun()
    static let limit = 300.0
    private static let most = 20_000
    @Published private(set) var command = ""
    @Published private(set) var output = ""
    @Published private(set) var status = ""
    @Published private(set) var running = false
    private var process: Process?
    private var number = 0
    private var ending = ""

    func run(_ text: String) -> Outcome {
        if running { return .failed("A command is still running. Stop it first") }
        switch ShellCheck.of(text) {
        case .risky(let why):
            guard Runner.confirm("Run this command?", "\(why). Only run it if you're sure.\n\n\(text)", button: "Run") else { return .done("Not run") }
        default: break
        }
        number += 1
        let mine = number, p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", text]
        p.environment = ProcessInfo.processInfo.environment.merging(["TERM": "dumb"]) { $1 }
        p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        command = text; output = ""; status = "Running"; ending = ""
        TerminalRun.read(pipe.fileHandleForReading) { [weak self] part in self?.add(part, mine) }
        TerminalRun.watch(p) { [weak self] code in
            // The last output may still be on its way.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.finished(code, mine) }
        }
        do { try p.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            status = "It didn't start"
            return .failed("It didn't start: \(error.localizedDescription)")
        }
        process = p
        running = true
        DispatchQueue.main.asyncAfter(deadline: .now() + TerminalRun.limit) { [weak self] in if self?.number == mine { self?.stop("Stopped after \(Int(TerminalRun.limit / 60)) minutes") } }
        BarModel.shared.open(.terminal)
        return .done("")
    }

    func stop(_ why: String = "Stopped") {
        guard running, let p = process, p.isRunning else { return }
        ending = why
        let pid = p.processIdentifier
        // The command's own helpers go too, but only when they are a group of their own.
        let group = getpgid(pid) == pid && pid != getpgrp() ? -pid : pid
        kill(group, SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if p.isRunning { kill(group, SIGKILL) } }
    }

    private func add(_ part: String, _ mine: Int) {
        guard mine == number else { return }
        let all = output + plainTerminalText(part)
        output = all.count > TerminalRun.most ? "\u{2026}" + all.suffix(TerminalRun.most) : all
    }

    private func finished(_ code: Int32, _ mine: Int) {
        guard mine == number else { return }
        running = false
        process = nil
        status = !ending.isEmpty ? ending : code == 0 ? "Finished" : "Ended with code \(code)"
        Speaker.shared.say(status)
    }

    nonisolated private static func read(_ file: FileHandle, _ got: @escaping @MainActor (String) -> Void) {
        file.readabilityHandler = { h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            let text = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { MainActor.assumeIsolated { got(text) } }
        }
    }
    nonisolated private static func watch(_ p: Process, _ done: @escaping @MainActor (Int32) -> Void) {
        p.terminationHandler = { p in let c = p.terminationStatus; DispatchQueue.main.async { MainActor.assumeIsolated { done(c) } } }
    }
}

struct TerminalPanel: View {
    @ObservedObject var model: BarModel
    @ObservedObject var terminal: TerminalRun

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Text(terminal.command).font(.system(size: 13, weight: .semibold, design: .monospaced)).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                Spacer()
                Text(terminal.status).font(.system(size: 12)).foregroundStyle(model.theme.quietColor)
                if terminal.running { Button("Stop") { terminal.stop() }.foregroundStyle(model.theme.errorColor) }
                else if !terminal.output.isEmpty { Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(terminal.output, forType: .string) } }
                Button { terminal.stop(); model.closePanel() } label: { Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .help(terminal.running ? "Stop and close" : "Close").accessibilityLabel(terminal.running ? "Stop and close" : "Close")
            }
            .buttonStyle(.plain)
            GeometryReader { g in ScrollView {
                Text(terminal.output.isEmpty ? (terminal.running ? "Waiting for output\u{2026}" : "It printed nothing") : terminal.output)
                    .font(.system(size: 12, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, minHeight: g.size.height, alignment: .topLeading)
            }
            .defaultScrollAnchor(.bottom) }
        }
        .padding(18).hud(model.theme, opacity: 0.92)
    }
}

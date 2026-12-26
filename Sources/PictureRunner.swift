import AppKit

@MainActor
enum PictureRunner {
    static func run(_ job: PictureJob) async -> Outcome {
        do {
            let files = try await FileRunner.selected().get()
            guard files.count <= 100 else { return .failed("That is more than 100 files. Select fewer") }
            if job == .text {
                let t = try await Task.detached { try Pictures.text(files) }.value
                guard !t.isEmpty else { return .failed("I found no text in it") }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(t, forType: .string)
                return .done("Copied \(t.split(whereSeparator: \.isWhitespace).count) words")
            }
            var use = files, kept = 0
            if job == .forgetPlace {
                use = files.filter(Pictures.place); kept = files.count - use.count
                guard !use.isEmpty else { return .done(files.count == 1 ? "It doesn't say where it was taken" : "None of them say where they were taken") }
            }
            let todo = use, made = try await Task.detached { try Pictures.change(todo, job) }.value
            NSWorkspace.shared.activateFileViewerSelecting(made)
            let more = kept > 0 ? ". The other \(kept) had no location" : ""
            if made.count == 1 {
                let size = ByteCountFormatter.string(fromByteCount: Files.size(made), countStyle: .file)
                return .done("Made \(made[0].lastPathComponent), \(size)\(more)")
            }
            return .done("Made \(made.count) new files\(more)")
        } catch let p as Files.Problem { return .failed(p.text) } catch { return .failed(error.localizedDescription) }
    }
}

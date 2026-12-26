import AppKit

@MainActor
enum FileRunner {
    private static var last: [(from: URL, to: URL)] = []

    /// What is selected in the Finder. macOS asks once whether Lily may talk to it.
    private static func selected() async -> Result<[URL], Files.Problem> {
        let script = "with timeout of 10 seconds\ntell application id \"com.apple.finder\"\nset out to \"\"\nrepeat with f in (get selection)\nset out to out & POSIX path of (f as alias) & linefeed\nend repeat\nreturn out\nend tell\nend timeout"
        let (text, code) = await AppleMusic.ask(script)
        if code == -1743 { return .failure(.init(text: "Lily isn't allowed to ask the Finder what is selected. Switch it on in System Settings > Privacy & Security > Automation")) }
        let files = (text ?? "").split(whereSeparator: \.isNewline).map { URL(fileURLWithPath: String($0)) }
        guard !files.isEmpty else { return .failure(.init(text: "Select a file in the Finder first")) }
        let home = NSHomeDirectory() + "/"
        guard files.allSatisfy({ ($0.path.hasPrefix(home) && !$0.path.hasPrefix(home + "Library/") && $0.deletingLastPathComponent().path + "/" != home) || $0.path.hasPrefix("/Volumes/") }) else { return .failure(.init(text: "I only work with your own files, not with the Mac's")) }
        return .success(files)
    }

    static func run(_ job: FinderJob) async -> Outcome {
        let home = FileManager.default.homeDirectoryForCurrentUser
        func named(_ f: [URL]) -> String { f.count == 1 ? "\u{201C}\(f[0].lastPathComponent)\u{201D}" : "\(f.count) files" }
        do {
            switch job {
            case .latest(let place, let show):
                let files: [URL]
                if place == "screenshots" { files = await Screenshots.recent(show ? 8 : 1).map { URL(fileURLWithPath: $0) } } else {
                    guard let folder = Files.folder(place, home: home) else { return .failed("No folder is called \(place)") }
                    files = try await Task.detached { try Files.newest(in: folder, show ? 8 : 1) }.value
                }
                guard let first = files.first else { return .failed("Nothing is there yet") }
                if show { return .files(files.map(\.path)) }
                return NSWorkspace.shared.open(first) ? .done("Opened \(first.lastPathComponent)") : .failed("\(first.lastPathComponent) didn't open")
            case .recent:
                let (_, text) = await Runner.process("/usr/bin/mdfind", ["-onlyin", home.path, "kMDItemLastUsedDate > $time.now(-604800) && kMDItemContentTypeTree != \"public.folder\" && kMDItemContentTypeTree != \"com.apple.application\""], limit: 10)
                let dated = text.split(separator: "\n").map(String.init).filter { !$0.hasPrefix(home.path + "/Library/") && !$0.contains("/.") && !$0.contains("/node_modules/") }.prefix(2000).compactMap { p -> (String, Date)? in
                    guard let d = NSMetadataItem(url: URL(fileURLWithPath: p))?.value(forAttribute: "kMDItemLastUsedDate") as? Date else { return nil }
                    return (p, d)
                }
                return dated.isEmpty ? .failed("No file was opened in the last week") : .files(dated.sorted { $0.1 > $1.1 }.prefix(8).map(\.0))
            case .newFolder(let name, let place):
                guard let folder = Files.folder(place, home: home) else { return .failed("No folder is called \(place)") }
                let made = try Files.create(name, in: folder)
                NSWorkspace.shared.activateFileViewerSelecting([made])
                return .done("Made \(made.lastPathComponent) in \(folder.lastPathComponent)")
            case .putBack:
                guard !last.isEmpty else { return .failed("I haven't moved or renamed anything") }
                for (from, to) in last.reversed() {
                    guard !FileManager.default.fileExists(atPath: from.path) || from.path.lowercased() == to.path.lowercased() else { return .failed("There is something else called \(from.lastPathComponent) there now") }
                    do { try FileManager.default.moveItem(at: to, to: from) } catch { return .failed("\(to.lastPathComponent) couldn't go back: \(error.localizedDescription)") }
                }
                defer { last = [] }
                return .done("Put \(named(last.map(\.from))) back")
            case .move, .copy, .rename, .trash, .size, .zip, .unzip: break
            }
            let files = try await selected().get()
            switch job {
            case .move(let place), .copy(let place):
                guard let folder = Files.folder(place, home: home) else { return .failed("No folder is called \(place). Say \u{201C}new folder called \(place)\u{201D} first") }
                var copying = false
                if case .copy = job { copying = true }
                let moved = try Files.move(files, to: folder, copying: copying)
                guard !moved.isEmpty else { return .done("It is in \(folder.lastPathComponent) already") }
                if !copying { last = moved }
                return .done("\(copying ? "Copied" : "Moved") \(named(moved.map(\.from))) to \(folder.lastPathComponent)" + (copying ? "" : ". Say \u{201C}put it back\u{201D} to undo that"))
            case .rename(let name):
                guard files.count == 1 else { return .failed("Select one file to rename, not \(files.count)") }
                let r = try Files.rename(files[0], to: name)
                last = [r]
                return .done("It is called \(r.to.lastPathComponent) now")
            case .trash:
                if files.count > 1 { guard Runner.confirm("Put \(files.count) files in the Trash?", files.prefix(5).map(\.lastPathComponent).joined(separator: ", ") + (files.count > 5 ? " and others" : ""), button: "Put in Trash") else { return .done("Nothing happened") } }
                var gone: [(from: URL, to: URL)] = []
                for f in files {
                    var to: NSURL?
                    do { try FileManager.default.trashItem(at: f, resultingItemURL: &to) } catch { last = gone; return .failed("\(f.lastPathComponent) couldn't go in the Trash: \(error.localizedDescription)") }
                    if let to { gone.append((f, to as URL)) }
                }
                last = gone
                return .done("\(named(files)) is in the Trash. Say \u{201C}put it back\u{201D} to undo that".replacingOccurrences(of: "files is", with: "files are"))
            case .zip:
                let folder = files[0].deletingLastPathComponent()
                guard files.allSatisfy({ $0.deletingLastPathComponent() == folder }) else { return .failed("Select files from one folder") }
                let to = Files.free((files.count == 1 ? files[0].deletingPathExtension().lastPathComponent : "Archive") + ".zip", in: folder)
                guard let why = await Files.zip(files, to: to) else { return .done("Made \(to.lastPathComponent)") }
                return .failed("It couldn't be zipped: \(why)")
            case .unzip:
                guard files.count == 1, files[0].pathExtension.lowercased() == "zip" else { return .failed("Select one zip file") }
                let to = Files.free(files[0].deletingPathExtension().lastPathComponent, in: files[0].deletingLastPathComponent())
                guard let why = await Files.unzip(files[0], to: to) else { NSWorkspace.shared.activateFileViewerSelecting([to]); return .done("Unpacked into \(to.lastPathComponent)") }
                return .failed("It couldn't be unpacked: \(why)")
            case .size:
                let bytes = await Task.detached { Files.size(files) }.value
                return .done("\(named(files)): \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))")
            default: return .done("")
            }
        } catch let p as Files.Problem { return .failed(p.text) } catch { return .failed(error.localizedDescription) }
    }
}

extension Files {
    /// Nil once it worked. Names go to the program as they are, never through a shell.
    @MainActor
    static func zip(_ files: [URL], to: URL) async -> String? {
        let old = files[0].deletingLastPathComponent()
        let (code, text) = await Runner.process("/usr/bin/zip", ["-r", "-q", "-y", to.path, "--"] + files.map(\.lastPathComponent), limit: 300, folder: old.path)
        if code != 0 { try? FileManager.default.removeItem(at: to) }
        return code == 0 ? nil : String(text.prefix(200))
    }
    /// Into a new folder of its own, so nothing that is there already can be written over.
    @MainActor
    static func unzip(_ file: URL, to: URL) async -> String? {
        let (code, text) = await Runner.process("/usr/bin/ditto", ["-x", "-k", file.path, to.path], limit: 300)
        return code == 0 ? nil : String(text.prefix(200))
    }
}

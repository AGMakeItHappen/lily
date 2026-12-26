import Foundation

/// Files by voice: the newest one, and what is selected in the Finder.
enum FinderJob: Hashable {
    /// A folder's name, or "screenshots". `show` lists the newest ones instead of opening the first.
    case latest(String, show: Bool)
    case recent
    case newFolder(String, String)
    case move(String), copy(String), rename(String), trash, size, putBack, zip, unzip
    /// Sorts the loose files of a folder into folders by kind.
    case tidy(String)
    case path, openWith(String)
    enum Way: Hashable { case airdrop, email, message }
    /// Opens the Mac's own window for it, where the person picks who gets it and sends it.
    case share(Way)
    /// The newest screenshot, without looking for it first.
    case shotCopy, shotTrash, shotReveal

    static func parse(_ text: String) -> FinderJob? {
        func groups(_ p: String) -> [String]? { Interpreter.groups(p, text) }
        let this = "(?:this|that|these|those|the selected|(?:this|that|these|those|the|my)(?: selected)?) ?(?:files?|folders?|items?|documents?|pictures?|photos?|selection)?"
        let new = "(?:latest|last|newest|most recent|recent)", place = "(?:the |my )?(.+?)(?: folder)?"
        func kind(_ s: String) -> String? {
            let l = s.lowercased()
            return l.hasPrefix("download") ? "downloads" : l.hasPrefix("screen") ? "screenshots" : ["document", "documents"].contains(l) ? "documents" : nil
        }
        if let g = groups("(?:open|show|show me|get|view|see) (?:the |my )?\(new) (downloads?|downloaded file|screen ?shots?|screen captures?)|(?:open|show|show me) what i just (downloaded)|(?:open|show)(?: me)? the (?:file|thing) i just (downloaded)") {
            let said = g[1] + g[2] + g[3]
            return kind(said).map { .latest($0, show: said.lowercased().hasSuffix("s")) }
        }
        if let g = groups("(?:open|show|show me) (?:the |my )?\(new) (files?|thing|items?|documents?) (?:in|on|from) \(place)") { return .latest(g[2].lowercased(), show: g[1].lowercased().hasSuffix("s")) }
        if let g = groups("(?:show |show me |list )?(?:my |the )?(?:recent|latest|newest) (downloads)|what (?:did|have) i (download)(?:ed)?(?: today| recently| lately)?") { return kind(g[1] + g[2]).map { .latest($0, show: true) } }
        if groups("(?:show |show me |list |open )?(?:my |the )?recent (?:files|documents)|(?:which|what) files (?:did|have) i (?:use|open|work on|used|opened|worked on)(?: today| recently| lately)?") != nil { return .recent }
        if let g = groups("(?:make|create|add|new)(?: me)? ?(?:a |an )?(?:new )?folder(?: (?:called|named) (.+?))?(?: (?:on|in) \(place))?") { return .newFolder(g[1].isEmpty ? "New folder" : g[1], g[2].isEmpty ? "desktop" : g[2].lowercased()) }
        if let g = groups("(?:move|put) \(this) (?:to|in|into|on|onto) \(place)"), folderLike(g[1]) { return .move(g[1].lowercased()) }
        if let g = groups("copy \(this) (?:to|into|onto) \(place)"), folderLike(g[1]) { return .copy(g[1].lowercased()) }
        if let g = groups("rename \(this) (?!(?:window|app|tab|note|list)\\b)(?:to |as |into )?(.+)") { return .rename(g[1]) }
        if groups("(?:trash|bin|throw away|throw out|delete|remove) (?:this|that|these|those|the selected) (?:files?|folders?|items?|documents?|pictures?|photos?)|(?:move|put|throw) \(this) (?:to|in|into) (?:the )?(?:trash|bin)|trash \(this)") != nil { return .trash }
        if let g = groups("(?:organi[sz]e|sort|sort out|tidy|tidy up|clean up)(?: the files (?:in|on))? (?:my |the )?(downloads|desktop|documents)(?: folder| files)?(?: (?:by|into) (?:type|kind|folders))?"), text.lowercased() != "clean up my desktop", text.lowercased() != "tidy my desktop", text.lowercased() != "clean up the desktop", text.lowercased() != "tidy the desktop" { return .tidy(g[1].lowercased()) }
        if groups("copy (?:the |its )?(?:file )?path(?: (?:of|to|for) \(this))?|copy (?:this|the) file's path|where is \(this)") != nil, text.lowercased() != "where is this", text.lowercased() != "where is that" { return .path }
        if let g = groups("open (?:this|that|these|it|the)(?: selected)?(?: (?:file|picture|photo|image|document|pdf|video|song)s?)? (?:with|in|using) (?!(?:a )?new )(.+)") { return .openWith(g[1]) }
        if groups("air ?drop(?: \(this))?|(?:send|share) \(this) (?:with|by|via|over|using|through) air ?drop") != nil { return .share(.airdrop) }
        let file = "(?:this|that|these|those|the|my)(?: selected)? (?:files?|folders?|documents?|pictures?|photos?|selection)"
        if groups("(?:e-?mail|mail) \(file)|(?:send|share) \(file) (?:by|via|in|with) (?:an )?e-?mail|attach \(file) to an? (?:new )?e-?mail") != nil { return .share(.email) }
        if groups("(?:text|message) \(file)|(?:send|share) \(file) (?:by|via|in|with|over) (?:a )?(?:text|messages?|imessage)") != nil { return .share(.message) }
        let shot = "(?:the |my |that )?(?:\(new) )?screen ?shot"
        if groups("copy \(shot)") != nil { return .shotCopy }
        if groups("(?:delete|trash|remove|throw away|bin) \(shot)") != nil { return .shotTrash }
        if groups("(?:where is|where's|reveal|locate|find) \(shot)|show \(shot) in (?:the )?finder") != nil { return .shotReveal }
        if groups("how (?:big|large) (?:is|are) \(this)|(?:what(?:'s| is) the )?size of \(this)") != nil { return .size }
        if groups("(?:zip|compress|archive)(?: up)? \(this)|make (?:a )?zip (?:of|from) \(this)") != nil { return .zip }
        if groups("(?:unzip|extract|uncompress|decompress|unpack) \(this)") != nil { return .unzip }
        if groups("put (?:it|them|that|this|the files?) back|undo (?:the |that |my )?(?:move|rename|renaming|moving)|move (?:it|them|that) back") != nil { return .putBack }
        return nil
    }

    /// Windows and other things are moved too, so only words that sound like a folder count.
    private static func folderLike(_ s: String) -> Bool {
        let l = s.lowercased().split(separator: " ").map(String.init)
        return !["left", "right", "top", "bottom", "center", "centre", "middle", "side", "screen", "display", "monitor", "capitals", "caps", "uppercase", "lowercase", "lower", "upper", "case", "trash", "bin", "clipboard", "calendar", "list", "quotes", "corner", "half", "front", "back"].contains(where: l.contains)
    }

    /// Whether it changes files.
    var changes: Bool { switch self { case .latest, .recent, .size, .path, .openWith, .shotCopy, .shotReveal: return false; default: return true } }

    var title: String {
        switch self {
        case .share(let w): return w == .airdrop ? "Send the selected files with AirDrop" : w == .email ? "Put the selected files in an email" : "Put the selected files in a message"
        case .shotCopy: return "Copy the newest screenshot"
        case .shotTrash: return "Put the newest screenshot in the Trash"
        case .shotReveal: return "Show the newest screenshot in the Finder"
        case .latest(let p, let show): return show ? "Show the newest files in \(p.capitalized)" : p == "screenshots" ? "Open the newest screenshot" : "Open the newest file in \(p.capitalized)"
        case .recent: return "Show the files you used last"
        case .newFolder(let n, let p): return "Make a folder called \u{201C}\(n)\u{201D} in \(p.capitalized)"
        case .move(let p): return "Move the selected files to \(p.capitalized)"
        case .copy(let p): return "Copy the selected files to \(p.capitalized)"
        case .rename(let n): return "Rename the selected file to \u{201C}\(n)\u{201D}"
        case .trash: return "Put the selected files in the Trash"
        case .tidy(let p): return "Sort the files in \(p.capitalized) into folders by kind"
        case .path: return "Copy where the selected file is"
        case .openWith(let a): return "Open the selected file with \(a.capitalized)"
        case .size: return "See how big the selected files are"
        case .zip: return "Zip the selected files"
        case .unzip: return "Unzip the selected file"
        case .putBack: return "Put the files back where they were"
        }
    }
}

/// The work itself. It never writes over a file that is there already.
enum Files {
    struct Problem: Error, Equatable { var text: String }
    static let folders = ["downloads": "Downloads", "desktop": "Desktop", "documents": "Documents", "pictures": "Pictures", "photos": "Pictures", "movies": "Movies", "videos": "Movies", "music": "Music", "home": "", "public": "Public"]

    /// One of the usual folders, or one with that name in them.
    static func folder(_ said: String, home: URL) -> URL? {
        let name = said.lowercased().trimmingCharacters(in: .whitespaces)
        if let f = folders[name] { return f.isEmpty ? home : home.appendingPathComponent(f) }
        for base in [home.appendingPathComponent("Desktop"), home.appendingPathComponent("Documents"), home.appendingPathComponent("Downloads"), home] {
            let inside = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: .skipsHiddenFiles)) ?? []
            if let f = inside.first(where: { u in
                let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                return v?.isDirectory == true && v?.isPackage != true && Interpreter.squash(u.lastPathComponent) == Interpreter.squash(name)
            }) { return f }
        }
        return nil
    }

    static func newest(in folder: URL, _ count: Int) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey]
        let all: [URL]
        do { all = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles) } catch { throw Problem(text: "I can't look into \(folder.lastPathComponent). Allow Lily in System Settings > Privacy & Security > Files & Folders") }
        // What a browser hasn't finished yet isn't the newest download.
        let done = all.filter { !["crdownload", "download", "part", "tmp"].contains($0.pathExtension.lowercased()) }
        let dated = done.map { u -> (URL, Date) in let v = try? u.resourceValues(forKeys: keys); return (u, v?.addedToDirectoryDate ?? v?.contentModificationDate ?? .distantPast) }
        return dated.sorted { $0.1 > $1.1 }.prefix(count).map(\.0)
    }

    /// Which folder a file belongs in, or nil to leave it.
    static func kind(_ file: URL) -> String? {
        let e = file.pathExtension.lowercased()
        let kinds: [(String, String)] = [
            ("Pictures", "jpg jpeg png heic heif gif tiff tif webp bmp svg raw dng cr2 nef arw psd ai icns avif"),
            ("Documents", "pdf doc docx pages txt rtf rtfd md odt epub xls xlsx numbers csv tsv ods ppt pptx key odp"),
            ("Music", "mp3 m4a wav aiff aif flac aac ogg opus"), ("Movies", "mp4 mov m4v mkv avi webm mpg mpeg"),
            ("Archives", "zip rar 7z tar gz tgz bz2 xz"), ("Installers", "dmg pkg mpkg iso")]
        return kinds.first { $0.1.split(separator: " ").contains(Substring(e)) }?.0
    }

    /// The loose files in a folder that can be sorted. Folders stay, and so does what arrived a moment ago or is still loading.
    static func loose(in folder: URL, now: Date = Date()) throws -> [(kind: String, files: [URL])] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isPackageKey, .isAliasFileKey, .contentModificationDateKey, .addedToDirectoryDateKey]
        let all: [URL]
        do { all = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles) } catch { throw Problem(text: "I can't look into \(folder.lastPathComponent). Allow Lily in System Settings > Privacy & Security > Files & Folders") }
        var out: [String: [URL]] = [:]
        for u in all {
            guard let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true || v.isPackage == true, v.isAliasFile != true, let k = kind(u),
                  now.timeIntervalSince(max(v.contentModificationDate ?? .distantPast, v.addedToDirectoryDate ?? .distantPast)) > 120 else { continue }
            out[k, default: []].append(u)
        }
        return out.sorted { $0.key < $1.key }.map { ($0.key, $0.value.sorted { $0.path < $1.path }) }
    }

    static func isName(_ n: String) -> Bool { !n.isEmpty && n.utf8.count <= 200 && !n.hasPrefix(".") && !n.contains("/") && !n.contains(":") && !n.contains("\n") }

    /// "Report 2.pdf" when "Report.pdf" is taken.
    static func free(_ name: String, in folder: URL) -> URL {
        let whole = folder.appendingPathComponent(name), ext = whole.pathExtension, stem = whole.deletingPathExtension().lastPathComponent
        var u = whole, n = 2
        while (try? u.checkResourceIsReachable()) == true || FileManager.default.fileExists(atPath: u.path) {
            u = folder.appendingPathComponent("\(stem) \(n)" + (ext.isEmpty ? "" : "." + ext)); n += 1
        }
        return u
    }

    static func create(_ name: String, in folder: URL) throws -> URL {
        let n = name.trimmingCharacters(in: .whitespaces), title = n.prefix(1).uppercased() + n.dropFirst()
        guard isName(title) else { throw Problem(text: "A folder can't be called that") }
        let u = free(title, in: folder)
        do { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: false) } catch { throw Problem(text: "The folder couldn't be made: \(error.localizedDescription)") }
        return u
    }

    /// Where each file was and is now, so that it can go back.
    static func move(_ files: [URL], to folder: URL, copying: Bool = false) throws -> [(from: URL, to: URL)] {
        var out: [(from: URL, to: URL)] = []
        for f in files where f.deletingLastPathComponent().standardizedFileURL != folder.standardizedFileURL || copying {
            guard !(folder.standardizedFileURL.path + "/").hasPrefix(f.standardizedFileURL.path + "/") else { throw Problem(text: "A folder can't go into itself") }
            let to = free(f.lastPathComponent, in: folder)
            do { if copying { try FileManager.default.copyItem(at: f, to: to) } else { try FileManager.default.moveItem(at: f, to: to) } } catch {
                // All of them or none.
                for (a, b) in out.reversed() { if copying { try? FileManager.default.trashItem(at: b, resultingItemURL: nil) } else { try? FileManager.default.moveItem(at: b, to: a) } }
                throw Problem(text: "\(f.lastPathComponent) couldn't be \(copying ? "copied" : "moved"): \(error.localizedDescription)")
            }
            out.append((f, to))
        }
        return out
    }

    /// Keeps the ending, unless another one was said.
    static func rename(_ file: URL, to name: String) throws -> (from: URL, to: URL) {
        var n = name.trimmingCharacters(in: CharacterSet(charactersIn: " \"\u{201C}\u{201D}"))
        let ext = file.pathExtension
        if !ext.isEmpty, (n as NSString).pathExtension.lowercased() != ext.lowercased() { n += "." + ext }
        guard isName(n) else { throw Problem(text: "A file can't be called that") }
        guard n != file.lastPathComponent else { throw Problem(text: "It is called that already") }
        let to = file.deletingLastPathComponent().appendingPathComponent(n)
        // Only the capitals change: the same file is "there already".
        let onlyCase = n.lowercased() == file.lastPathComponent.lowercased()
        if !onlyCase, FileManager.default.fileExists(atPath: to.path) { throw Problem(text: "There is already a file called \(n)") }
        do { try FileManager.default.moveItem(at: file, to: to) } catch { throw Problem(text: "It couldn't be renamed: \(error.localizedDescription)") }
        return (file, to)
    }

    static func size(_ files: [URL]) -> Int64 {
        func one(_ u: URL) -> Int64 { let v = try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey]); return Int64(v?.fileSize ?? v?.totalFileAllocatedSize ?? 0) }
        var sum: Int64 = 0, n = 0
        for f in files {
            sum += one(f)
            guard let all = FileManager.default.enumerator(at: f, includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey]) else { continue }
            for case let u as URL in all { sum += one(u); n += 1; if n > 300_000 { return sum } }
        }
        return sum
    }
}

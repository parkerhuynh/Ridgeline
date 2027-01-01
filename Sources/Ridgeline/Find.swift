import AppKit
import Photos
import RidgelineCore
import UniformTypeIdentifiers
import Vision

/// Looks for what a sentence asks for: in Spotlight's index, your messages and notes, and in the pictures themselves. Nothing leaves this Mac.
enum Find {
    struct Found: @unchecked Sendable {
        let name: String, detail: String, date: Date
        var file: URL?, photo: String?, thumb: CGImage? // photo is its id in Photos
    }

    // MARK: Files

    /// Everything but what a picture shows. Not for the main thread.
    static func files(_ wish: Wish) -> [Found] {
        guard wish.kind != .message, wish.kind != .note, wish.kind != .mail else { return [] }
        let photos = wish.kind == .photo && !wish.words.isEmpty && wish.who.isEmpty // those are looked at one by one
        return Array((photos ? [] : wish.who.isEmpty ? indexed(wish) : sent(wish) + from(wish)).sorted { $0.date > $1.date }.prefix(20))
    }

    private static let types: [Wish.Kind: [String]] = [
        .pdf: ["com.adobe.pdf"], .photo: ["public.image"], .video: ["public.movie"], .sound: ["public.audio"], .folder: ["public.folder"], .zip: ["public.archive"],
        .slides: ["public.presentation", "com.apple.iwork.keynote.*", "org.openxmlformats.presentationml.*"], .sheet: ["public.spreadsheet", "com.apple.iwork.numbers.*", "org.openxmlformats.spreadsheetml.*", "public.comma-separated-values-text"],
        .document: ["org.openxmlformats.wordprocessingml.*", "com.microsoft.word.*", "com.apple.iwork.pages.*", "public.rtf", "com.apple.rtfd", "net.daringfireball.markdown", "org.oasis-open.opendocument.text"]]

    private static func scopes(_ place: String) -> [String] {
        let home = Files.home
        switch place {
        case "": return [home.path] + cloudFolders(in: home).map(\.place.path)
        case "Dropbox", "iCloud Drive": return cloudFolders(in: home).filter { $0.name.hasPrefix(place) }.map(\.place.path) + (place == "Dropbox" ? [] : [Files.icloud.path])
        default: return [home.appendingPathComponent(place).path]
        }
    }
    private static func quoted(_ word: String) -> String { word.filter { !"\"'\\*".contains($0) } }

    /// Asks Spotlight. Each answer is a file and what was asked about it.
    private static func spotlight(_ wish: Wish, _ parts: [String], words: Bool = true) -> [(url: URL, item: MDItem)] {
        var all = parts
        if wish.kind == .shot { all.append("kMDItemIsScreenCapture == 1") } else if let kinds = wish.kind.flatMap({ types[$0] }) {
            all.append("(" + (kinds.map { "kMDItemContentTypeTree == \"\($0)\"" } + (wish.kind == .document ? ["kMDItemContentType == \"public.plain-text\""] : [])).joined(separator: " || ") + ")") // code is text too, so only the plain kind counts
        } else { all.append("kMDItemContentTypeTree != \"public.folder\" && kMDItemContentTypeTree != \"com.apple.application\"") }
        if words { all += wish.words.map { "(kMDItemFSName == \"*\(quoted($0))*\"cd || kMDItemTextContent == \"\(quoted($0))*\"cd)" } }
        guard let ask = MDQueryCreate(nil, all.joined(separator: " && ") as CFString, nil, nil) else { return [] }
        MDQuerySetSearchScope(ask, scopes(wish.place) as CFArray, 0)
        MDQuerySetMaxCount(ask, 5000)
        guard MDQueryExecute(ask, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        var seen = Set<String>()
        return (0..<MDQueryGetResultCount(ask)).compactMap { at in
            guard let raw = MDQueryGetResultAtIndex(ask, at) else { return nil }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String, isYours(path), !path.contains("/node_modules/"), !path.contains(".photoslibrary/"), seen.insert(path).inserted else { return nil }
            return (URL(fileURLWithPath: path), item)
        }
    }
    private static func within(_ name: String, _ span: DateInterval) -> String {
        let iso = ISO8601DateFormatter()
        return "(\(name) >= $time.iso(\(iso.string(from: span.start))) && \(name) < $time.iso(\(iso.string(from: span.end))))"
    }
    private static func date(_ item: MDItem, _ name: String) -> Date? { MDItemCopyAttribute(item, name as CFString) as? Date }
    private static func folder(_ file: URL) -> String {
        let up = file.deletingLastPathComponent()
        return up.path == Files.home.path ? "your home folder" : up.path == Files.icloud.path ? "iCloud Drive" : up.lastPathComponent
    }

    private static let changed = "kMDItemFSContentChangeDate", added = "kMDItemDateAdded", made = "kMDItemContentCreationDate"

    private static func indexed(_ wish: Wish) -> [Found] {
        let pictures = [.photo, .shot, .video].contains(wish.kind), main = pictures ? made : wish.changed ? changed : added
        let span = wish.when, asked = span.map { one in "(" + (pictures ? [made] : wish.changed ? [changed, "kMDItemUsedDates"] : [changed, added]).map { within($0, one) }.joined(separator: " || ") + ")" }
        return spotlight(wish, asked.map { [$0] } ?? []).map { url, item in
            // The date that made it match, so the line under the name is always true.
            let dates: [(String, Date?)] = [(pictures ? (wish.kind == .video ? "Made" : "Taken") : wish.changed ? "Changed" : "Added", date(item, main)), ("Changed", date(item, changed))]
            func fits(_ date: Date?) -> Bool { date.map { span?.contains($0) ?? true } ?? false }
            if let hit = dates.first(where: { fits($0.1) }), let day = hit.1 {
                return Found(name: url.lastPathComponent, detail: "\(hit.0) \(dayWords(day))\(wish.changed ? " at \(day.formatted(date: .omitted, time: .shortened))" : ""), in \(folder(url))", date: day, file: url)
            }
            let opened = (MDItemCopyAttribute(item, "kMDItemUsedDates" as CFString) as? [Date])?.last(where: fits) // changed again since, or only read
            return Found(name: url.lastPathComponent, detail: (opened.map { "Opened \(dayWords($0)), in " } ?? "In ") + folder(url), date: (opened ?? .distantPast).addingTimeInterval(-86400), file: url)
        }
    }

    /// Files that say who they came from, such as the ones saved from Mail or sent with AirDrop.
    private static func from(_ wish: Wish) -> [Found] {
        guard !wish.mine, let first = wish.who.split(separator: " ").first else { return [] }
        return spotlight(wish, ["kMDItemWhereFroms == \"*\(quoted(String(first)))*\"cd"] + (wish.when.map { [within(added, $0)] } ?? [])).compactMap { url, item in
            let sources = MDItemCopyAttribute(item, kMDItemWhereFroms) as? [String] ?? []
            guard sources.contains(where: { !$0.contains("://") && isNamed($0.replacingOccurrences(of: "’s", with: " ").replacingOccurrences(of: "'s", with: " "), wish.who) }) else { return nil } // a name inside a web address says nothing
            let day = date(item, added)
            return Found(name: url.lastPathComponent, detail: "\(wish.who), in \(folder(url))\(day.map { ", " + dayWords($0) } ?? "")", date: day ?? .distantPast, file: url)
        }
    }

    /// Files in Messages, both ways.
    private static func sent(_ wish: Wish) -> [Found] {
        guard wish.place.isEmpty else { return [] }
        return Library.readFiles(mine: wish.mine, in: wish.when).compactMap { one in
            guard isNamed(one.who, wish.who), fits(one.file, one.name, wish.kind), wish.words.allSatisfy({ one.name.localizedCaseInsensitiveContains($0) }), FileManager.default.fileExists(atPath: one.file.path) else { return nil }
            return Found(name: one.name, detail: "\(wish.mine ? "To " : "")\(one.who), in Messages, \(dayWords(one.date))", date: one.date, file: one.file)
        }
    }
    private static func fits(_ file: URL, _ name: String, _ kind: Wish.Kind?) -> Bool {
        let ending = file.pathExtension.lowercased(), type = UTType(filenameExtension: ending)
        func like(_ types: UTType...) -> Bool { types.contains { type?.conforms(to: $0) == true } }
        switch kind {
        case nil: return ending != "pluginpayloadattachment" // a link's preview
        case .pdf: return like(.pdf)
        case .photo: return like(.image)
        case .shot: return like(.image) && name.lowercased().hasPrefix("screen")
        case .video: return like(.movie)
        case .sound: return like(.audio)
        case .slides: return like(.presentation) || ending == "key"
        case .sheet: return like(.spreadsheet, .commaSeparatedText) || ending == "numbers"
        case .zip: return like(.archive)
        case .document: return ["doc", "docx", "pages", "rtf", "rtfd", "txt", "md", "odt"].contains(ending)
        default: return false
        }
    }

    // MARK: Messages and notes

    static func messages(_ wish: Wish, in all: [Library.Message]) -> [Library.Message] {
        guard wish.kind == .message || wish.kind == nil && !wish.who.isEmpty, wish.place.isEmpty, !wish.changed else { return [] }
        return Array(all.lazy.filter { one in
            (wish.who.isEmpty || isNamed(one.who, wish.who) && one.mine == wish.mine) && (wish.when?.contains(one.date) ?? true) && wish.words.allSatisfy { one.words.localizedCaseInsensitiveContains($0) }
        }.prefix(8))
    }
    static func notes(_ wish: Wish) -> [Library.Note] {
        guard wish.kind == .note || wish.changed && (wish.kind == nil || wish.kind == .document), wish.who.isEmpty, wish.place.isEmpty else { return [] }
        return Array(Library.readNotes(limit: 2000).lazy.filter { note in (wish.when?.contains(note.date) ?? true) && wish.words.allSatisfy { (note.title + " " + note.words).localizedCaseInsensitiveContains($0) } }.prefix(6))
    }

    // MARK: What's in a picture

    static var canSeePhotos: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }
    private static let known = (try? Set(VNClassifyImageRequest().supportedIdentifiers())) ?? []

    /// Goes through your pictures, newest first, and hands over each one that fits. Stops when the task is cancelled.
    // shortcut: looks at the newest 4,000 pictures that fit the date, raise it if someone's older ones go missing
    static func pictures(_ wish: Wish, each: @Sendable (Found) -> Void) {
        guard wish.who.isEmpty, wish.kind == .photo || wish.kind == .shot || wish.kind == .video else { return } // a picture doesn't say who sent it
        let labels = wish.words.map { (word: $0, label: pictureLabel($0, in: known)) }, seer = Seer()
        defer { seer.save() }
        /// nil when it doesn't fit, or what it shows.
        func shows(_ name: String, _ id: String, _ picture: () -> CGImage?) -> [String]? {
            let left = labels.filter { !name.localizedCaseInsensitiveContains($0.word) }
            guard !left.isEmpty else { return [] }
            guard wish.kind != .video, left.allSatisfy({ $0.label != nil }), let seen = seer.look(id, picture) else { return nil }
            return left.allSatisfy { seen.contains($0.label!) } ? left.map(\.word) : nil
        }
        func words(_ shown: [String]) -> String { shown.isEmpty ? "" : "Shows \(shown.count > 1 ? shown.dropLast().joined(separator: ", ") + " and " + shown.last! : shown[0]), " }

        if !wish.words.isEmpty, wish.kind != .video { // without words, Spotlight has already found them
            let all = spotlight(wish, ["kMDItemPixelHeight >= 300"] + (wish.when.map { [within(made, $0)] } ?? []), words: false).map { ($0.url, date($0.item, made) ?? .distantPast) }.sorted { $0.1 > $1.1 }
            for (url, day) in all.prefix(4000) {
                if Task.isCancelled { return }
                autoreleasepool {
                    if let shown = shows(url.lastPathComponent, "\(url.path)|\(Int(day.timeIntervalSinceReferenceDate))", { small(url) }) {
                        each(Found(name: url.lastPathComponent, detail: words(shown) + "in \(folder(url)), \(dayWords(day))", date: day, file: url, thumb: small(url)))
                    }
                }
            }
        }
        guard wish.place.isEmpty, canSeePhotos == .authorized || canSeePhotos == .limited, wish.words.isEmpty || wish.kind != .video && labels.allSatisfy({ $0.label != nil }) else { return }
        let ask = PHFetchOptions(), manager = PHImageManager.default(), want = PHImageRequestOptions()
        ask.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        ask.fetchLimit = 4000
        var rules: [NSPredicate] = []
        if let span = wish.when { rules.append(NSPredicate(format: "creationDate >= %@ AND creationDate < %@", span.start as NSDate, span.end as NSDate)) }
        if wish.kind == .shot { rules.append(NSPredicate(format: "(mediaSubtypes & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)) }
        if !rules.isEmpty { ask.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: rules) }
        (want.isSynchronous, want.isNetworkAccessAllowed, want.deliveryMode, want.resizeMode) = (true, false, .highQualityFormat, .fast) // never downloads from iCloud
        let found = PHAsset.fetchAssets(with: wish.kind == .video ? .video : .image, options: ask)
        for at in 0..<found.count {
            if Task.isCancelled { return }
            autoreleasepool {
                let asset = found.object(at: at)
                func picture() -> CGImage? {
                    var image: CGImage?
                    manager.requestImage(for: asset, targetSize: CGSize(width: 360, height: 360), contentMode: .aspectFit, options: want) { made, _ in image = made?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
                    return image
                }
                guard let shown = shows("", asset.localIdentifier, picture) else { return }
                let day = asset.creationDate ?? .distantPast, name = PHAssetResource.assetResources(for: asset).first?.originalFilename ?? "Photo"
                each(Found(name: name, detail: words(shown) + "in Photos, \(dayWords(day))", date: day, photo: asset.localIdentifier, thumb: picture()))
            }
        }
    }

    /// A small copy, or nil for a file that's still only in the cloud.
    private static func small(_ file: URL) -> CGImage? {
        var about = stat()
        guard lstat(file.path, &about) == 0, about.st_flags & 0x4000_0000 == 0, let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil } // SF_DATALESS: opening it would download it
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 360] as CFDictionary)
    }

    /// What Apple's picture recognition sees, kept so that no picture is looked at twice.
    private final class Seer {
        private static let file = ClaudeLine.folder.appendingPathComponent("pictures.json")
        private var kept: [String: [String]], new = false
        init() { kept = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:] }
        func look(_ id: String, _ picture: () -> CGImage?) -> Set<String>? {
            if let had = kept[id] { return Set(had) }
            let ask = VNClassifyImageRequest()
            guard let picture = picture(), (try? VNImageRequestHandler(cgImage: picture).perform([ask])) != nil else { return nil }
            let seen = (ask.results ?? []).filter { $0.hasMinimumRecall(0.01, forPrecision: 0.9) }.map(\.identifier)
            (kept[id], new) = (seen, true)
            return Set(seen)
        }
        func save() {
            guard new else { return }
            try? FileManager.default.createDirectory(at: ClaudeLine.folder, withIntermediateDirectories: true)
            try? JSONEncoder().encode(kept).write(to: Self.file, options: .atomic)
        }
    }

    /// Photos shows it where it lives.
    static func open(_ found: Found) {
        if let file = found.file { NSWorkspace.shared.open(file) }
        guard let id = found.photo else { return }
        Task.detached { _ = script("on run argv\ntell application \"Photos\"\nactivate\nspotlight media item id (item 1 of argv)\nend tell\nend run", [id]) }
    }
}

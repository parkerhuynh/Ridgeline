import AppKit
import ImageIO
import PDFKit
import RidgelineCore
import UniformTypeIdentifiers

/// Turns files into other kinds of files, on this Mac. The new one goes beside the old one, which is never changed.
enum Converter {
    static let ffmpeg = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ffmpeg")
    static let hasMedia = FileManager.default.isExecutableFile(atPath: ffmpeg.path)

    struct Problem: Error { let words: String }

    static func choices(_ files: [URL]) -> [String] { conversions(files.map { $0.hasDirectoryPath ? "" : $0.pathExtension }, media: hasMedia) }

    /// Returns the new files: usually one, or a page each when a PDF becomes pictures.
    static func convert(_ file: URL, to ext: String) async throws -> [URL] {
        // Made in a folder of its own first, so a failure leaves nothing half done beside the original.
        let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let made = work.appendingPathComponent(file.deletingPathExtension().lastPathComponent).appendingPathExtension(ext)
        switch (ext == "zip" ? .archive : FileKind(file.pathExtension)) {
        case .image: try image(file, made)
        case .audio, .video: try media(file, made)
        case .document: try await document(file, made)
        case .pdf: try await pdf(file, made)
        case .table: try table(file, made)
        case .slides: try apple("Keynote", ["com.apple.iWork.Keynote", "com.apple.Keynote"], file, made, ["pdf": "PDF", "pptx": "Microsoft PowerPoint"])
        case .pages: try apple("Pages", ["com.apple.iWork.Pages", "com.apple.Pages"], file, made, ["pdf": "PDF", "docx": "Microsoft Word", "epub": "EPUB", "txt": "unformatted text"])
        case .sheet: try sheet(file, made, work)
        case .book: try await book(file, made, work)
        case .font: try font(webFont(try Data(contentsOf: file)), made)
        case .webFont:
            let plain = plainFont(try Data(contentsOf: file))
            try font(plain, made)
        case .archive, nil: try archive(file, made, work)
        }
        let results = try FileManager.default.contentsOfDirectory(at: work, includingPropertiesForKeys: nil, options: .skipsHiddenFiles).filter { $0.pathExtension == ext }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !results.isEmpty else { throw Problem(words: "\(file.lastPathComponent) couldn't be converted") }
        return try results.map { result in
            let folder = file.deletingLastPathComponent(), name = result.deletingPathExtension().lastPathComponent
            var to = folder.appendingPathComponent(result.lastPathComponent), n = 2
            while FileManager.default.fileExists(atPath: to.path) { to = folder.appendingPathComponent("\(name) \(n).\(ext)"); n += 1 }
            try FileManager.default.moveItem(at: result, to: to)
            return to
        }
    }

    private static func run(_ tool: URL, _ words: [String], in folder: URL? = nil) throws {
        let task = Process(), errors = Pipe()
        task.executableURL = tool
        task.arguments = words
        task.currentDirectoryURL = folder
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = errors
        try task.run()
        let said = errors.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            NSLog("\(tool.lastPathComponent): \(String(data: said.suffix(600), encoding: .utf8) ?? "")")
            throw Problem(words: "That file couldn't be converted")
        }
    }

    // MARK: Pictures

    private static let types: [String: UTType] = ["jpg": .jpeg, "png": .png, "heic": .heic, "tiff": .tiff, "gif": .gif, "bmp": .bmp]

    private static func image(_ file: URL, _ made: URL) throws {
        let source = CGImageSourceCreateWithURL(file as CFURL, nil), ext = made.pathExtension
        // Drawings such as SVG have no pixels of their own, so they're drawn large.
        func drawn() -> CGImage? {
            guard let image = NSImage(contentsOf: file), image.size.width > 0 else { return nil }
            let scale = max(1, 2048 / max(image.size.width, image.size.height))
            var box = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
            return image.cgImage(forProposedRect: &box, context: nil, hints: nil)
        }
        if ext == "pdf" {
            guard let picture = NSImage(contentsOf: file), let page = PDFPage(image: picture) else { throw Problem(words: "\(file.lastPathComponent) isn't a picture Ridgeline can read") }
            let book = PDFDocument()
            book.insert(page, at: 0)
            guard book.write(to: made) else { throw Problem(words: "The PDF couldn't be saved") }
            return
        }
        let target = ext == "webp" ? made.deletingPathExtension().appendingPathExtension("png") : made
        guard let type = types[target.pathExtension], let out = CGImageDestinationCreateWithURL(target as CFURL, type.identifier as CFString, 1, nil) else { throw Problem(words: "This Mac can't make \(ext) pictures") }
        let options = [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary
        if let source, CGImageSourceGetCount(source) > 0 { CGImageDestinationAddImageFromSource(out, source, 0, options) } // keeps the date, place and rotation
        else if let picture = drawn() { CGImageDestinationAddImage(out, picture, options) }
        else { throw Problem(words: "\(file.lastPathComponent) isn't a picture Ridgeline can read") }
        guard CGImageDestinationFinalize(out) else { throw Problem(words: "\(file.lastPathComponent) couldn't be converted") }
        if ext == "webp" {
            try run(ffmpeg, ["-y", "-i", target.path, "-c:v", "libwebp", "-quality", "86", made.path])
            try FileManager.default.removeItem(at: target)
        }
    }

    // MARK: Sound and video

    private static func media(_ file: URL, _ made: URL) throws {
        guard hasMedia else {
            if FileKind(file.pathExtension) == .audio || made.pathExtension == "m4a" {
                let kinds = ["m4a": ["m4af", "aac"], "wav": ["WAVE", "LEI16"], "flac": ["flac", "flac"], "aiff": ["AIFF", "BEI16"]][made.pathExtension] ?? ["m4af", "aac"]
                return try run(URL(fileURLWithPath: "/usr/bin/afconvert"), ["-f", kinds[0], "-d", kinds[1], file.path, made.path])
            }
            return try run(URL(fileURLWithPath: "/usr/bin/avconvert"), ["-p", "PresetHighestQuality", "-s", file.path, "-o", made.path])
        }
        let sound = ["-vn", "-map_metadata", "0"], h264 = ["-c:v", "h264_videotoolbox", "-q:v", "65", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k"]
        let how: [String] = switch made.pathExtension {
        case "mp3": sound + ["-c:a", "libmp3lame", "-q:a", "2"]
        case "m4a": sound + ["-c:a", "aac", "-b:a", "256k"]
        case "ogg": sound + ["-c:a", "libopus", "-b:a", "160k"]
        case "wav", "flac", "aiff": sound
        case "gif": ["-an", "-vf", "fps=12,scale='min(720,iw)':-2:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse"]
        case "webm": ["-c:v", "libvpx-vp9", "-crf", "33", "-b:v", "0", "-deadline", "realtime", "-cpu-used", "5", "-row-mt", "1", "-pix_fmt", "yuv420p", "-c:a", "libopus"]
        case "avi": ["-c:v", "mpeg4", "-q:v", "3", "-c:a", "libmp3lame"]
        case "mkv": h264
        default: h264 + ["-movflags", "+faststart"]
        }
        try run(ffmpeg, ["-y", "-i", file.path] + how + [made.path])
    }

    // MARK: Documents

    private static let textutil = URL(fileURLWithPath: "/usr/bin/textutil")

    private static func document(_ file: URL, _ made: URL) async throws {
        guard made.pathExtension == "pdf" else {
            let plain = file.pathExtension.lowercased() == "md" ? ["-format", "txt"] : []
            return try run(textutil, ["-convert", made.pathExtension] + plain + ["-output", made.path, file.path])
        }
        try await MainActor.run {
            let words = try NSAttributedString(url: file, options: file.pathExtension.lowercased() == "md" ? [.documentType: NSAttributedString.DocumentType.plain] : [:], documentAttributes: nil)
            let info = NSPrintInfo(dictionary: [.jobSavingURL: made])
            info.jobDisposition = .save
            info.paperSize = NSSize(width: 612, height: 792)
            (info.leftMargin, info.rightMargin, info.topMargin, info.bottomMargin) = (72, 72, 72, 72)
            info.horizontalPagination = .fit
            info.isVerticallyCentered = false
            let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 468, height: 648))
            view.appearance = NSAppearance(named: .aqua)
            view.textStorage?.setAttributedString(words)
            view.sizeToFit()
            let job = NSPrintOperation(view: view, printInfo: info)
            job.showsPrintPanel = false
            job.showsProgressPanel = false
            guard job.run() else { throw Problem(words: "\(file.lastPathComponent) couldn't be made into a PDF") }
        }
    }

    private static func pdf(_ file: URL, _ made: URL) async throws {
        guard let book = PDFDocument(url: file), !book.isLocked else { throw Problem(words: "\(file.lastPathComponent) is locked or damaged") }
        if let type = types[made.pathExtension] {
            let folder = made.deletingLastPathComponent(), name = made.deletingPathExtension().lastPathComponent
            for n in 0..<book.pageCount {
                guard let page = book.page(at: n) else { continue }
                let box = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0, scale = 200.0 / 72
                let size = NSSize(width: (turned ? box.height : box.width) * scale, height: (turned ? box.width : box.height) * scale)
                guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
                context.setFillColor(.white)
                context.fill(CGRect(origin: .zero, size: size))
                context.scaleBy(x: scale, y: scale)
                page.draw(with: .cropBox, to: context)
                let to = book.pageCount == 1 ? made : folder.appendingPathComponent("\(name) page \(n + 1).\(made.pathExtension)")
                guard let picture = context.makeImage(), let out = CGImageDestinationCreateWithURL(to as CFURL, type.identifier as CFString, 1, nil) else { continue }
                CGImageDestinationAddImage(out, picture, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
                guard CGImageDestinationFinalize(out) else { throw Problem(words: "The pages couldn't be saved") }
            }
            return
        }
        guard let words = book.string, !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Problem(words: "\(file.lastPathComponent) is only pictures, with no text to take out") }
        if made.pathExtension == "txt" { return try words.write(to: made, atomically: true, encoding: .utf8) }
        let styled = NSMutableAttributedString()
        for n in 0..<book.pageCount { if let page = book.page(at: n)?.attributedString { styled.append(page); styled.append(NSAttributedString(string: "\n")) } }
        try styled.data(from: NSRange(location: 0, length: styled.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]).write(to: made)
    }

    // MARK: Tables

    private static func table(_ file: URL, _ made: URL) throws {
        let ext = file.pathExtension.lowercased(), data = try Data(contentsOf: file)
        var value: Any
        switch ext {
        case "csv", "tsv":
            let all = rows(csv: String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\u{feff}", with: ""), separator: ext == "tsv" ? "\t" : ",")
            if made.pathExtension == "csv" { return try csv(all).write(to: made, atomically: true, encoding: .utf8) }
            guard let head = all.first else { throw Problem(words: "\(file.lastPathComponent) is empty") }
            value = all.dropFirst().map { row in Dictionary(zip(head, row), uniquingKeysWith: { first, _ in first }) }
        case "plist": value = try PropertyListSerialization.propertyList(from: data, format: nil)
        default: value = try JSONSerialization.jsonObject(with: data)
        }
        if made.pathExtension == "json" {
            guard JSONSerialization.isValidJSONObject(value) else { throw Problem(words: "\(file.lastPathComponent) holds things JSON can't") }
            return try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: made)
        }
        guard let items = value as? [[String: Any]] else { throw Problem(words: "Only a list of records can become a CSV") }
        let head = Set(items.flatMap(\.keys)).sorted()
        try csv([head] + items.map { item in head.map { item[$0].map { $0 is NSNull ? "" : "\($0)" } ?? "" } }).write(to: made, atomically: true, encoding: .utf8)
    }

    // MARK: Office files, books and fonts

    /// Apple's own apps read and write these best, so they do it when they're on this Mac.
    private static func apple(_ name: String, _ ids: [String], _ file: URL, _ made: URL, _ kinds: [String: String]) throws {
        guard let id = ids.first(where: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }), let kind = kinds[made.pathExtension] else { throw Problem(words: "Get \(name) from the App Store first. It's free, and it does this conversion") }
        let done = script("""
            on run argv
              tell application id "\(id)"
                set one to open (POSIX file (item 1 of argv))
                delay 1
                try
                  export one to (POSIX file (item 2 of argv)) as \(kind)
                on error why
                  close one saving no
                  error why
                end try
                close one saving no
              end tell
            end run
            """, [file.path, made.path])
        guard done.ok else { throw Problem(words: "\(name) couldn't convert that. Allow Ridgeline to control \(name) if macOS asks") }
    }

    private static func sheet(_ file: URL, _ made: URL, _ work: URL) throws {
        let kinds = ["pdf": "PDF", "xlsx": "Microsoft Excel", "csv": "CSV"], ids = ["com.apple.iWork.Numbers", "com.apple.Numbers"], json = made.pathExtension == "json"
        if file.pathExtension.lowercased() == "xlsx", json || made.pathExtension == "csv" {
            func part(_ name: String) -> Data { ask("/usr/bin/unzip", ["-p", file.path, name]) }
            let names = String(decoding: ask("/usr/bin/unzip", ["-Z1", file.path]), as: UTF8.self).split(separator: "\n").map(String.init).filter { $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            guard !names.isEmpty else { throw Problem(words: "\(file.lastPathComponent) is locked or damaged") }
            let strings = part("xl/sharedStrings.xml"), styles = part("xl/styles.xml")
            for (at, name) in names.enumerated() {
                let all = rows(sheet: part(name), strings: strings, styles: styles)
                guard !all.isEmpty else { continue }
                let one = at == 0 ? made : work.appendingPathComponent("\(made.deletingPathExtension().lastPathComponent) sheet \(at + 1).\(made.pathExtension)")
                try save(all, one)
            }
            return
        }
        guard made.pathExtension == "csv" || json else { return try apple("Numbers", ids, file, made, kinds) }
        // Numbers saves a folder when there's more than one table.
        let out = work.appendingPathComponent("tables.csv")
        try apple("Numbers", ids, file, out, kinds)
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: out.path, isDirectory: &isFolder)
        let all = isFolder.boolValue ? try FileManager.default.contentsOfDirectory(at: out, includingPropertiesForKeys: nil) : [out], base = made.deletingPathExtension().lastPathComponent
        for one in all {
            let to = isFolder.boolValue ? work.appendingPathComponent("\(base) \(one.deletingPathExtension().lastPathComponent).\(made.pathExtension)") : made
            try save(rows(csv: String(decoding: try Data(contentsOf: one), as: UTF8.self)), to)
        }
        try FileManager.default.removeItem(at: out)
    }
    private static func save(_ all: [[String]], _ made: URL) throws {
        if made.pathExtension == "csv" { return try csv(all).write(to: made, atomically: true, encoding: .utf8) }
        let records = all.dropFirst().map { row in Dictionary(zip(all[0], row), uniquingKeysWith: { first, _ in first }) }
        try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: made)
    }

    /// A book is a zip of web pages. They're joined in reading order.
    private static func book(_ file: URL, _ made: URL, _ work: URL) async throws {
        let inside = work.appendingPathComponent("book")
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        try run(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", file.path, inside.path])
        guard let list = (try? Data(contentsOf: inside.appendingPathComponent("META-INF/container.xml"))).flatMap(bookList), let about = try? Data(contentsOf: inside.appendingPathComponent(list)) else { throw Problem(words: "\(file.lastPathComponent) isn't a book Ridgeline can read") }
        let folder = inside.appendingPathComponent(list).deletingLastPathComponent()
        let pages = chapters(about).map { folder.appendingPathComponent($0).standardizedFileURL }.filter { $0.path.hasPrefix(inside.standardizedFileURL.path + "/") && FileManager.default.fileExists(atPath: $0.path) }
        guard !pages.isEmpty else { throw Problem(words: "\(file.lastPathComponent) is locked or empty") }
        let pdf = made.pathExtension == "pdf", joined = pdf ? made.deletingPathExtension().appendingPathExtension("rtf") : made
        try run(textutil, ["-cat", joined.pathExtension, "-format", "html", "-output", joined.path] + pages.map(\.path))
        if pdf { try await document(joined, made) }
    }

    private static func font(_ data: Data?, _ made: URL) throws {
        guard let data else { throw Problem(words: "That font is damaged or kept shut by its maker") }
        try data.write(to: made)
    }

    // MARK: Archives

    private static func archive(_ file: URL, _ made: URL, _ work: URL) throws {
        let ditto = URL(fileURLWithPath: "/usr/bin/ditto"), tar = URL(fileURLWithPath: "/usr/bin/tar")
        guard FileKind(file.pathExtension) == .archive else { return try run(ditto, ["-c", "-k", "--sequesterRsrc", "--keepParent", file.path, made.path]) }
        let inside = work.appendingPathComponent("inside")
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        try run(tar, ["-xf", file.path, "-C", inside.path])
        if made.pathExtension == "zip" { try run(ditto, ["-c", "-k", inside.path, made.path]) }
        else { try run(tar, (made.pathExtension == "7z" ? ["--format", "7zip", "-cf"] : ["-czf"]) + [made.path, "-C", inside.path, "."]) }
    }
}

import Foundation

/// What a file can be turned into, by its extension.
public enum FileKind: CaseIterable {
    case image, audio, video, document, pdf, table, archive, slides, pages, sheet, book, font, webFont

    public init?(_ ext: String) {
        let ext = ext.lowercased()
        guard let kind = Self.allCases.first(where: { $0.reads.contains(ext) }) else { return nil }
        self = kind
    }

    private var reads: Set<String> {
        switch self {
        case .image: ["jpg", "jpeg", "png", "heic", "heif", "webp", "avif", "tif", "tiff", "gif", "bmp", "ico", "icns", "psd", "jp2", "tga", "svg", "dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2"]
        case .audio: ["mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "ogg", "opus", "wma", "caf", "amr", "m4b"]
        case .video: ["mp4", "mov", "m4v", "mkv", "webm", "avi", "wmv", "flv", "mpg", "mpeg", "3gp", "ts", "mts"]
        case .document: ["docx", "doc", "rtf", "rtfd", "odt", "html", "htm", "txt", "webarchive", "md"]
        case .pdf: ["pdf"]
        case .table: ["csv", "tsv", "json", "plist"]
        case .archive: ["zip", "7z", "rar", "tar", "gz", "tgz", "xz", "bz2"]
        case .slides: ["pptx", "ppt", "key"]
        case .pages: ["pages"]
        case .sheet: ["xlsx", "xls", "numbers"]
        case .book: ["epub"]
        case .font: ["ttf", "otf"]
        case .webFont: ["woff"]
        }
    }

    /// `media` is false when the converter for sound and video isn't in this copy of the app.
    public func writes(media: Bool) -> [String] {
        switch self {
        case .image: ["jpg", "png", "heic"] + (media ? ["webp"] : []) + ["pdf", "tiff", "gif", "bmp"]
        case .audio: media ? ["mp3", "m4a", "wav", "flac", "aiff", "ogg"] : ["m4a", "wav", "flac", "aiff"]
        case .video: media ? ["mp4", "mov", "gif", "mp3", "m4a", "webm", "mkv", "avi"] : ["mp4", "mov", "m4a"]
        case .document: ["pdf", "docx", "rtf", "txt", "html", "odt"]
        case .pdf: ["png", "jpg", "txt", "docx"]
        case .table: ["csv", "json"]
        case .archive: ["zip", "7z", "tgz"]
        case .slides: ["pdf", "pptx"]
        case .pages: ["pdf", "docx", "epub", "txt"]
        case .sheet: ["csv", "json", "xlsx", "pdf"]
        case .book: ["pdf", "docx", "txt", "html"]
        case .font: ["woff"]
        case .webFont: ["ttf"]
        }
    }
}

/// What every one of these files can become. Anything at all can be zipped.
public func conversions(_ extensions: [String], media: Bool) -> [String] {
    guard !extensions.isEmpty else { return [] }
    let lists = extensions.map { ext -> [String] in
        let same = ["jpeg": "jpg", "tif": "tiff", "aif": "aiff", "htm": "html"][ext.lowercased()] ?? ext.lowercased()
        return (FileKind(ext)?.writes(media: media) ?? []).filter { $0 != same }
    }
    let shared = lists[0].filter { ext in lists.allSatisfy { $0.contains(ext) } }
    return shared.contains("zip") || extensions.allSatisfy { $0.lowercased() == "zip" } ? shared : shared + ["zip"]
}

/// Rows of a CSV or TSV file. Quotes can hold commas, line breaks and doubled quotes.
public func rows(csv text: String, separator: Character = ",") -> [[String]] {
    var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false
    var rest = Array(text.replacingOccurrences(of: "\r\n", with: "\n"))[...]
    while let c = rest.popFirst() {
        if quoted {
            if c != "\"" { cell.append(c) } else if rest.first == "\"" { cell.append(c); rest.removeFirst() } else { quoted = false }
        } else if c == "\"" { quoted = true }
        else if c == separator { row.append(cell); cell = "" }
        else if c == "\n" { row.append(cell); rows.append(row); (row, cell) = ([], "") }
        else { cell.append(c) }
    }
    if !cell.isEmpty || !row.isEmpty { rows.append(row + [cell]) }
    return rows
}

public func csv(_ rows: [[String]]) -> String {
    rows.map { $0.map { $0.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : $0 }.joined(separator: ",") }.joined(separator: "\n") + "\n"
}

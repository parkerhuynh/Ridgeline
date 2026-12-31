import Foundation

/// A name nothing else in the folder has. A copy made next to its original says so, the way Finder's do.
public func freeName(_ name: String, copy: Bool = false, folder: Bool = false, taken: (String) -> Bool) -> String {
    if !copy, !taken(name) { return name }
    let dot = folder ? nil : name.lastIndex(of: ".").flatMap { $0 == name.startIndex ? nil : $0 }
    let end = dot.map { String(name[$0...]) } ?? "", base = String(name[..<(dot ?? name.endIndex)]) + (copy ? " copy" : "")
    if copy, !taken(base + end) { return base + end }
    var n = 2
    while taken("\(base) \(n)\(end)") { n += 1 }
    return "\(base) \(n)\(end)"
}

/// Whether a file could go in a folder: never into itself or something inside it.
public func fits(_ file: URL, in folder: URL) -> Bool {
    let file = file.standardizedFileURL.path, folder = folder.standardizedFileURL.path
    return folder != file && !folder.hasPrefix(file == "/" ? "/" : file + "/")
}

/// What Finder said about its windows: the folders that were open, and what was picked in them.
public func finderWindows(_ said: String) -> (folders: [URL], picked: [URL]) {
    var folders: [URL] = [], picked: [URL] = []
    for line in said.split(whereSeparator: \.isNewline) {
        let parts = line.split(separator: "\t", maxSplits: 1)
        guard parts.count == 2, let url = URL(string: String(parts[1])), url.isFileURL else { continue }
        if parts[0] == "W" { folders.append(url.standardizedFileURL) } else { picked.append(url.standardizedFileURL) }
    }
    return (folders, picked)
}

import Foundation

/// Where each thing in the Trash came from, by its name there. Finder writes it in the Trash's own .DS_Store, as a path from the top of the disk.
public func trashedFrom(_ store: Data) -> [String: String] {
    let all = [UInt8](store)
    func number(_ at: Int) -> Int? { at >= 0 && at + 4 <= all.count ? all[at..<at + 4].reduce(0) { $0 << 8 | Int($1) } : nil }
    func words(_ at: Int, _ count: Int) -> String? { count >= 0 && count < 100_000 && at + count * 2 <= all.count ? String(bytes: all[at..<at + count * 2], encoding: .utf16BigEndian) : nil }
    func block(_ list: Int, _ index: Int) -> Int? { number(list + 8 + index * 4).map { ($0 & ~0x1f) + 4 } } // its size is in the last five bits
    guard number(4) == 0x4275_6431, let root = number(8).map({ $0 + 4 }), let blocks = number(root) else { return [:] } // "Bud1"
    let contents = root + 8 + (blocks + 255) / 256 * 1024
    guard blocks < 100_000, number(contents) == 1, contents + 13 <= all.count, let index = number(contents + 9), let head = block(root, index), let first = number(head) else { return [:] }
    var folders: [String: String] = [:], names: [String: String] = [:], seen: Set<Int> = []
    func read(_ node: Int) {
        guard seen.insert(node).inserted, var at = block(root, node), let last = number(at), let count = number(at + 4) else { return }
        at += 8
        for _ in 0..<min(count, 10_000) {
            if last != 0 { if let child = number(at) { read(child) }; at += 4 }
            guard let length = number(at), let name = words(at + 4, length) else { return }
            at += 4 + length * 2
            guard let key = number(at), let kind = number(at + 4) else { return }
            at += 8
            switch kind {
            case 0x626F_6F6C: at += 1 // bool
            case 0x6C6F_6E67, 0x7368_6F72, 0x7479_7065: at += 4 // long, shor, type
            case 0x636F_6D70, 0x6475_7463: at += 8 // comp, dutc
            case 0x626C_6F62: guard let size = number(at) else { return }; at += 4 + size // blob
            case 0x7573_7472: // ustr
                guard let size = number(at), let value = words(at + 4, size) else { return }
                at += 4 + size * 2
                if key == 0x7074_624C { folders[name] = value } else if key == 0x7074_624E { names[name] = value } // ptbL, ptbN
            default: return
            }
        }
        if last != 0 { read(last) }
    }
    read(first)
    return folders.reduce(into: [:]) { $0[$1.key] = ($1.value as NSString).appendingPathComponent(names[$1.key] ?? $1.key) }
}

/// A server the way people type it: with or without smb://, or the Windows way with backslashes.
public func serverAddress(_ typed: String) -> URL? {
    var words = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\", with: "/")
    if !words.contains("://") { words = "smb://" + words.drop { $0 == "/" } }
    guard let url = URL(string: words) ?? words.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.union(CharacterSet(charactersIn: ":@"))).flatMap(URL.init), let host = url.host, !host.isEmpty else { return nil }
    return ["smb", "cifs", "afp", "nfs", "http", "https"].contains(url.scheme?.lowercased() ?? "") ? url : nil
}

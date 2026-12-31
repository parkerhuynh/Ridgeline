import Foundation

/// How warm the screen should be: 0 by day, 1 at night, changing over the half hour after sunset and before sunrise.
public func warmth(at now: Date, sunrise: Date, sunset: Date) -> Double {
    func after(_ a: Date, _ b: Date) -> Double { // seconds from b to the next a, within one day
        let gap = a.timeIntervalSince(b).truncatingRemainder(dividingBy: 86400)
        return gap < 0 ? gap + 86400 : gap
    }
    let since = after(now, sunset), night = after(sunrise, sunset)
    return since < night ? min(1, since / 1800, (night - since) / 1800) : 0
}

/// True when an address belongs to one of the sites in a list such as "youtube.com, reddit.com".
public func isBlocked(_ address: String, by list: String) -> Bool {
    guard let host = URLComponents(string: address)?.host?.lowercased() else { return false }
    return siteNames(list).contains { host == $0 || host.hasSuffix("." + $0) }
}
public func siteNames(_ list: String) -> [String] {
    list.lowercased().split { $0 == "," || $0.isWhitespace }.compactMap { part in
        let host = URLComponents(string: part.contains("://") ? String(part) : "https://" + part)?.host ?? ""
        let plain = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return plain.contains(".") ? plain : nil
    }
}

/// A link without the parts that only follow you around. nil when there's nothing to take off.
public func cleanLink(_ text: String) -> String? {
    guard !text.contains(where: \.isWhitespace), var url = URLComponents(string: text), url.scheme == "https" || url.scheme == "http", let host = url.host, let items = url.percentEncodedQueryItems else { return nil }
    let share = ["youtu.be", "youtube.com", "spotify.com", "instagram.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    let kept = items.filter { item in
        let name = item.name.lowercased()
        return !(name.hasPrefix("utm_") || ["fbclid", "gclid", "gbraid", "wbraid", "igshid", "mc_cid", "mc_eid", "msclkid", "ref_src", "ref_url"].contains(name) || (share && ["si", "igsh", "feature"].contains(name)))
    }
    guard kept.count < items.count else { return nil }
    url.percentEncodedQueryItems = kept.isEmpty ? nil : kept
    return url.string
}

/// The words of a message, which Messages mostly keeps in an old archive format instead of as plain text.
public func messageWords(_ archive: Data) -> String? {
    guard let mark = archive.range(of: Data("NSString".utf8)), let plus = archive[mark.upperBound...].firstIndex(of: 0x2B) else { return nil }
    var at = plus + 1
    func byte() -> Int? { guard at < archive.endIndex else { return nil }; defer { at += 1 }; return Int(archive[at]) }
    guard var length = byte() else { return nil }
    if length == 0x81 || length == 0x82 { // a longer length follows, smallest byte first
        let count = length == 0x81 ? 2 : 4
        length = 0
        for place in 0..<count { guard let next = byte() else { return nil }; length |= next << (8 * place) }
    }
    guard length > 0, at + length <= archive.endIndex else { return nil }
    return String(data: archive[at..<at + length], encoding: .utf8)
}

/// What each app is using, from `ps -Axo pcpu=,rss=,comm=`. Helpers count toward the app they live inside.
public struct AppUse: Equatable { public let path: String; public var cpu: Double, bytes: Double; public init(path: String, cpu: Double, bytes: Double) { (self.path, self.cpu, self.bytes) = (path, cpu, bytes) } }
public func appUse(_ ps: String) -> [AppUse] {
    var all: [String: AppUse] = [:]
    for line in ps.split(separator: "\n") {
        let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard parts.count == 3, let cpu = Double(parts[0]), let kb = Double(parts[1]), let end = parts[2].range(of: ".app/") else { continue }
        let path = parts[2][..<end.lowerBound].trimmingCharacters(in: .whitespaces) + ".app"
        all[path, default: AppUse(path: path, cpu: 0, bytes: 0)].cpu += cpu
        all[path]!.bytes += kb * 1024
    }
    return all.values.sorted { ($0.cpu, $0.bytes) > ($1.cpu, $1.bytes) }
}

/// A month as rows of seven, with nil outside it.
public func monthGrid(_ date: Date, calendar: Calendar = .current) -> [[Int?]] {
    let first = calendar.date(from: calendar.dateComponents([.year, .month], from: date))!, count = calendar.range(of: .day, in: .month, for: date)!.count
    let blank = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
    let cells: [Int?] = Array(repeating: nil, count: blank) + (1...count).map { $0 }
    let full = cells + Array(repeating: nil, count: (7 - cells.count % 7) % 7)
    return stride(from: 0, to: full.count, by: 7).map { Array(full[$0..<$0 + 7]) }
}

/// "just now", "4 min ago", "2 hr ago", or the day.
public func ago(_ date: Date, now: Date = Date()) -> String {
    let minutes = Int(now.timeIntervalSince(date) / 60)
    if minutes < 1 { return "just now" }
    if minutes < 60 { return "\(minutes) min ago" }
    if minutes < 24 * 60 { return "\(minutes / 60) hr ago" }
    return date.formatted(.dateTime.month(.abbreviated).day())
}

/// The first video call link in an invite.
public func callLink(_ text: String) -> URL? {
    let pattern = #"https://[^\s<>"']*(?:zoom\.us/(?:j|my|w)/|meet\.google\.com/|teams\.microsoft\.com/|teams\.live\.com/|facetime\.apple\.com/|webex\.com/)[^\s<>"']*"#
    return text.range(of: pattern, options: .regularExpression).flatMap { URL(string: String(text[$0]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;)>"))) }
}

/// The headings and points of a version's release notes. The lines that are only for the download page are left out.
public func news(_ notes: String) -> [(title: String, lines: [String])] {
    var parts: [(title: String, lines: [String])] = []
    for line in notes.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
        if line.hasPrefix("**"), line.hasSuffix("**"), line.count > 4 { parts.append((String(line.dropFirst(2).dropLast(2)), [])) }
        else if line.hasPrefix("- ") {
            if parts.isEmpty { parts.append(("", [])) }
            parts[parts.count - 1].lines.append(String(line.dropFirst(2)))
        }
    }
    return parts.filter { !$0.lines.isEmpty }
}

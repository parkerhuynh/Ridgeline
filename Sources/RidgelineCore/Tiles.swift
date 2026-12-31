import CoreGraphics
import Foundation

/// A widget on the desktop. It keeps its distance from the nearest edges or from the middle, so it stays in place on another screen size.
public struct Tile: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID().uuidString, kind: String
    public var screen = "" // the display it was put on, empty for the main one
    public var h = 0, v = 0 // -1 left or bottom, 0 the middle, 1 right or top
    public var x = 0.0, y = 0.0 // how far from there
    public var width = 300.0, scale = 1.0
    public var more: [String: String] = [:] // everything you changed about it, by option

    public init(_ kind: String, width: Double = 300, h: Int = 0, v: Int = 0, x: Double = 0, y: Double = 0, more: [String: String] = [:]) {
        (self.kind, self.width, self.h, self.v, self.x, self.y, self.more) = (kind, width, h, v, x, y, more)
    }

    /// Measured up from the bottom left, like the area. Never off the screen, however small that is.
    public func frame(_ size: CGSize, in area: CGRect) -> CGRect {
        let left = h < 0 ? area.minX + x : h > 0 ? area.maxX - x - size.width : area.midX + x - size.width / 2
        let low = v < 0 ? area.minY + y : v > 0 ? area.maxY - y - size.height : area.midY + y - size.height / 2
        return kept(CGRect(x: left.rounded(), y: low.rounded(), width: size.width, height: size.height), in: area)
    }

    /// Remembers a place by whichever third of the screen its middle is in.
    public mutating func put(_ frame: CGRect, in area: CGRect) {
        func side(_ at: Double, _ low: Double, _ high: Double) -> Int { at < low + (high - low) / 3 ? -1 : at > high - (high - low) / 3 ? 1 : 0 }
        h = side(frame.midX, area.minX, area.maxX)
        v = side(frame.midY, area.minY, area.maxY)
        x = h < 0 ? frame.minX - area.minX : h > 0 ? area.maxX - frame.maxX : frame.midX - area.midX
        y = v < 0 ? frame.minY - area.minY : v > 0 ? area.maxY - frame.maxY : frame.midY - area.midY
    }

    /// Saved widgets, one by one, so a damaged one doesn't take the others with it.
    public static func read(_ text: String) -> [Tile]? {
        struct Maybe: Decodable { let tile: Tile?; init(from decoder: Decoder) throws { tile = try? Tile(from: decoder) } }
        return (try? JSONDecoder().decode([Maybe].self, from: Data(text.utf8)))?.compactMap(\.tile)
    }
    public static func write(_ tiles: [Tile]) -> String { (try? JSONEncoder().encode(tiles)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]" }
}

public func kept(_ frame: CGRect, in area: CGRect) -> CGRect {
    CGRect(x: max(min(frame.minX, area.maxX - frame.width), area.minX), y: max(min(frame.minY, area.maxY - frame.height), area.minY), width: frame.width, height: frame.height)
}

/// Pulls a moving widget into line with the screen's margins and middle, and with the other widgets. `x` and `y` are where lines should show.
public func lined(_ frame: CGRect, with others: [CGRect], in area: CGRect, margin: Double = 40, reach: Double = 7) -> (frame: CGRect, x: Double?, y: Double?) {
    func pull(_ mine: [Double], _ theirs: [[Double]]) -> (by: Double, at: Double)? { // edges line up with edges, middles with middles
        zip(mine, theirs).flatMap { one, all in all.map { (by: $0 - one, at: $0) } }.filter { abs($0.by) <= reach }.min { abs($0.by) < abs($1.by) }
    }
    func edges(_ low: CGFloat, _ high: CGFloat) -> [Double] { [Double(low), Double(high)] }
    let wide: [Double] = others.flatMap { edges($0.minX, $0.maxX) }, tall: [Double] = others.flatMap { edges($0.minY, $0.maxY) }
    let across: [Double] = others.map { Double($0.midX) } + [Double(area.midX)], up: [Double] = others.map { Double($0.midY) } + [Double(area.midY)]
    let x = pull(edges(frame.minX, frame.midX) + [Double(frame.maxX)], [wide + [Double(area.minX) + margin], across, wide + [Double(area.maxX) - margin]])
    let y = pull(edges(frame.minY, frame.midY) + [Double(frame.maxY)], [tall + [Double(area.minY) + margin], up, tall + [Double(area.maxY) - margin]])
    return (frame.offsetBy(dx: x?.by ?? 0, dy: y?.by ?? 0), x?.at, y?.at)
}

/// "tokyo" is Asia/Tokyo. nil for a city macOS has no clock for.
public func zone(_ city: String) -> TimeZone? {
    let name = city.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_")
    guard !name.isEmpty else { return nil }
    return TimeZone.knownTimeZoneIdentifiers.first { $0.split(separator: "/").last?.caseInsensitiveCompare(name) == .orderedSame }.flatMap { TimeZone(identifier: $0) }
}

/// Whole days between two dates on the calendar: 0 today, 1 tomorrow, -1 yesterday.
public func daysUntil(_ date: Date, from now: Date = Date(), calendar: Calendar = .current) -> Int {
    calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
}

/// A line of a checklist. "x " in front means it's done.
public struct Checked: Equatable {
    public var done: Bool, words: String
    public static func read(_ text: String) -> [Checked] {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { $0.hasPrefix("x ") ? Checked(done: true, words: String($0.dropFirst(2))) : Checked(done: false, words: $0) }
    }
    public static func write(_ all: [Checked]) -> String { all.map { ($0.done ? "x " : "") + $0.words }.joined(separator: "\n") }
}

/// "nytimes.com/games" with https in front. Only web pages, never files or anything else.
public func siteAddress(_ typed: String) -> URL? {
    let words = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty, !words.contains(" "), let url = URL(string: words.contains("://") ? words.replacingOccurrences(of: "http://", with: "https://") : "https://" + words), url.scheme == "https", let host = url.host(), host.contains(".") else { return nil }
    return url
}

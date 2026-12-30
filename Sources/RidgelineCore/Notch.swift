import Foundation

/// How much of Claude's session and week is used, from what Claude Code hands its status line.
public struct ClaudeLimits: Equatable {
    public struct Window: Equatable {
        public let percent: Double, resets: Date
        /// Nothing is used once the window has started over.
        public func used(at now: Date) -> Double { now < resets ? percent : 0 }
    }
    public let session: Window?, week: Window?

    public init?(json: Data) {
        struct File: Decodable {
            struct Limit: Decodable { let used_percentage: Double, resets_at: Double }
            struct Limits: Decodable { let five_hour: Limit?, seven_day: Limit? }
            let rate_limits: Limits?
        }
        guard let limits = (try? JSONDecoder().decode(File.self, from: json))?.rate_limits else { return nil }
        func window(_ limit: File.Limit?) -> Window? { limit.map { Window(percent: min(max($0.used_percentage, 0), 100), resets: Date(timeIntervalSince1970: $0.resets_at)) } }
        session = window(limits.five_hour)
        week = window(limits.seven_day)
        if session == nil, week == nil { return nil }
    }
}

/// Lines like "[01:14.50] words", as seconds and words.
public func lyricLines(_ text: String) -> [(at: Double, words: String)] {
    text.split(separator: "\n").compactMap { line in
        guard line.first == "[", let end = line.firstIndex(of: "]") else { return nil }
        let time = line[line.index(after: line.startIndex)..<end].split(separator: ":")
        guard time.count == 2, let minutes = Double(time[0]), let seconds = Double(time[1]) else { return nil }
        return (minutes * 60 + seconds, line[line.index(after: end)...].trimmingCharacters(in: .whitespaces))
    }
}

/// The chosen items in order, from a setting like "Now,Notes". Names that no longer exist are dropped.
public func chosen<T: RawRepresentable & Hashable>(_ text: String) -> [T] where T.RawValue == String {
    var seen = Set<T>()
    return text.split(separator: ",").compactMap { T(rawValue: String($0)) }.filter { seen.insert($0).inserted }
}

/// Where `hdiutil attach -plist` put a disk image.
public func mountPoint(_ plist: Data) -> String? {
    let root = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]
    return (root?["system-entities"] as? [[String: Any]])?.compactMap { $0["mount-point"] as? String }.first
}

/// 494 becomes "8:14".
public func clockText(_ seconds: Double) -> String {
    let s = Int(max(seconds, 0).rounded(.up))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

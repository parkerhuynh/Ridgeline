import Foundation

// MARK: App updates

public struct Release: Equatable { public let build: String, version: String, file: URL?; public init(build: String, version: String, file: URL?) { (self.build, self.version, self.file) = (build, version, file) } }

/// The newest version in the list an app's maker keeps for its updater (an "appcast"). Test channels and other systems are left out.
public func newestRelease(_ xml: Data) -> Release? {
    final class Reader: NSObject, XMLParserDelegate {
        var all: [Release] = [], now: [String: String]?, words = ""
        func parser(_: XMLParser, didStartElement name: String, namespaceURI _: String?, qualifiedName _: String?, attributes: [String: String]) {
            words = ""
            if name == "item" { now = [:] }
            if name == "enclosure", now != nil, attributes["sparkle:os"] ?? "macos" == "macos", now?["url"] == nil, attributes["sparkle:deltaFrom"] == nil {
                now!["url"] = attributes["url"]
                for key in ["sparkle:version", "sparkle:shortVersionString"] { if let one = attributes[key] { now![key] = one } }
            }
            if name == "sparkle:deltas", now?["url"] == nil { now?["url"] = "" } // the small patches inside aren't the download
        }
        func parser(_: XMLParser, foundCharacters more: String) { words += more }
        func parser(_: XMLParser, didEndElement name: String, namespaceURI _: String?, qualifiedName _: String?) {
            if name.hasPrefix("sparkle:"), now != nil, now?[name] == nil { now![name] = words.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard name == "item", let one = now else { return }
            now = nil
            guard one["sparkle:channel"] == nil, let build = one["sparkle:version"] ?? one["sparkle:shortVersionString"] else { return }
            all.append(Release(build: build, version: one["sparkle:shortVersionString"] ?? build, file: one["url"].flatMap(URL.init)))
        }
    }
    let reader = Reader(), parser = XMLParser(data: xml)
    parser.delegate = reader
    parser.parse()
    return reader.all.max { isLater($1.build, than: $0.build) }
}

/// Compares versions of any length by their numbers: 1.10 is later than 1.9.
public func isLater(_ a: String, than b: String) -> Bool {
    func parts(_ text: String) -> [Int] { text.split { !$0.isNumber }.compactMap { Int($0) } }
    var x = parts(a), y = parts(b)
    while x.count < y.count { x.append(0) }
    while y.count < x.count { y.append(0) }
    return y.lexicographicallyPrecedes(x)
}

// MARK: Scores

public struct Game: Equatable, Identifiable {
    public enum State: Equatable { case later, live, over }
    public struct Side: Equatable { public let name: String, short: String, points: String }
    public let id: String, away: Side, home: Side, state: State, note: String, date: Date
    /// "GSW 101  LAL 99"
    public var line: String { state == .later ? "\(away.short) at \(home.short)" : "\(away.short) \(away.points)  \(home.short) \(home.points)" }
    public func has(_ teams: [String]) -> Bool { teams.isEmpty || teams.contains { team in [away, home].contains { $0.name.localizedCaseInsensitiveContains(team) || $0.short.caseInsensitiveCompare(team) == .orderedSame } } }
}

public func games(_ json: Data) -> [Game] {
    struct Board: Decodable {
        struct Event: Decodable { let id: String, date: String, competitions: [Match] }
        struct Match: Decodable { let competitors: [Team], status: Status }
        struct Team: Decodable { struct Name: Decodable { let displayName: String, abbreviation: String? }; let homeAway: String, score: String?, team: Name }
        struct Status: Decodable { struct Kind: Decodable { let state: String, shortDetail: String? }; let type: Kind }
        let events: [Event]
    }
    let style = ISO8601DateFormatter()
    return ((try? JSONDecoder().decode(Board.self, from: json))?.events ?? []).compactMap { event in
        guard let match = event.competitions.first else { return nil }
        func side(_ place: String) -> Game.Side? { match.competitors.first { $0.homeAway == place }.map { Game.Side(name: $0.team.displayName, short: $0.team.abbreviation ?? $0.team.displayName, points: $0.score ?? "") } }
        guard let home = side("home"), let away = side("away") else { return nil }
        let kind = match.status.type
        return Game(id: event.id, away: away, home: home, state: kind.state == "in" ? .live : kind.state == "post" ? .over : .later, note: kind.shortDetail ?? "",
                    date: style.date(from: event.date) ?? style.date(from: event.date.replacingOccurrences(of: "Z", with: ":00Z")) ?? .distantFuture) // some come without seconds
    }
}

// MARK: Rain

/// What the next two hours do, from an amount in millimeters for each quarter hour: "Rain in 20 minutes", or "Rain stops in 40 minutes". nil when nothing changes.
public func rainNews(_ amounts: [Double], from start: Date, now: Date, snow: Bool = false) -> (words: String, starts: Bool, minutes: Int)? {
    let step = 900.0, here = Int(now.timeIntervalSince(start) / step), word = snow ? "Snow" : "Rain"
    guard amounts.indices.contains(here) else { return nil }
    let wet = amounts[here] >= 0.1
    guard let turn = amounts.indices.first(where: { $0 > here && $0 <= here + 8 && (amounts[$0] >= 0.1) != wet }) else { return nil }
    let minutes = max(Int((start.addingTimeInterval(Double(turn) * step).timeIntervalSince(now) / 60 / 5).rounded()) * 5, 5)
    return ("\(word) \(wet ? "stops " : "")in \(minutes) minutes", !wet, minutes)
}

// MARK: Wi-Fi

public struct Checkup: Equatable {
    public var signal: Int?, router: Double?, lost = 0.0, internet: Double?, names: Double?, signIn = false // times in milliseconds
    public init(signal: Int? = nil, router: Double? = nil, lost: Double = 0, internet: Double? = nil, names: Double? = nil, signIn: Bool = false) { (self.signal, self.router, self.lost, self.internet, self.names, self.signIn) = (signal, router, lost, internet, names, signIn) }
    public enum Fix { case none, turnOn, restart, signIn, move }
    /// The first thing that's wrong, in the order the signal travels.
    public var verdict: (words: String, fix: Fix) {
        guard let signal else { return ("This Mac isn't on Wi-Fi.", .turnOn) }
        if signIn { return ("This network wants you to sign in first.", .signIn) }
        guard let router else { return ("Your Mac can't reach the router. Turning Wi-Fi off and on usually fixes that.", .restart) }
        if internet == nil && names == nil { return ("Wi-Fi is fine, but the router has no internet. Restart the router, or ask whoever runs it.", .none) }
        if names == nil { return ("The internet works, but website names aren't being found. Turning Wi-Fi off and on often helps.", .restart) }
        if signal < -75 { return ("The signal is weak here. Move closer to the router.", .move) }
        if lost > 0.05 || router > 60 { return ("The router answers slowly or not every time. Many devices may be sharing it.", .restart) }
        if (internet ?? 0) > 150 { return ("Your Wi-Fi is good. The slow part is past your router.", .none) }
        return ("Everything looks good.", .none)
    }
}
/// Average time and the part that got lost, from what `ping` prints.
public func pinged(_ text: String) -> (time: Double?, lost: Double) {
    func find(_ pattern: String) -> Double? { text.range(of: pattern, options: .regularExpression).flatMap { Double(text[$0].filter { $0.isNumber || $0 == "." }) } }
    let time = text.components(separatedBy: "stddev = ").dropFirst().first?.split(separator: "/").dropFirst().first.flatMap { Double($0) }
    return (time, (find(#"[0-9.]+% packet loss"#) ?? 100) / 100)
}

// MARK: Quick capture

/// Splits "essay outline friday 4pm" into the words and the time. No date when there's no time of day in it.
public func captured(_ text: String) -> (title: String, date: Date?) {
    let whole = NSRange(text.startIndex..., in: text)
    guard let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue), let hit = finder.matches(in: text, range: whole).first(where: { $0.date != nil }), let place = Range(hit.range, in: text), var date = hit.date else { return (text, nil) }
    // macOS answers "due January 8 at 11:59 PM" with this very moment.
    if abs(date.timeIntervalSinceNow) < 5 {
        guard let read = moments(text, sent: Date(), calendar: .current).first(where: \.timed) else { return (text, nil) }
        date = read.date
    }
    let when = text[place].lowercased()
    guard when.range(of: #"\d\s*(am|pm|a\.m|p\.m)|\d:\d\d|noon|midnight"#, options: .regularExpression) != nil else { return (text, nil) }
    var title = text.replacingCharacters(in: place, with: " ").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    title = title.replacingOccurrences(of: #"(\s+(at|on|by|for|from|is|due))+$"#, with: "", options: [.regularExpression, .caseInsensitive])
    return (title.isEmpty ? text : title, date)
}

// MARK: Startup

/// Which background helpers are switched off, from `launchctl print-disabled`.
public func switchedOff(_ text: String) -> Set<String> {
    Set(text.split(separator: "\n").compactMap { line in
        let parts = line.components(separatedBy: "\" => ")
        guard parts.count == 2, let start = parts[0].firstIndex(of: "\""), ["disabled", "true"].contains(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
        return String(parts[0][parts[0].index(after: start)...])
    })
}

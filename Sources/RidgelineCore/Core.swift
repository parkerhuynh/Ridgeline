import Foundation

/// How far a drawn ridge rises above its base, from about -1 to 1. Repeats every whole `t`, so it can scroll forever.
public func ridgeHeight(_ t: Double, seed: Double) -> Double {
    let a = t * 2 * Double.pi
    return 0.55 * sin(a * 2 + seed) + 0.3 * sin(a * 5 + seed * 2.3)
        + 0.12 * sin(a * 13 + seed * 4.1) + 0.05 * sin(a * 31 + seed)
}

public enum Sky: String, CaseIterable { case dawn = "Dawn", day = "Day", dusk = "Dusk", night = "Night" }

public func sky(at now: Date, sunrise: Date, sunset: Date) -> Sky {
    let fromRise = now.timeIntervalSince(sunrise) / 60, fromSet = now.timeIntervalSince(sunset) / 60
    if (-45..<60).contains(fromRise) { return .dawn }
    if (-60..<45).contains(fromSet) { return .dusk }
    return fromRise >= 60 && fromSet < -60 ? .day : .night
}

/// Snow codes from the World Meteorological Organization's table, which Open-Meteo uses.
public func isSnow(_ code: Int) -> Bool { (71...77).contains(code) || code == 85 || code == 86 }

/// Positions of the names that match, best first: starts with the query, then a word that does, then anywhere.
public func rank(_ query: String, in names: [String]) -> [Int] {
    let q = query.trimmingCharacters(in: .whitespaces).lowercased()
    guard !q.isEmpty else { return [] }
    let scored: [(index: Int, score: Int)] = names.enumerated().compactMap { index, name in
        let n = name.lowercased()
        if n.hasPrefix(q) { return (index, 0) }
        if n.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(q) }) { return (index, 1) }
        return n.contains(q) ? (index, 2) : nil
    }
    return scored.sorted { ($0.score, names[$0.index].count, $0.index) < ($1.score, names[$1.index].count, $1.index) }.map(\.index)
}

/// What Ridgeline shows from Podium's saved state.
public struct Podium: Equatable {
    public struct Timed: Equatable { public let title: String, date: Date }
    public var tournament: String?, daysAway = 0
    public var hours = 0.0, goal = 0.0
    public var tasks: [String] = []
    public struct Todo: Equatable, Identifiable {
        public let id: String, title: String, date: Date?, timed: Bool
        public init(id: String, title: String, date: Date?, timed: Bool) { (self.id, self.title, self.date, self.timed) = (id, title, date, timed) }
    }
    public var todos: [Todo] = [] // everything still to do, in Podium's own order
    public var finished = 0, finishedToday = 0 // tasks ticked off, ever and from today's list
    public var week = [Double](repeating: 0, count: 7) // debate hours, Monday first
    public var timed: [Timed] = []
    public var focusStart: Date?, focusLabel = ""

    private struct File: Decodable {
        struct Task: Decodable { let id: String?, title: String?, date: String?, time: String?, done: Bool?, created: Double? }
        struct Session: Decodable { let cat: String?, start: Double, end: Double }
        struct Tournament: Decodable { let name: String?, date: String? }
        struct Timer: Decodable { let start: Double, label: String? }
        struct Settings: Decodable { let weeklyGoal: Double? }
        let tasks: [Task]?, sessions: [Session]?, tourns: [Tournament]?, timer: Timer?, settings: Settings?
    }

    public init?(json: Data, now: Date = Date(), calendar: Calendar = .current) {
        guard let file = try? JSONDecoder().decode(File.self, from: json) else { return nil }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = calendar
        day.timeZone = calendar.timeZone
        day.dateFormat = "yyyy-MM-dd"
        let moment = day.copy() as! DateFormatter
        moment.dateFormat = "yyyy-MM-dd HH:mm"
        let today = calendar.startOfDay(for: now), todayText = day.string(from: now)

        let next = (file.tourns ?? []).compactMap { t in t.date.flatMap(day.date(from:)).map { (t.name ?? "your tournament", $0) } }
            .filter { $0.1 >= today }.min { $0.1 < $1.1 }
        if let next {
            tournament = next.0
            daysAway = calendar.dateComponents([.day], from: today, to: next.1).day ?? 0
        }

        // Podium's week starts on Monday.
        let sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -sinceMonday, to: today)!.timeIntervalSince1970 * 1000
        hours = (file.sessions ?? []).filter { $0.cat == "debate" && $0.start >= monday }.reduce(0) { $0 + max($1.end - $1.start, 0) } / 3_600_000
        for one in file.sessions ?? [] where one.cat == "debate" && one.start >= monday {
            let day = Int((one.start - monday) / 86_400_000)
            if week.indices.contains(day) { week[day] += max(one.end - one.start, 0) / 3_600_000 }
        }
        goal = file.settings?.weeklyGoal ?? 0
        let done = (file.tasks ?? []).filter { $0.done == true }
        (finished, finishedToday) = (done.count, done.filter { $0.date == todayText }.count)

        let open = (file.tasks ?? []).filter { $0.done != true && $0.date?.isEmpty == false && $0.date! <= todayText }
            .sorted { ($0.date!, $0.time ?? "99") < ($1.date!, $1.time ?? "99") }
        tasks = open.compactMap(\.title)
        func key(_ t: File.Task) -> (String, String, Double) { (t.date.flatMap { $0.isEmpty ? nil : $0 } ?? "9999", t.time.flatMap { $0.isEmpty ? nil : $0 } ?? "99", t.created ?? 0) }
        todos = (file.tasks ?? []).filter { $0.done != true && $0.id != nil && $0.title?.isEmpty == false }.sorted { key($0) < key($1) }.map { t in
            let at = t.time.flatMap { $0.isEmpty ? nil : $0 }.flatMap { moment.date(from: "\(t.date ?? "") \($0)") }
            return Todo(id: t.id!, title: t.title!, date: at ?? t.date.flatMap(day.date(from:)), timed: at != nil)
        }
        timed = open.filter { $0.date == todayText }.compactMap { t in
            guard let time = t.time, let date = moment.date(from: "\(todayText) \(time)") else { return nil }
            return Timed(title: t.title ?? "", date: date)
        }
        if let timer = file.timer {
            focusStart = Date(timeIntervalSince1970: timer.start / 1000)
            focusLabel = timer.label ?? ""
        }
    }
}

/// A change to Podium's list, made the way Podium makes it itself.
public enum PodiumEdit: Equatable, Sendable {
    case done(String, Bool), add(id: String, title: String, date: String, time: String)

    /// Podium's saved state with the change in it and everything else as it was. nil when that to-do is gone or the state isn't one.
    public func apply(to state: [String: Any], now: Date = Date()) -> [String: Any]? {
        guard var tasks = state["tasks"] as? [[String: Any]] else { return nil }
        let stamp = Int(now.timeIntervalSince1970 * 1000)
        switch self {
        case .done(let id, let done):
            guard let at = tasks.firstIndex(where: { $0["id"] as? String == id }) else { return nil }
            tasks[at]["done"] = done
            tasks[at]["doneAt"] = done ? stamp : NSNull()
            tasks[at]["dirty"] = true // so Podium passes it on to Google Calendar
        case .add(let id, let title, let date, let time):
            if tasks.contains(where: { $0["id"] as? String == id }) { return state }
            let kinds = ((state["settings"] as? [String: Any])?["cats"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
            tasks.append(["id": id, "title": title, "date": date, "time": time, "dur": 30, "cat": kinds.isEmpty || kinds.contains("other") ? "other" : kinds[0], "notes": "", "done": false, "nodeId": "", "created": stamp, "dirty": true])
        }
        var next = state
        next["tasks"] = tasks
        return next
    }
}

/// Rain and showers, and whether there's thunder, from the same table as `isSnow`.
public func rain(_ code: Int) -> (falling: Bool, thunder: Bool) { ((51...67).contains(code) || (80...82).contains(code) || code >= 95, code >= 95) }

/// How far through its month the moon is: 0 new, 0.25 half and growing, 0.5 full, 0.75 half and shrinking.
public func moonPhase(_ date: Date) -> Double {
    let newMoon = 947_182_440.0, month = 29.530588853 * 86400 // the new moon of 6 January 2000
    let passed = (date.timeIntervalSince1970 - newMoon) / month
    return passed - passed.rounded(.down)
}

/// True when version `a` ("0.10.0") is later than `b` ("0.9.1"). Anything that isn't a plain version is never newer.
public func isNewer(_ a: String, than b: String) -> Bool {
    guard a.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil else { return false }
    return a.compare(b, options: .numeric) == .orderedDescending
}

/// From the evening of December 31 until 3 AM.
public func isNewYear(_ date: Date, calendar: Calendar = .current) -> Bool {
    let at = calendar.dateComponents([.month, .day, .hour], from: date)
    return (at.month == 12 && at.day == 31 && at.hour! >= 17) || (at.month == 1 && at.day == 1 && at.hour! < 3)
}

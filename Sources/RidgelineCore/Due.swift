import Foundation

/// Something with a deadline, from the calendar or an email.
public struct DueItem: Codable, Equatable, Identifiable {
    public let id: String, title: String, date: Date, timed: Bool, from: String, link: URL?
    public init(id: String, title: String, date: Date, timed: Bool, from: String, link: URL?) { (self.id, self.title, self.date, self.timed, self.from, self.link) = (id, title, date, timed, from, link) }
    /// When it stops being ahead of you. Without a time it lasts all day.
    public func ends(_ calendar: Calendar = .current) -> Date { timed ? date : calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))! }
}

private let cue = #"\b(?:due(?! to\b)|deadline|submit(?:ted)?|turn(?:ed)? (?:it |this |them )?in|hand(?:ed)? (?:it |this |them )?in|rsvp|no later than|(?:register|pay|complete|respond|reply|apply|sign up)\b[^.!?\n]{0,30}\bby)\b"#

/// Whether a calendar event is something to hand in or be ready for.
public func isDue(_ title: String) -> Bool {
    title.range(of: cue + #"|\b(?:homework|hw|assignment|essay|quiz|test|exam|midterm|finals?)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
}

/// Every deadline an email names. Words like "Friday" count from the day it was sent.
public func deadlines(subject: String, body: String, sent: Date, calendar: Calendar = .current) -> [(title: String, date: Date, timed: Bool)] {
    guard let cues = try? NSRegularExpression(pattern: cue, options: .caseInsensitive) else { return [] }
    let topic = subject.replacingOccurrences(of: #"^(?:\s*(?:re|fwd?)\s*:)+\s*"#, with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespacesAndNewlines)
    var lines = [topic]
    for line in body.split(whereSeparator: \.isNewline).prefix(300) {
        let line = line.trimmingCharacters(in: .whitespaces)
        if line.range(of: #"^On .+ wrote:$|^-+ ?(?:Original|Forwarded) message"#, options: [.regularExpression, .caseInsensitive]) != nil { break } // older mail was read when it came
        if !line.hasPrefix(">") { lines.append(String(line.prefix(2000))) }
    }
    var found: [(lead: String, date: Date, timed: Bool)] = []
    for line in lines {
        let marks = cues.matches(in: line, range: NSRange(line.startIndex..., in: line)).map(\.range)
        guard !marks.isEmpty else { continue }
        for one in moments(line, sent: sent, calendar: calendar) {
            // The date follows its word closely, or comes right before it: "Friday is the deadline".
            guard let mark = marks.last(where: { $0.location <= one.place.location && one.place.location - NSMaxRange($0) <= 60 }) ?? marks.first(where: { $0.location > one.place.location && $0.location - NSMaxRange(one.place) <= 25 }),
                  one.date >= calendar.startOfDay(for: sent), one.date.timeIntervalSince(sent) < 200 * 86400, !found.contains(where: { calendar.isDate($0.date, inSameDayAs: one.date) }) else { continue }
            let before = Range(NSRange(location: 0, length: min(mark.location, one.place.location)), in: line).map { String(line[$0]) } ?? ""
            found.append((before, one.date, one.timed))
        }
    }
    let many = found.count > 1
    return found.prefix(8).map { one in
        let lead = (one.lead.components(separatedBy: CharacterSet(charactersIn: ".!?")).last ?? "").replacingOccurrences(of: #"\s+(?:is|are|will be|must be|should be|to be)\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ":-–—•*,()")))
        let own = many && (1...8).contains(lead.split(separator: " ").count) && lead.count > 3
        return (own ? lead : topic.isEmpty ? "Something" : topic, one.date, one.timed)
    }
}

/// The days a line names, in order, each with its time if there is one next to it. macOS has a finder for this, but it reads everything as if it were written now.
private func moments(_ line: String, sent: Date, calendar: Calendar) -> [(place: NSRange, date: Date, timed: Bool)] {
    let month = #"(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?"#, week = #"(?:(?:sun|mon|tues|wednes|thurs|fri|satur)day|mon|tues?|thur?s?|fri)"#
    let day = #"(\d{1,2})(?:st|nd|rd|th)?\b"#, year = #"(?:,?\s+(20\d\d)\b)?"#
    // 1-3 January 8, 2027   4-6 8 January 2027   7-9 1/8/27   10-12 2027-01-08   13 Friday, tomorrow
    let days = "\\b(?:\(week),?\\s+)?(?:\(month)\\s+\(day)\(year)|\(day)\\s+(?:of\\s+)?\(month)\(year)|(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d\\d))?\\b|(20\\d\\d)-(\\d\\d)-(\\d\\d)\\b)(?:,?\\s*\\(?\(week)\\b\\)?)?|\\b(\(week)|today|tonight|tomorrow)\\b"
    let hours = #"\b(\d{1,2})(?::(\d\d))?\s*([ap])\.?m\b|\b(noon|midnight)\b|\b([01]?\d|2[0-3]):(\d\d)\b"#
    guard let dayFinder = try? NSRegularExpression(pattern: days, options: .caseInsensitive), let hourFinder = try? NSRegularExpression(pattern: hours, options: .caseInsensitive) else { return [] }
    func part(_ hit: NSTextCheckingResult, _ at: Int) -> String? { Range(hit.range(at: at), in: line).map { line[$0].lowercased() } }
    let whole = NSRange(line.startIndex..., in: line), start = calendar.startOfDay(for: sent), named = dayFinder.matches(in: line, range: whole), clocks = hourFinder.matches(in: line, range: whole)

    func on(_ hit: NSTextCheckingResult) -> Date? {
        if let word = part(hit, 13) {
            if word == "today" || word == "tonight" { return start }
            if word == "tomorrow" { return calendar.date(byAdding: .day, value: 1, to: start) }
            guard let at = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].firstIndex(of: String(word.prefix(3))) else { return nil }
            return calendar.date(byAdding: .day, value: (at + 8 - calendar.component(.weekday, from: start)) % 7, to: start)
        }
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let first = part(hit, 1) != nil ? (1, 2, 3) : part(hit, 5) != nil ? (5, 4, 6) : part(hit, 7) != nil ? (7, 8, 9) : (11, 12, 10)
        guard let m = part(hit, first.0).flatMap({ name in names.firstIndex(of: String(name.prefix(3))).map { $0 + 1 } ?? Int(name) }), let d = part(hit, first.1).flatMap({ Int($0) }), (1...12).contains(m), (1...31).contains(d) else { return nil }
        func date(_ year: Int) -> Date? { calendar.date(from: DateComponents(year: year, month: m, day: d)) }
        if let y = part(hit, first.2).flatMap({ Int($0) }) { return date(y < 100 ? y + 2000 : y) }
        // Without a year it's this year's, or next year's once that is long over.
        let now = calendar.component(.year, from: start)
        return date(now).flatMap { $0 < start.addingTimeInterval(-60 * 86400) ? date(now + 1) : $0 }
    }
    func at(_ hit: NSTextCheckingResult, on day: Date) -> Date? {
        if let word = part(hit, 4) { return calendar.date(bySettingHour: word == "noon" ? 12 : 23, minute: word == "noon" ? 0 : 59, second: 0, of: day) }
        guard let hour = (part(hit, 1) ?? part(hit, 5)).flatMap({ Int($0) }) else { return nil }
        let half = part(hit, 3)
        guard half == nil || (1...12).contains(hour) else { return nil }
        return calendar.date(bySettingHour: half.map { hour % 12 + ($0 == "p" ? 12 : 0) } ?? hour, minute: (part(hit, 2) ?? part(hit, 6)).flatMap { Int($0) } ?? 0, second: 0, of: day)
    }
    if named.isEmpty { return clocks.compactMap { hit in at(hit, on: start).map { (hit.range, $0, true) } } } // "due at 5 PM" means that day
    return named.enumerated().compactMap { n, hit in
        guard let day = on(hit) else { return nil }
        let from = n == 0 ? 0 : NSMaxRange(named[n - 1].range), to = n + 1 < named.count ? named[n + 1].range.location : NSMaxRange(whole), end = NSMaxRange(hit.range)
        let clock = clocks.first { $0.range.location >= end && $0.range.location - end <= 20 && NSMaxRange($0.range) <= to } ?? clocks.last { $0.range.location >= from && NSMaxRange($0.range) <= hit.range.location && hit.range.location - NSMaxRange($0.range) <= 12 }
        if let clock, let date = at(clock, on: day) { return (hit.range, date, true) }
        return (hit.range, day, false)
    }
}

public enum Nudge: String { case before, last }
/// Which reminder is due by now: from 5 PM the day before, then an hour ahead, or at 8 AM for something without a time.
public func nudge(_ item: DueItem, now: Date, calendar: Calendar = .current) -> Nudge? {
    guard now < item.ends(calendar) else { return nil }
    let day = calendar.startOfDay(for: item.date)
    if now >= (item.timed ? item.date.addingTimeInterval(-3600) : calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day)!) { return .last }
    return now >= calendar.date(bySettingHour: 17, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: -1, to: day)!)! ? .before : nil
}

/// Soonest first. The same thing from the calendar and an email shows once, as the calendar has it.
public func merged(_ calendarItems: [DueItem], _ mail: [DueItem], calendar: Calendar = .current) -> [DueItem] {
    func words(_ s: String) -> Set<String> { Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)).subtracting(["due", "the", "a", "is", "for", "your", "assignment"]) }
    var all: [DueItem] = []
    for one in calendarItems + mail {
        let mine = words(one.title)
        if !all.contains(where: { let theirs = words($0.title); return calendar.isDate($0.date, inSameDayAs: one.date) && !mine.isEmpty && !theirs.isEmpty && (mine.isSubset(of: theirs) || theirs.isSubset(of: mine)) }) { all.append(one) }
    }
    return all.sorted { ($0.date, $0.title) < ($1.date, $1.title) }
}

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
    guard let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue), let cues = try? NSRegularExpression(pattern: cue, options: .caseInsensitive) else { return [] }
    let topic = subject.replacingOccurrences(of: #"^(?:\s*(?:re|fwd?)\s*:)+\s*"#, with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespacesAndNewlines)
    var lines = [topic]
    for line in body.split(whereSeparator: \.isNewline).prefix(300) {
        let line = line.trimmingCharacters(in: .whitespaces)
        if line.range(of: #"^On .+ wrote:$|^-+ ?(?:Original|Forwarded) message"#, options: [.regularExpression, .caseInsensitive]) != nil { break } // older mail was read when it came
        if !line.hasPrefix(">") { lines.append(line) }
    }
    var found: [(lead: String, date: Date, timed: Bool)] = []
    for line in lines {
        let whole = NSRange(line.startIndex..., in: line), marks = cues.matches(in: line, range: whole).map(\.range)
        guard !marks.isEmpty else { continue }
        for hit in finder.matches(in: line, range: whole) {
            // The date follows its word closely, or comes right before it: "Friday is the deadline".
            guard let raw = hit.date, let place = Range(hit.range, in: line),
                  let mark = marks.last(where: { $0.location <= hit.range.location && hit.range.location - NSMaxRange($0) <= 60 }) ?? marks.first(where: { $0.location > hit.range.location && $0.location - NSMaxRange(hit.range) <= 25 }) else { continue }
            let when = line[place].lowercased(), timed = when.range(of: #"\d\s*(am|pm|a\.m|p\.m)|\d:\d\d|noon|midnight"#, options: .regularExpression) != nil
            guard let date = settled(raw, when, sent: sent, calendar: calendar), date >= calendar.startOfDay(for: sent), date.timeIntervalSince(sent) < 200 * 86400, !found.contains(where: { calendar.isDate($0.date, inSameDayAs: date) }) else { continue }
            let before = Range(NSRange(location: 0, length: min(mark.location, hit.range.location)), in: line).map { String(line[$0]) } ?? ""
            found.append((before, timed ? date : calendar.startOfDay(for: date), timed))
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

/// macOS reads dates as if they were written now. This moves them to when the email was.
private func settled(_ date: Date, _ words: String, sent: Date, calendar: Calendar) -> Date? {
    let time = calendar.dateComponents([.hour, .minute], from: date), day = calendar.startOfDay(for: sent)
    func on(_ day: Date) -> Date? { calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day) }
    if words.range(of: #"\b(?:19|20)\d\d\b"#, options: .regularExpression) != nil { return date }
    if words.contains("tomorrow") { return calendar.date(byAdding: .day, value: 1, to: day).flatMap(on) }
    if words.contains("today") || words.contains("tonight") { return on(day) }
    let named = words.range(of: #"\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b|\d\s*/\s*\d|\d(?:st|nd|rd|th)\b"#, options: .regularExpression) != nil
    if !named {
        guard let at = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].firstIndex(where: { words.range(of: "\\b\($0)[a-z]*\\b", options: .regularExpression) != nil }) else { return on(day) } // only a time
        return calendar.nextDate(after: day.addingTimeInterval(-1), matching: DateComponents(weekday: at + 1), matchingPolicy: .nextTime).flatMap(on)
    }
    // No year was written, so it's the first one that isn't already over.
    var parts = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
    parts.year = calendar.component(.year, from: sent)
    guard let this = calendar.date(from: parts) else { return nil }
    if this >= day.addingTimeInterval(-60 * 86400) { return this } // a deadline just past stays past
    parts.year! += 1
    return calendar.date(from: parts)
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

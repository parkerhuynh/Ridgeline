import Foundation

public enum Leaving: Equatable { case notYet, beside, open, now, over }
/// What the notch shows, by the seconds left until you should go.
public func leaving(_ left: Double) -> Leaving { left > 1800 ? .notYet : left > 900 ? .beside : left > 0 ? .open : left > -600 ? .now : .over }

/// "Leave in 12 min" or "Leave now".
public func leaveWords(_ left: Double) -> String { left <= 0 ? "Leave now" : "Leave in \(Int((left / 60).rounded(.up))) min" }

/// Seconds until the travel time is asked for again: rarely while there's time, more often as it gets close.
public func nextLook(_ left: Double) -> Double { min(max(left / 4, 120), 1200) }

/// Why the time to leave moved, or when you'd arrive.
public func whyLeave(travel: Double, first: Double, start: Date) -> String {
    let more = Int(((travel - first) / 60).rounded())
    return more >= 2 ? "\(more) min more than at first" : more <= -2 ? "\(-more) min less than at first" : "There by \(start.formatted(date: .omitted, time: .shortened))"
}

/// Whether a place someone typed is an address and not a room or a call: a number and then a street, or a ZIP code after a state.
// shortcut: knows American streets, add other countries' when someone needs them. Places picked from Calendar's own list work anywhere
public func isStreet(_ text: String) -> Bool {
    text.range(of: #"\b\d+[A-Za-z]?\s+(?:[\p{L}\d.'-]+\s+){1,5}(?:st|street|ave|avenue|rd|road|blvd|boulevard|dr|drive|ln|lane|way|ct|court|pl|place|hwy|highway|pkwy|parkway|cir|circle|ter|terrace|sq|square)\b|\b[A-Z]{2}\s+\d{5}\b"#, options: [.regularExpression, .caseInsensitive]) != nil
}

/// Which night it is, once bedtime has come and until five hours after. Bedtime is in minutes after midnight.
public func night(_ now: Date, bedtime: Int, calendar: Calendar = .current) -> Date? {
    let today = calendar.startOfDay(for: now)
    return [0, -1].lazy.compactMap { calendar.date(byAdding: .day, value: $0, to: today) }.first { day in
        guard let start = calendar.date(bySettingHour: bedtime / 60 % 24, minute: bedtime % 60, second: 0, of: day) else { return false }
        return now >= start && now < start.addingTimeInterval(5 * 3600)
    }
}
/// "One thing", "Two things".
public func things(_ count: Int) -> String { (["Nothing", "One", "Two", "Three", "Four", "Five", "Six"].dropFirst(count).first ?? "\(count)") + (count == 0 ? "" : count == 1 ? " thing" : " things") }

/// A route turned so it runs left to right and fits the space, with y going down. Few enough points to draw quickly.
public func laidOut(_ route: [(x: Double, y: Double)], width: Double, height: Double) -> [(x: Double, y: Double)] {
    guard let first = route.first, let last = route.last, route.count > 1 else { return [] }
    let turn = -atan2(last.y - first.y, last.x - first.x), c = cos(turn), s = sin(turn), step = max(route.count / 150, 1)
    var points: [(x: Double, y: Double)] = []
    for (at, p) in route.enumerated() where at % step == 0 || at == route.count - 1 {
        let dx = p.x - first.x, dy = p.y - first.y
        points.append((x: dx * c - dy * s, y: dx * s + dy * c))
    }
    let left = points.map(\.x).min()!, wide = points.map(\.x).max()! - left, top = points.map(\.y).min()!, tall = points.map(\.y).max()! - top
    guard wide > 0 else { return [] }
    let scale = min(width / wide, tall > 0 ? height / tall : .infinity)
    return points.map { (x: ($0.x - left) * scale + (width - wide * scale) / 2, y: ($0.y - top) * scale + (height - tall * scale) / 2) }
}

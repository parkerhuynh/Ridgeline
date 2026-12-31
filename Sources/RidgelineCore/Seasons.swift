import Foundation

/// The days the mountain dresses up for.
public enum Season: String, CaseIterable {
    case newYear = "New Year's Eve", lunar = "Lunar New Year", valentine = "Valentine's Day", patrick = "St. Patrick's Day", spring = "Spring", fourth = "Fourth of July",
         diwali = "Diwali", halloween = "Halloween", thanksgiving = "Thanksgiving", christmas = "Christmas"

    /// The name of its switch in Settings.
    public var key: String { self == .newYear ? "newYear" : "season" + rawValue.filter(\.isLetter) }

    public var about: String {
        switch self {
        case .newYear: "Fireworks over the peak, from the evening of December 31 until 3 AM"
        case .lunar: "Lanterns rise for the first five days"
        case .valentine: "Rose petals on the wind, February 14"
        case .patrick: "A green aurora, March 17"
        case .spring: "Blossoms, for the first two weeks"
        case .fourth: "Fireworks from 8 in the evening, July 4"
        case .diwali: "Lamps along the ridge and fireworks in the evening"
        case .halloween: "Bats cross an orange moon, October 28 to 31"
        case .thanksgiving: "Autumn leaves, from the day before"
        case .christmas: "Lights on the ridge and slow snow, December 18 to 26"
        }
    }
}

/// Diwali follows the moon in a way no calendar on the Mac works out, so its days are listed.
/// shortcut: runs out after 2030, add the next years then.
private let diwali = [2026: (11, 8), 2027: (10, 29), 2028: (10, 17), 2029: (11, 5), 2030: (10, 26)]

/// What to dress up for right now, if anything.
public func season(_ date: Date, calendar: Calendar = .current) -> Season? {
    let at = calendar.dateComponents([.year, .month, .day, .hour, .weekday], from: date)
    guard let year = at.year, let month = at.month, let day = at.day, let hour = at.hour, let weekday = at.weekday else { return nil }
    if isNewYear(date, calendar: calendar) { return .newYear }
    var chinese = Calendar(identifier: .chinese)
    chinese.timeZone = calendar.timeZone
    let moon = chinese.dateComponents([.month, .day], from: date)
    if month < 3, moon.month == 1, moon.isLeapMonth != true, (moon.day ?? 9) <= 5 { return .lunar }
    if let (m, d) = diwali[year], m == month, d == day { return .diwali }
    switch (month, day) {
    case (2, 14): return .valentine
    case (3, 17): return .patrick
    case (3, 20...31), (4, 1...3): return .spring
    case (7, 4): return hour >= 20 ? .fourth : nil
    case (10, 28...31): return .halloween
    case (12, 18...26): return .christmas
    case (11, 21...28):
        let thursday = day + 5 - weekday // of this week, where Sunday is 1
        return thursday >= 22 && thursday <= 28 && (day == thursday || day == thursday - 1) ? .thanksgiving : nil
    default: return nil
    }
}

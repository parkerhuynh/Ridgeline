import Foundation

/// The mountains to choose from. Each is a photo, a cutout and the edge below.
public enum Peak: String, CaseIterable {
    case first = "Southern Alps", fuji = "Fuji", matterhorn = "Matterhorn", halfDome = "Half Dome"
    public var file: String { self == .first ? "" : "-" + rawValue.lowercased().replacingOccurrences(of: " ", with: "") }
    /// The top edge of the mountain, every 8 points across a 1440 by 900 picture, measured from its top.
    public var edge: [Double] { edges[self] ?? edges[.first]! }
}

/// The edge of the mountain that's showing, and where its top is.
public var ridgeHeights = Peak.first.edge
public var summit: Double { Double(ridgeHeights.indices.min { ridgeHeights[$0] < ridgeHeights[$1] }!) * 8 }

private let edges: [Peak: [Double]] = [.first: [
    616, 616, 616, 615, 615, 618, 618, 618, 617, 621, 622, 622, 621, 620, 616, 612, 610, 606, 601, 600,
    599, 594, 586, 570, 553, 541, 533, 525, 518, 509, 505, 501, 498, 492, 483, 479, 477, 474, 471, 468,
    466, 464, 464, 461, 463, 463, 460, 460, 460, 461, 459, 444, 436, 428, 414, 403, 394, 385, 376, 365,
    357, 350, 346, 343, 339, 331, 322, 315, 311, 307, 303, 302, 300, 296, 292, 289, 285, 278, 273, 268,
    263, 258, 254, 248, 242, 239, 245, 251, 253, 248, 244, 242, 243, 243, 237, 235, 232, 230, 224, 219,
    216, 221, 231, 239, 245, 254, 265, 275, 283, 289, 297, 306, 314, 320, 326, 333, 340, 346, 356, 367,
    372, 378, 383, 387, 393, 400, 408, 412, 414, 417, 419, 421, 423, 424, 424, 422, 419, 424, 428, 434,
    441, 446, 452, 450, 450, 451, 452, 456, 460, 464, 467, 467, 469, 474, 481, 482, 487, 495, 503, 511,
    519, 526, 535, 542, 550, 552, 552, 555, 552, 546, 542, 536, 531, 530, 529, 527, 530, 532, 534, 536,
    533,
], // more peaks
]

public func ridgeY(_ x: Double) -> Double {
    let at = min(max(x / 8, 0), Double(ridgeHeights.count - 1)), low = Int(at), high = min(low + 1, ridgeHeights.count - 1)
    return ridgeHeights[low] + (ridgeHeights[high] - ridgeHeights[low]) * (at - Double(low))
}

/// How far across the ridge a moment is, 0 to 1. nil outside the hours shown.
public func dayProgress(_ date: Date, from startHour: Int, to endHour: Int, calendar: Calendar = .current) -> Double? {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    let hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    guard endHour > startHour, hour >= Double(startHour), hour <= Double(endHour) else { return nil }
    return (hour - Double(startHour)) / Double(endHour - startHour)
}

/// How long the climber takes to reach the tent.
public enum Pace: String, CaseIterable { case day = "A day", week = "A week", month = "A month" }

/// How far the climber is, 0 to 1: through the hours you're up, today or in every day of the week (from Monday) or month.
public func climbed(_ date: Date, pace: Pace, from startHour: Int, to endHour: Int, calendar: Calendar = .current) -> Double {
    let early = calendar.component(.hour, from: date) < startHour
    let today = dayProgress(date, from: startHour, to: endHour, calendar: calendar) ?? (early ? 0 : 1)
    switch pace {
    case .day: return today
    case .week: return (Double((calendar.component(.weekday, from: date) + 5) % 7) + today) / 7
    case .month: return (Double(calendar.component(.day, from: date) - 1) + today) / Double(calendar.range(of: .day, in: .month, for: date)?.count ?? 30)
    }
}

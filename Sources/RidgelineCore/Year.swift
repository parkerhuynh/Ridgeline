import Foundation

/// The four seasons at camp.
public enum Year: String, CaseIterable {
    case winter = "Winter", spring = "Spring", summer = "Summer", autumn = "Autumn"

    /// By whole months, the way the weather services count them. Below the equator it's the other way around.
    public init(_ date: Date, south: Bool = false, calendar: Calendar = .current) {
        let month = calendar.component(.month, from: date) % 12 // December is 0
        self = Self.allCases[(month / 3 + (south ? 2 : 0)) % 4]
    }
}

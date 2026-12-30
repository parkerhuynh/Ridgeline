import AppKit

/// Every setting, with its starting value. The Settings window and the rest of the app share these names.
enum Prefs {
    static let store = UserDefaults.standard

    static let start: [String: Any] = [
        "wall": Wall.mountain.rawValue, "sky": followSun, "snow": "When it snows", "rain": "When it rains", "moonPhase": true, "snowAmount": 0.5,
        "aurora": "On the lock screen at night", "stars": true, "moon": true, "mist": true, "city": "",
        "ridge": true, "ridgeStart": 7, "ridgeEnd": 23, "ridgeEvents": true, "ridgeColor": "#fff1dc", "climber": true, "flag": true,
        "clockDesktop": false, "clockBehind": true, "clockSeconds": false, "clock24": false, "clockDate": true,
        "clockFont": "Clean", "clockWeight": "Medium", "clockSize": 290.0, "clockHeight": 207.0, "clockOpacity": 0.86, "clockColor": "#e9eff7",
        "podium": true, "closet": true, "vantage": true, "media": true,
        "focus": true, "focusMinutes": 60.0, "focusSky": true, "focusHides": true,
        "dock": true, "dockGrey": false, "dockClear": true, "dockExtras": true, "dockAway": false, "fade": true, "autoUpdate": true, "hideWidgets": true, "keepWindows": false,
        "snapKeys": true, "snapDrag": true,
        "away": true, "awayMinutes": 5.0, "lockPicture": true, "pauseOnBattery": true,
    ]

    static let followSun = "Follow the sun"

    static func on(_ key: String) -> Bool { store.bool(forKey: key) }
    static func text(_ key: String) -> String { store.string(forKey: key) ?? "" }
    static func number(_ key: String) -> Double { store.double(forKey: key) }
}

extension NSColor {
    convenience init(hex: String, alpha: CGFloat = 1) {
        let value = Int(hex.dropFirst(), radix: 16) ?? 0
        self.init(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: alpha)
    }
}

func cgColor(_ hex: String, _ alpha: CGFloat = 1) -> CGColor { NSColor(hex: hex, alpha: alpha).cgColor }

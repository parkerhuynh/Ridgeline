import AppKit
import RidgelineCore

/// Every setting, with its starting value. The Settings window and the rest of the app share these names.
enum Prefs {
    static let store = UserDefaults.standard

    static let start: [String: Any] = [
        "wall": Wall.mountain.rawValue, "peak": Peak.first.rawValue, "wildlife": true, "sky": followSun, "snow": "When it snows", "rain": "When it rains", "moonPhase": true, "snowAmount": 0.5,
        "aurora": "On the lock screen at night", "stars": true, "moon": true, "mist": true, "newYear": true, "findMe": true, "city": "",
        "ridge": true, "ridgeStart": 7, "ridgeEnd": 23, "ridgeEvents": true, "ridgeColor": "#fff1dc", "climber": true, "trail": true, "climbPace": Pace.day.rawValue, "tentFiles": true, "flag": true,
        "dog": true, "dogName": "Juniper", "dogBreed": "Husky", "dogCoat": "Gray", "campSeason": "The real one", "outfitSeason": true, "jacket": Wear.jackets[0], "pack": Wear.packs[0], "hat": Wear.hats[0],
        "campLights": true, "campHammock": true, "campTelescope": false, "campRadio": false, "visitors": true, "snowballs": true, "prints": true, "shelter": true,
        "clockDesktop": false, "clockBehind": true, "clockSeconds": false, "clock24": false, "clockDate": true,
        "clockFont": "Clean", "clockWeight": "Medium", "clockSize": 290.0, "clockHeight": 207.0, "clockOpacity": 0.86, "clockColor": "#e9eff7",
        "focus": true, "focusMinutes": 60.0, "focusSky": true, "focusLook": "Northern lights", "focusHides": true,
        "dock": true, "dockIcons": "See-through", "dockExtras": true, "dockAway": false, "dockPeek": true, "barLook": "Dark", "plainTime": true, "tidy": false, "barHides": false, "tidyArranged": true, "tidyShows": "When I click the dot", "tidyHides": "After 10 seconds", "tidyMark": "Dot", "tidySpace": "Apple's",
        "lamps": true, "fog": true, "star": true, "autoUpdate": true, "hideWidgets": true, "keepWindows": false,
        "menuIcon": true, "notch": true, "notchPanels": "Now,Day,To do,Due,Timer,Notes,Files,Claude,Mirror", "notchLeft": "Song", "notchRight": "Claude session",
        "notchOpens": "When I click it", "notchKey": true, "notchColor": "#ffe3b8", "notchCorner": 28.0, "phoneSync": false, "phoneSeen": false, "notchSongs": false, "notchPages": true, "notchLyrics": false,
        "micKey": true, "micLight": true, "installImages": true, "installBins": false, "cleanMinutes": 2.0, "prepMinutes": 8.0,
        "voice": true, "voiceName": false, "voiceMemo": true, "voiceGoOn": true, "voiceInterrupt": true, "voiceSmart": true, "voiceGeorge": true, "voiceOnly": true, "voiceGmail": true, "voicePlayer": "Spotify",
        "snapKeys": true, "snapDrag": true, "switcher": true, "clips": true, "cleanLinks": false, "glowCharge": true, "glowLow": true, "levels": true, "night": true, "nightNow": false, "nightAmount": 0.5, "safeQuit": false,
        "block": true, "blockApps": "", "blockSites": "", "lockApps": false, "lockedApps": "", "lockAfter": 5.0,
        "notices": true, "noticeLine": true, "noticesCleared": 0.0, "searchAll": true, "plainFind": true, "leave": true, "leaveBy": "Drive", "nightCheck": true, "bedtime": 1380.0, "wheel": true, "wheelActs": Act.first.map(\.rawValue).joined(separator: ","), "sayPods": true, "saySoon": true, "sayLoads": true,
        "controlsKey": true, "healthKey": true, "widgetsKey": true, "tilesMove": true, "noticesKey": true,
        "appUpdates": true, "translateKey": true, "captureKey": true, "emojiKey": true, "snippets": true, "side": true, "dropSend": true, "sayRain": true, "scoreLeagues": "NBA,NFL", "scoreTeams": "",
        "drowse": true, "drowseMinutes": 30.0, "drowseOffer": true, "quitEmpty": false, "dockHides": false, "wheelFlip": false, "clipClears": false, "clipMinutes": 5.0,
        "seasonLunarNewYear": true, "seasonValentinesDay": true, "seasonStPatricksDay": true, "seasonSpring": true, "seasonFourthofJuly": true, "seasonDiwali": true, "seasonHalloween": true, "seasonThanksgiving": true, "seasonChristmas": true,
        "realStars": true, "lastLight": true, "wind": true, "fireBattery": true, "flight": true, "pullTimer": true, "holdKeys": true, "holdSeconds": 0.7, "park": true, "stickies": true, "sayDone": true, "slidePanels": true, "clearControls": true,
        "dim": false, "dimAmount": 0.55, "parkKey": true, "stickyKey": true,
        "talk": true, "talkKey": Talk.keys[0], "talkPolish": true, "due": true, "dueAddress": "", "dueCalendars": "", "dueBefore": true, "dueLast": true,
        "lockWidgets": true, "lockNext": true, "lockHours": true, "lockWeather": true, "lockBattery": true, "lockNews": true,
        "captionKey": true, "captionFrom": "", "captionTo": "", "captionBoth": false, "captionHears": "The Mac", "captionSize": 26.0, "captionLines": 2.0, "captionBack": "Soft shade", "captionPlace": "",
        "lockClock": true, "ownFiles": true, "filesLook": "Icons", "filesOrder": "Name", "filesFlipped": false, "recentsOrder": "Date", "recentsFlipped": false, "filesHidden": false, "filesPinned": "", "ownControls": true, "away": true, "awayMinutes": 5.0, "lockPicture": true, "pauseOnBattery": true, "gameMode": true,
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

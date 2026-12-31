import AppKit
import VantageCore

/// Things Vantage does to other apps. All need the user's permission to control the Mac.
enum ScreenActions {
    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &v) == .success ? v : nil
    }

    private static func element(_ v: CFTypeRef?) -> AXUIElement? {
        guard let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    private static func frontApp() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return nil }
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 0.5) // a frozen app must not freeze Vantage
        return e
    }

    /// Presses the button, link or menu that best matches a spoken name.
    /// Reports whether one was found, and where to click if it would not respond to a press.
    static func press(_ label: String, done: @escaping (_ found: Bool, _ clickAt: CGPoint?) -> Void) {
        guard let app = frontApp() else { done(false, nil); return }
        DispatchQueue.global(qos: .userInitiated).async {
            // Some apps only describe their contents once asked to.
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            let pressable: Set<String> = ["AXButton", "AXLink", "AXMenuItem", "AXMenuBarItem", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXTextField", "AXCell", "AXRow"]
            let wanted = label.lowercased(), deadline = Date().addingTimeInterval(2.5)
            var queue: [(AXUIElement, AXUIElement?)] = [value(app, kAXFocusedWindowAttribute), value(app, kAXMenuBarAttribute)].compactMap { element($0) }.map { ($0, nil) }
            var best: (score: Int, element: AXUIElement)?
            var i = 0
            while i < queue.count, i < 5000, Date() < deadline, best?.score != 3 {
                let (e, parent) = queue[i]
                i += 1
                let role = value(e, kAXRoleAttribute) as? String ?? ""
                let target = pressable.contains(role) ? e : parent
                if let target {
                    for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
                        guard let text = (value(e, name) as? String)?.lowercased(), !text.isEmpty, text.count < 200 else { continue }
                        let score = text == wanted ? 3 : text.hasPrefix(wanted) ? 2 : text.contains(wanted) ? 1 : 0
                        if score > best?.score ?? 0 { best = (score, target) }
                    }
                }
                for child in value(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { queue.append((child, target)) }
            }
            var spot: CGPoint?
            if let e = best?.element, AXUIElementPerformAction(e, kAXPressAction as CFString) != .success, let f = WindowGrabber.frame(of: e) {
                spot = CGPoint(x: f.midX, y: f.midY)
            }
            DispatchQueue.main.async { done(best != nil, spot) }
        }
    }

    /// Whether the user is in a box that takes text.
    /// `waking` asks apps such as Chrome to describe their contents first, which can take them a moment.
    static func inTextBox(waking: Bool = false, _ done: @escaping (Bool) -> Void) {
        guard let app = frontApp() else { done(false); return }
        DispatchQueue.global(qos: .userInitiated).async {
            if waking { AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) }
            let role = element(value(app, kAXFocusedUIElementAttribute)).flatMap { value($0, kAXRoleAttribute) as? String } ?? ""
            DispatchQueue.main.async { done(["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role)) }
        }
    }

    static func selectedText() -> String? {
        guard let app = frontApp(), let focused = element(value(app, kAXFocusedUIElementAttribute)) else { return nil }
        return value(focused, kAXSelectedTextAttribute) as? String
    }

    /// The character right before the cursor, where the app tells.
    static func letterBefore() -> Character? {
        guard let app = frontApp(), let focused = element(value(app, kAXFocusedUIElementAttribute)), let at = value(focused, kAXSelectedTextRangeAttribute), CFGetTypeID(at) == AXValueGetTypeID() else { return nil }
        var range = CFRange(), found: CFTypeRef?
        guard AXValueGetValue(at as! AXValue, .cfRange, &range), range.location > 0 else { return nil }
        range = CFRange(location: range.location - 1, length: 1)
        guard let ask = AXValueCreate(.cfRange, &range), AXUIElementCopyParameterizedAttributeValue(focused, kAXStringForRangeParameterizedAttribute as CFString, ask, &found) == .success else { return nil }
        return (found as? String)?.last
    }

    static func place(_ place: Order.Place) -> Bool {
        guard let app = frontApp() else {
            guard let own = NSApp.mainWindow, place == .minimized else { return false }
            own.miniaturize(nil)
            return true
        }
        guard let window = element(value(app, kAXFocusedWindowAttribute)), let area = WindowGrabber.area() else { return false }
        switch place {
        case .minimized: return AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
        case .closed: return element(value(window, kAXCloseButtonAttribute)).map { AXUIElementPerformAction($0, kAXPressAction as CFString) == .success } ?? false
        case .full: WindowGrabber.set(window, area)
        case .left: WindowGrabber.set(window, CGRect(x: area.minX, y: area.minY, width: area.width / 2, height: area.height))
        case .right: WindowGrabber.set(window, CGRect(x: area.midX, y: area.minY, width: area.width / 2, height: area.height))
        }
        return true
    }

    // MARK: Keyboard

    static func key(_ name: String) {
        let c = CGEventFlags.maskCommand
        let keys: [String: (CGKeyCode, CGEventFlags)] = [
            "enter": (36, []), "return": (36, []), "escape": (53, []), "tab": (48, []), "space": (49, []), "delete": (51, []), "backspace": (51, []),
            "up": (126, []), "down": (125, []), "left": (123, []), "right": (124, []),
            "copy": (8, c), "paste": (9, c), "cut": (7, c), "undo": (6, c), "redo": (6, [c, .maskShift]), "select all": (0, c), "save": (1, c), "find": (3, c),
            "new tab": (17, c), "close tab": (13, c), "go back": (33, c), "go forward": (30, c), "refresh": (15, c), "zoom in": (24, c), "zoom out": (27, c), "switch app": (48, c),
        ]
        guard let (code, flags) = keys[name] else { return }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
        guard name == "switch app" else { return }
        // The app switcher opens the app when Command comes back up.
        let release = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: false)
        release?.flags = []
        release?.post(tap: .cghidEventTap)
    }

    /// `app` gets the keys itself, so they cannot end up anywhere else.
    static func type(_ text: String, to app: pid_t? = nil) {
        for character in text { // one at a time: apps drop long bursts
            let units = Array(String(character).utf16)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                if let app { event?.postToPid(app) } else { event?.post(tap: .cghidEventTap) }
            }
        }
    }

    static func key(_ code: CGKeyCode, _ flags: CGEventFlags, to app: pid_t) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.postToPid(app)
        }
    }

    static func media(_ media: Order.Media) {
        let code = [Order.Media.playPause: 16, .next: 17, .previous: 18][media]!
        for state in [0xA, 0xB] { // down, up
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)), timestamp: 0, windowNumber: 0,
                               context: nil, subtype: 8, data1: code << 16 | state << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    // MARK: Apps

    /// Opens a new, empty note in TextEdit, which saves it as it is typed. nil when that is not allowed.
    static func newNote() async -> NSRunningApplication? {
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let file = URL.documentsDirectory.appending(path: "Ridgeline note \(time.string(from: Date())).txt")
        guard let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit"),
              (try? Data().write(to: file, options: .withoutOverwriting)) != nil else { return nil }
        return try? await NSWorkspace.shared.open([file], withApplicationAt: editor, configuration: .init())
    }

    static func findApp(_ spoken: String) -> URL? {
        func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let wanted = plain(spoken), files = FileManager.default
        guard !wanted.isEmpty else { return nil }
        let folders = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/System/Library/CoreServices", NSHomeDirectory() + "/Applications"]
        var apps: [URL] = []
        for folder in folders {
            for item in (try? files.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? [] {
                if item.pathExtension == "app" { apps.append(item) } else if folder == "/Applications", item.hasDirectoryPath {
                    apps += ((try? files.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "app" }
                }
            }
        }
        let named = apps.map { ($0, plain($0.deletingPathExtension().lastPathComponent)) }
        // "Chrome" should find Google Chrome, and the shortest name is the likeliest meaning.
        return (named.first { $0.1 == wanted } ?? named.filter { $0.1.contains(wanted) }.min { $0.1.count < $1.1.count })?.0
    }
}

import AppKit
import IOKit.pwr_mgt

/// What the app in front is doing with the screen: filling it, playing something, or needing the space beside the notch.
@MainActor enum Front {
    /// A game or a video fills the screen, so everything that can wait does.
    private(set) static var quiet = false
    private(set) static var fills = false

    /// Looks again. Returns true when a game or a video has just begun or ended.
    static func look() -> Bool {
        let app = NSWorkspace.shared.frontmostApplication
        fills = isFull(app)
        let next = fills && Prefs.on("gameMode") && (isGame(app) || playing)
        defer { quiet = next }
        return next != quiet
    }

    private static let spaces = hidden("CGSCopyManagedDisplaySpaces", in: "PrivateFrameworks/SkyLight.framework/SkyLight", as: (@convention(c) (Int32) -> Unmanaged<CFArray>?).self)
    private static let connection = hidden("CGSMainConnectionID", in: "PrivateFrameworks/SkyLight.framework/SkyLight", as: (@convention(c) () -> Int32).self)

    /// A full-screen Space on any screen, or a game's window that covers one without having a Space of its own.
    private static func isFull(_ app: NSRunningApplication?) -> Bool {
        if let connection, let all = spaces?(connection())?.takeRetainedValue() as? [[String: Any]], all.contains(where: { ($0["Current Space"] as? [String: Any])?["type"] as? Int == 4 }) { return true }
        guard let app, app.processIdentifier != getpid(), app.bundleIdentifier != "com.apple.finder", isGame(app) || playing else { return false }
        let sizes = NSScreen.screens.map(\.frame.size), open = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return open.contains { one in
            guard one[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier, let bounds = one[kCGWindowBounds as String] as? NSDictionary, let area = CGRect(dictionaryRepresentation: bounds) else { return false }
            return sizes.contains(area.size)
        }
    }

    private static var games: [String: Bool] = [:]
    private static func isGame(_ app: NSRunningApplication?) -> Bool {
        guard let place = app?.bundleURL ?? app?.executableURL else { return false }
        if let known = games[place.path] { return known }
        let about = Bundle(url: place)?.infoDictionary ?? [:]
        let game = (about["LSApplicationCategoryType"] as? String)?.contains("games") == true || about["LSSupportsGameMode"] as? Bool == true || about["GCSupportsGameMode"] as? Bool == true || place.path.contains("/steamapps/")
        games[place.path] = game
        return game
    }

    /// Something other than Ridgeline keeps the screen from sleeping, the way every video player does.
    // shortcut: an app that keeps the Mac awake all day makes any full-screen app count as a video, tell them apart if that bothers anyone
    private static var playing: Bool {
        var all: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&all) == kIOReturnSuccess, let held = all?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        return held.contains { pid, holds in pid.int32Value != getpid() && holds.contains { ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"].contains($0[kIOPMAssertionTypeKey] as? String ?? "") } }
    }

    // MARK: Beside the notch

    private static var menus: [CGRect] = [], reading = false

    /// The front app's menus and every icon at the top, in the notch's screen, measured from its left edge.
    static func bar(on screen: NSScreen) -> [ClosedRange<CGFloat>] {
        readMenus()
        let top = (NSScreen.screens.first?.frame.maxY ?? 0) - screen.frame.maxY, area = CGRect(x: screen.frame.minX, y: top, width: screen.frame.width, height: 40)
        let icons = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { one -> CGRect? in
            guard one[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.statusWindow)), one[kCGWindowOwnerPID as String] as? pid_t != getpid(), let bounds = one[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width < 320, frame.height < 60 else { return nil }
            return frame
        }
        return (icons + menus).filter { $0.width > 0 && $0.minY < area.maxY && area.minX <= $0.minX && $0.maxX <= area.maxX && $0.minY >= area.minY - 1 }.map { $0.minX - area.minX...$0.maxX - area.minX }
    }

    /// Asked for away from the main thread, because an app that hangs would hold everything up.
    private static func readMenus() {
        guard Snapper.allowed, !reading, let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return }
        let pid = app.processIdentifier
        reading = true
        Task {
            menus = await Task.detached { frames(pid) }.value
            reading = false
        }
    }
    nonisolated private static func frames(_ pid: pid_t) -> [CGRect] {
        func read(_ element: AXUIElement, _ name: String) -> CFTypeRef? { var value: CFTypeRef?; return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let bar = read(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        return (read(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? []).compactMap { item in
            guard let at = read(item, kAXPositionAttribute), let size = read(item, kAXSizeAttribute), CFGetTypeID(at) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
            var frame = CGRect.zero
            AXValueGetValue(at as! AXValue, .cgPoint, &frame.origin)
            AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
            return frame
        }
    }
}

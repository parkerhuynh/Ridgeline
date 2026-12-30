import AppKit
import IOKit.pwr_mgt

/// The wallpaper: behind the desktop icons, on every Space.
final class WallpaperWindow: NSWindow {
    let stage = Stage()
    private let bars = [CALayer(), CALayer()], barHeight: CGFloat, areas: [CGRect]

    init(screen: NSScreen) {
        barHeight = screen.frame.maxY - screen.visibleFrame.maxY
        // Either side of the notch, measured from this screen's own corner. Without a notch, both are the whole width.
        let sides = [screen.auxiliaryTopLeftArea, screen.auxiliaryTopRightArea].compactMap { $0?.offsetBy(dx: -screen.frame.minX, dy: 0) }
        let whole = CGRect(x: 0, y: 0, width: screen.frame.width, height: 0)
        areas = sides.count == 2 && sides.allSatisfy { $0.width > 10 } ? sides : [whole, whole]
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        canHide = false // "Hide Others" should leave the desktop alone
        backgroundColor = .black
        contentView = host(stage, screen)
        bars.forEach { contentView?.layer?.addSublayer($0) }
        setFrame(screen.frame, display: true)
        orderFront(nil)
    }

    /// The glass behind Apple's menu bar. The bar itself, and everything in it, is untouched.
    /// `menusEnd` and `iconsStart` are where its words stop and its icons begin, when known.
    func setBar(_ style: String, menusEnd: CGFloat?, iconsStart: CGFloat?) {
        let notch = areas[0] != areas[1], width = frame.width
        let right = notch ? max((iconsStart ?? areas[1].minX + 16) - 12, areas[1].minX + 4) : (iconsStart ?? width / 2) - 12
        let left = min((menusEnd ?? .infinity) + 12, notch ? areas[0].maxX - 4 : right - 8)
        let spans: [(from: CGFloat, to: CGFloat)] = [(6, left), (right, width - 6)]
        for (bar, span) in zip(bars, spans) {
            let long = max(span.to - span.from, 0)
            bar.isHidden = style == "None" || barHeight < 10 || long < 20
            bar.frame = CGRect(x: span.from, y: frame.height - barHeight + 3, width: long, height: max(barHeight - 6, 0))
            bar.cornerRadius = bar.frame.height / 2
            bar.backgroundColor = style == "Dark" ? cgColor("#05080d", 0.62) : CGColor(gray: 1, alpha: 0.13)
            bar.borderColor = CGColor(gray: 1, alpha: style == "Dark" ? 0.12 : 0.24)
            bar.borderWidth = 0.75
        }
    }
}

/// Where the menu bar's words end and its icons begin.
enum MenuBar {
    /// The leftmost icon. Needs no permission: only positions are read.
    static func iconsStart(_ screen: NSScreen) -> CGFloat? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.compactMap { window -> CGFloat? in
            guard window[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.statusWindow)),
                  let at = window[kCGWindowBounds as String] as? NSDictionary, let box = CGRect(dictionaryRepresentation: at),
                  box.minY < 5, box.height < 60, box.width > 4, box.width < 500, box.midX > screen.frame.width * 0.35, box.maxX <= screen.frame.width + 1 else { return nil }
            return box.minX
        }.min()
    }

    /// Only known with Accessibility permission, which is never asked for just for this.
    static func menusEnd() -> CGFloat? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.menuBarOwningApplication else { return nil }
        func read(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
        }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.2) // a frozen app must not freeze this one
        guard let bar = read(element, kAXMenuBarAttribute), let last = (read(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement])?.last,
              let place = read(last, kAXPositionAttribute), let extent = read(last, kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(place as! AXValue, .cgPoint, &point)
        AXValueGetValue(extent as! AXValue, .cgSize, &size)
        return size.width > 0 ? point.x + size.width : nil
    }
}

private func host(_ stage: Stage, _ screen: NSScreen) -> NSView {
    let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
    view.layer = CALayer()
    view.wantsLayer = true
    stage.fill(screen.frame.size, scale: screen.backingScaleFactor)
    view.layer?.addSublayer(stage.root)
    return view
}

private final class AwayWindow: NSWindow {
    let stage = Stage()
    override var canBecomeKey: Bool { true }

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .black
        acceptsMouseMovedEvents = true
        contentView = host(stage, screen)
        setFrame(screen.frame, display: true)
    }
}

/// The full-screen clock that appears when you step away. Any key, click or real movement closes it.
@MainActor final class Away {
    private var windows: [AwayWindow] = [], monitors: [Any] = [], shownAt = Date(), moved: CGFloat = 0
    var stages: [Stage] { windows.map(\.stage) }
    var isShown: Bool { !windows.isEmpty }

    func show() {
        guard !isShown else { return }
        windows = NSScreen.screens.map(AwayWindow.init)
        shownAt = Date()
        moved = 0
        NSApp.activate(ignoringOtherApps: true)
        windows.forEach { $0.orderFrontRegardless() }
        windows.first?.makeKey()
        NSCursor.setHiddenUntilMouseMoves(true)
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
        if let inside = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] in self?.touched($0); return nil }) { monitors.append(inside) }
        if let outside = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] in self?.touched($0) }) { monitors.append(outside) }
    }

    private func touched(_ event: NSEvent) {
        guard Date().timeIntervalSince(shownAt) > 0.6 else { return }
        if event.type == .mouseMoved {
            moved += abs(event.deltaX) + abs(event.deltaY)
            if moved < 12 { return } // a bumped desk doesn't count
        }
        close()
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        windows.forEach { $0.close() }
        windows = []
        NSApp.hide(nil) // gives the keyboard back to the app you were in
        NSApp.unhideWithoutActivation()
    }

    /// Seconds since the last key, click or movement, or 0 while a video or call is keeping the screen on.
    static var idleSeconds: Double {
        var states: Unmanaged<CFDictionary>?
        if IOPMCopyAssertionsStatus(&states) == kIOReturnSuccess, let on = states?.takeRetainedValue() as? [String: Int],
           (on["PreventUserIdleDisplaySleep"] ?? 0) + (on["NoDisplaySleepAssertion"] ?? 0) > 0 { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
}

/// Keeps the picture behind Apple's own lock screen matching the wallpaper, and puts yours back afterwards.
@MainActor enum LockPicture {
    private static let folder = Pictures.ownPhoto.deletingLastPathComponent().appendingPathComponent("lock")
    private static let saved = "pictureBefore"
    private static var last: Scenery?

    static func match(_ scenery: Scenery) {
        guard scenery != last, let screen = NSScreen.screens.first else { return }
        last = scenery
        let workspace = NSWorkspace.shared
        if let now = workspace.desktopImageURL(for: screen), !now.path.hasPrefix(folder.path) { Prefs.store.set(now.path, forKey: saved) }
        let scale = screen.backingScaleFactor, size = CGSize(width: screen.frame.width * scale, height: screen.frame.height * scale)
        guard let picture = Stage.still(scenery, size: size),
              let jpeg = NSBitmapImageRep(cgImage: picture).representation(using: .jpeg, properties: [.compressionFactor: 0.92]) else { return }
        // A new name each time, because macOS doesn't notice when a picture changes under the same one.
        let old = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let file = folder.appendingPathComponent("\(UUID().uuidString).jpg")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try jpeg.write(to: file)
            for screen in NSScreen.screens { try workspace.setDesktopImageURL(file, for: screen) }
            old.forEach { try? FileManager.default.removeItem(at: $0) }
        } catch { NSLog("The lock screen picture could not be changed: \(error.localizedDescription)") }
    }

    static func restore() {
        last = nil
        guard let path = Prefs.store.string(forKey: saved), FileManager.default.fileExists(atPath: path) else { return }
        for screen in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: path), for: screen) }
        Prefs.store.removeObject(forKey: saved)
    }
}

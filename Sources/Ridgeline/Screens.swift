import AppKit
import IOKit.pwr_mgt
import SwiftUI

/// The wallpaper: behind the desktop icons, on every Space.
final class WallpaperWindow: NSWindow {
    let stage = Stage()
    private let fade = CAGradientLayer(), solid = CALayer()

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        canHide = false // "Hide Others" should leave the desktop alone
        backgroundColor = .black
        contentView = host(stage, screen)
        fade.frame = CGRect(x: 0, y: screen.frame.height - 96, width: screen.frame.width, height: 96)
        fade.colors = [cgColor("#010308", 0.82), cgColor("#010308", 0.5), cgColor("#010308", 0)]
        fade.locations = [0, 0.34, 1]
        fade.startPoint = CGPoint(x: 0.5, y: 1)
        fade.endPoint = CGPoint(x: 0.5, y: 0)
        contentView?.layer?.addSublayer(fade)
        solid.frame = CGRect(x: 0, y: screen.visibleFrame.maxY - screen.frame.minY, width: screen.frame.width, height: screen.frame.maxY - screen.visibleFrame.maxY)
        solid.backgroundColor = .black
        contentView?.layer?.addSublayer(solid)
        setFrame(screen.frame, display: true)
        orderFront(nil)
    }

    /// The sky darkens softly behind Apple's menu bar, which is otherwise untouched.
    func setBar(_ look: String) { fade.isHidden = look != "Dark"; solid.isHidden = look != "Solid" }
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

    func show<V: View>(_ widgets: V?) {
        guard !isShown else { return }
        windows = NSScreen.screens.map(AwayWindow.init)
        if let widgets, let first = windows.first?.contentView {
            let row = NSHostingView(rootView: widgets)
            row.frame = first.bounds
            first.addSubview(row)
        }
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

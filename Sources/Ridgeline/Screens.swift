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
        setFrame(screen.frame, display: true) // it's shown once there's something on it
    }

    private var hidden: DispatchWorkItem?
    /// Off screen for a while, not just for the moment it takes to look at another window.
    func rest(_ on: Bool) {
        guard on != (hidden != nil) else { return }
        hidden?.cancel()
        hidden = nil
        guard on else { return stage.setAway(false) }
        let work = DispatchWorkItem { [weak self] in self?.stage.setAway(true) }
        hidden = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    /// The sky darkens softly behind Apple's menu bar, which is otherwise untouched.
    func setBar(_ look: String) { fade.isHidden = look != "Dark"; solid.isHidden = look != "Solid" }
}

private func host(_ stage: Stage, _ screen: NSScreen) -> NSView {
    let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
    view.layer = CALayer()
    view.wantsLayer = true
    stage.fill(screen.frame.size, scale: screen.backingScaleFactor)
    stage.covered = max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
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

/// Your own clock on Apple's lock screen: the locked scene drawn over it, with holes where the password box and the icons at the top are. It never takes a click or a key.
@MainActor final class LockClock {
    private var windows: [(window: NSWindow, stage: Stage)] = []
    var stages: [Stage] { windows.map(\.stage) }
    static var locked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

    func show() {
        guard windows.isEmpty, Prefs.on("lockClock"), Prefs.on("lockPicture") else { return } // the holes show Apple's picture, so the two have to match
        for screen in NSScreen.screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false), stage = Stage()
            window.isReleasedWhenClosed = false
            window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.canBecomeVisibleWithoutLogin = true
            window.ignoresMouseEvents = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            let view = host(stage, screen), mask = CALayer()
            mask.frame = CGRect(origin: .zero, size: screen.frame.size)
            mask.contents = Self.holes(screen.frame.size)
            view.layer?.mask = mask
            window.contentView = view
            window.setFrame(screen.frame, display: true)
            window.alphaValue = 0
            window.orderFrontRegardless()
            Self.lift(window)
            NSAnimationContext.runAnimationGroup { $0.duration = 0.5; window.animator().alphaValue = 1 }
            windows.append((window, stage))
        }
    }

    func hide() {
        let last = windows
        windows = []
        for (window, _) in last { NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; window.animator().alphaValue = 0 }) { window.close() } }
    }

    /// Clear around the picture, name and password at the bottom, and the icons at the top right.
    private static func holes(_ size: CGSize) -> CGImage? {
        let part = 0.25, wide = Int(size.width * part), high = Int(size.height * part)
        guard let c = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let fade = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 0.72, 1]) else { return nil }
        c.setFillColor(CGColor(gray: 0, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: wide, height: high))
        c.setBlendMode(.destinationOut)
        c.scaleBy(x: part, y: part)
        for (x, y, across, up) in [(size.width / 2, 120.0, 330.0, 250.0), (size.width, size.height, 420, 48)] {
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.scaleBy(x: across, y: up)
            c.drawRadialGradient(fade, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
            c.restoreGState()
        }
        return c.makeImage()
    }

    /// macOS keeps the lock screen in a space of its own, above every ordinary window. This one goes in a space above that.
    private static func lift(_ window: NSWindow) {
        typealias Main = @convention(c) () -> Int32
        typealias Make = @convention(c) (Int32, Int32, Int32) -> Int32
        typealias Level = @convention(c) (Int32, Int32, Int32) -> Void
        typealias Show = @convention(c) (Int32, CFArray) -> Void
        typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Void
        let sky = "PrivateFrameworks/SkyLight.framework/SkyLight"
        guard let main = hidden("SLSMainConnectionID", in: sky, as: Main.self), let make = hidden("SLSSpaceCreate", in: sky, as: Make.self), let level = hidden("SLSSpaceSetAbsoluteLevel", in: sky, as: Level.self),
              let show = hidden("SLSShowSpaces", in: sky, as: Show.self), let add = hidden("SLSSpaceAddWindowsAndRemoveFromSpaces", in: sky, as: Add.self) else { return NSLog("This macOS has no space above the lock screen") }
        if space == 0 {
            space = make(main(), 1, 0)
            level(main(), space, 400)
        }
        show(main(), [NSNumber(value: space)] as CFArray)
        add(main(), space, [NSNumber(value: window.windowNumber)] as CFArray, 7)
    }
    private static var space: Int32 = 0
}

/// Keeps the picture behind Apple's own lock screen matching the wallpaper, and puts yours back afterwards.
@MainActor enum LockPicture {
    private static let folder = Pictures.ownPhoto.deletingLastPathComponent().appendingPathComponent("lock")
    private static let saved = "pictureBefore"
    private static var last: Scenery?

    static func match(_ scenery: Scenery) {
        guard scenery != last else { return }
        last = scenery
        // Drawing it takes a good part of a second, so it waits until things have settled, such as after opening.
        soon?.cancel()
        let next = DispatchWorkItem { MainActor.assumeIsolated { autoreleasepool { draw(scenery) }; Pictures.tidySoon() } }
        soon = next
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: next)
    }
    private static var soon: DispatchWorkItem?

    private static func draw(_ scenery: Scenery) {
        guard let screen = NSScreen.screens.first else { return }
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
        soon?.cancel()
        guard let path = Prefs.store.string(forKey: saved), FileManager.default.fileExists(atPath: path) else { return }
        for screen in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: path), for: screen) }
        Prefs.store.removeObject(forKey: saved)
    }
}

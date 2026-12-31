import ApplicationServices
import Carbon.HIToolbox
import RidgelineCore
import SwiftUI

/// Shortcuts that work in every app. macOS needs no permission for these.
@MainActor enum HotKeys {
    private static var actions: [UInt32: () -> Void] = [:], releases: [UInt32: () -> Void] = [:], refs: [UInt32: EventHotKeyRef] = [:], listening = false

    /// Returns false when macOS won't give the shortcut out.
    @discardableResult static func set(_ id: UInt32, _ key: Int, _ modifiers: Int, released: (() -> Void)? = nil, _ action: @escaping () -> Void) -> Bool {
        if !listening {
            listening = true
            let kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var pressed = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                let id = pressed.id, up = GetEventKind(event) == UInt32(kEventHotKeyReleased)
                MainActor.assumeIsolated { up ? HotKeys.releases[id]?() : HotKeys.actions[id]?() }
                return noErr
            }, kinds.count, kinds, nil, nil)
        }
        clear(id)
        var ref: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x5249_4447, id: id), GetApplicationEventTarget(), 0, &ref) == noErr else { return false }
        refs[id] = ref
        actions[id] = action
        releases[id] = released
        return true
    }

    /// Whether another app has this shortcut as well. Asking for it alone only works when nobody holds it, so Ridgeline lets go of its own for that moment.
    static func isShared(_ id: UInt32, _ key: Int, _ modifiers: Int) -> Bool {
        let held = refs.removeValue(forKey: id)
        if let held { UnregisterEventHotKey(held) }
        let name = EventHotKeyID(signature: 0x5249_4447, id: id)
        var ref: EventHotKeyRef?
        let answer = RegisterEventHotKey(UInt32(key), UInt32(modifiers), name, GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        if held != nil, RegisterEventHotKey(UInt32(key), UInt32(modifiers), name, GetApplicationEventTarget(), 0, &ref) == noErr { refs[id] = ref }
        return answer == OSStatus(eventHotKeyExistsErr)
    }

    static func clear(_ id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        actions[id] = nil
        releases[id] = nil
    }
}

extension Snap {
    /// Rectangle's own shortcuts, to begin with.
    var keys: Keys {
        switch self {
        case .leftHalf: Keys(kVK_LeftArrow, "←")
        case .rightHalf: Keys(kVK_RightArrow, "→")
        case .topHalf: Keys(kVK_UpArrow, "↑")
        case .bottomHalf: Keys(kVK_DownArrow, "↓")
        case .topLeft: Keys(kVK_ANSI_U, "U")
        case .topRight: Keys(kVK_ANSI_I, "I")
        case .bottomLeft: Keys(kVK_ANSI_J, "J")
        case .bottomRight: Keys(kVK_ANSI_K, "K")
        case .firstThird: Keys(kVK_ANSI_D, "D")
        case .centerThird: Keys(kVK_ANSI_F, "F")
        case .lastThird: Keys(kVK_ANSI_G, "G")
        case .firstTwoThirds: Keys(kVK_ANSI_E, "E")
        case .centerTwoThirds: Keys(kVK_ANSI_R, "R")
        case .lastTwoThirds: Keys(kVK_ANSI_T, "T")
        case .maximize: Keys(kVK_Return, "↩")
        case .maximizeHeight: Keys(kVK_UpArrow, controlKey | optionKey | shiftKey, "↑")
        case .center: Keys(kVK_ANSI_C, "C")
        case .larger: Keys(kVK_ANSI_Equal, "=")
        case .smaller: Keys(kVK_ANSI_Minus, "-")
        case .restore: Keys(kVK_Delete, "⌫")
        case .previousDisplay: Keys(kVK_LeftArrow, controlKey | optionKey | cmdKey, "←")
        case .nextDisplay: Keys(kVK_RightArrow, controlKey | optionKey | cmdKey, "→")
        }
    }
}

/// Another app's window. macOS only lets Ridgeline read or move one with Accessibility permission.
struct AppWindow: Hashable {
    let element: AXUIElement

    static func == (a: Self, b: Self) -> Bool { CFEqual(a.element, b.element) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }

    static var front: AppWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() || NSApp.keyWindow?.level == .normal else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.5)
        return child(element, kAXFocusedWindowAttribute) ?? child(element, kAXMainWindowAttribute)
    }

    static func under(_ point: CGPoint) -> AppWindow? {
        let everything = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(everything, 0.25)
        var hit: AXUIElement?, pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(everything, Float(point.x), Float(point.y), &hit) == .success, let hit,
              AXUIElementGetPid(hit, &pid) == .success, pid != getpid() else { return nil }
        AXUIElementSetMessagingTimeout(hit, 0.25)
        return value(hit, kAXRoleAttribute) as? String == kAXWindowRole ? AppWindow(element: hit) : child(hit, kAXWindowAttribute)
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var found: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &found) == .success ? found : nil
    }
    private static func child(_ element: AXUIElement, _ name: String) -> AppWindow? {
        guard let found = value(element, name), CFGetTypeID(found) == AXUIElementGetTypeID() else { return nil }
        let window = found as! AXUIElement
        AXUIElementSetMessagingTimeout(window, 0.5)
        return AppWindow(element: window)
    }

    var isFullScreen: Bool { Self.value(element, "AXFullScreen") as? Bool ?? false }

    var frame: CGRect? {
        guard let at = Self.value(element, kAXPositionAttribute), let area = Self.value(element, kAXSizeAttribute),
              CFGetTypeID(at) == AXValueGetTypeID(), CFGetTypeID(area) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(at as! AXValue, .cgPoint, &origin), AXValueGetValue(area as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private func set(_ origin: CGPoint) {
        var origin = origin
        if let value = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value) }
    }
    func set(_ size: CGSize) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value) }
    }

    /// Returns where the window ended up: some have a smallest size, or only fit whole lines of text.
    func move(to frame: CGRect, in area: CGRect) -> CGRect? {
        // Chrome and others slide slowly, and land wrong, while this is on for them.
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        let app = AXUIElementCreateApplication(pid), slow = "AXEnhancedUserInterface"
        AXUIElementSetMessagingTimeout(app, 0.5)
        let wasSlow = Self.value(app, slow) as? Bool ?? false
        if wasSlow { AXUIElementSetAttributeValue(app, slow as CFString, kCFBooleanFalse) }
        defer { if wasSlow { AXUIElementSetAttributeValue(app, slow as CFString, kCFBooleanTrue) } }
        // macOS trims a window to the screen it is on, so the size goes in before and after the move.
        set(frame.size)
        set(frame.origin)
        set(frame.size)
        guard let now = self.frame, now.width > frame.width + 1 || now.height > frame.height + 1 else { return self.frame }
        set(CGPoint(x: max(area.minX, min(frame.minX, area.maxX - now.width)), y: max(area.minY, min(frame.minY, area.maxY - now.height))))
        return self.frame
    }
}

/// Moves windows with Rectangle's shortcuts, or by dragging them to the edge of the screen.
@MainActor final class Snapper {
    private struct Past { var original: CGRect, placed: CGRect, last: Snap, step: Int }
    private var past: [AppWindow: Past] = [:]
    private var monitor: Any?
    private var atEdge = false // dragging without the permission, to say so at an edge
    private var held: (window: AppWindow, start: CGRect, moving: Bool)?, looked = false, target: (snap: Snap, screen: NSScreen)?
    private lazy var ghost = makeGhost()

    static var allowed: Bool { AXIsProcessTrusted() }
    static func ask() { Task { @MainActor in Permissions.ask(.accessibility) } }
    /// Two apps answering the same shortcut would fight over the window.
    static var rival: NSRunningApplication? { NSWorkspace.shared.runningApplications.first { ["com.knollsoft.Rectangle", "com.knollsoft.Hookshot", "com.crowdcafe.windowmagnet"].contains($0.bundleIdentifier) } }
    static var rivalIsOpen: Bool { rival != nil }

    // MARK: What's in the way

    var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }, park: (AppWindow, CGRect) -> Void = { _, _ in }
    private var parks = false, rests: DispatchWorkItem? // held at the right edge a moment longer, to park it there
    private var told: Set<String> = []
    /// Once per reason, so it never nags.
    private func tell(_ words: String, _ button: String, _ action: @escaping () -> Void) { if told.insert(words).inserted { say(words, button, action) } }

    /// Safe to call often.
    func match() {
        let rival = Self.rival, free = rival == nil, keys = free && Prefs.on("snapKeys"), drag = free && Prefs.on("snapDrag")
        if let rival, Prefs.on("snapKeys") || Prefs.on("snapDrag") {
            let name = rival.localizedName ?? "Another app"
            tell("\(name) is open, so it's moving your windows", "Quit It") { rival.terminate() }
        }
        for (index, snap) in Snap.allCases.enumerated() { Shortcuts.shared.match(UInt32(100 + index), snap.rawValue, keys) { [weak self] in self?.press(snap) } }
        if drag, monitor == nil {
            // Watching the pointer needs no permission; looking at the window under it does.
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in self?.pointer(event.type) }
        } else if !drag, let old = monitor {
            NSEvent.removeMonitor(old)
            monitor = nil
            letGo()
        }
    }

    // MARK: Shortcuts

    func press(_ snap: Snap) {
        guard Permissions.accessibility.state == .on else { return Self.ask() }
        guard let window = AppWindow.front, !window.isFullScreen, let now = window.frame, let screen = screen(of: now) else { return say("There's no window in front to move", nil, nil) }
        let known = past[window], untouched = known.map { same($0.placed, now) } ?? false
        switch snap {
        case .restore:
            guard let known else { return NSSound.beep() }
            _ = window.move(to: known.original, in: area(screen))
            past[window] = nil
        case .previousDisplay, .nextDisplay:
            let screens = NSScreen.screens.sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
            guard screens.count > 1, let at = screens.firstIndex(of: screen) else { return NSSound.beep() }
            let other = screens[(at + (snap == .nextDisplay ? 1 : screens.count - 1)) % screens.count]
            let full = untouched && known?.last == .maximize
            place(window, from: now, full ? .maximize : .center, on: other, keep: untouched)
        default:
            place(window, from: now, snap, on: screen, step: untouched && known?.last == snap ? known!.step + 1 : 0, keep: untouched)
        }
    }

    private func place(_ window: AppWindow, from now: CGRect, _ snap: Snap, on screen: NSScreen, step: Int = 0, keep: Bool) {
        let area = area(screen)
        guard let frame = snap.frame(for: now, in: area, step: step), let landed = window.move(to: frame, in: area) else { return }
        if past.count > 200 { past = past.filter { $0.key.frame != nil } } // windows that have closed
        past[window] = Past(original: keep ? past[window]?.original ?? now : now, placed: landed, last: snap, step: step)
    }

    // MARK: Dragging

    private func pointer(_ kind: NSEvent.EventType) {
        let point = flipped(NSEvent.mouseLocation)
        switch kind {
        case .leftMouseDown: letGo(); atEdge = false
        case .leftMouseDragged:
            if atEdge, let screen = NSScreen.screens.first(where: { flipped($0.frame).insetBy(dx: -1, dy: -1).contains(point) }), snapArea(at: point, on: flipped(screen.frame), before: nil) != nil {
                atEdge = false
                tell("Ridgeline can't move windows yet", "Turn On") { Self.ask() }
            }
            if !looked {
                looked = true
                guard Self.allowed else { atEdge = true; return }
                guard let window = AppWindow.under(point), !window.isFullScreen, let frame = window.frame else { return }
                held = (window, frame, false)
            }
            guard let held else { return }
            let screen = NSScreen.screens.first { flipped($0.frame).insetBy(dx: -1, dy: -1).contains(point) }
            let snap = screen.flatMap { snapArea(at: point, on: flipped($0.frame), before: target?.snap) }
            if !held.moving {
                // Only ask the other app where its window is when the answer matters, since this runs many times a second.
                guard snap != nil || past[held.window] != nil, let now = held.window.frame, now.origin != held.start.origin else { return }
                guard abs(now.width - held.start.width) < 2, abs(now.height - held.start.height) < 2 else { self.held = nil; return } // resizing
                self.held?.moving = true
                if let known = past.removeValue(forKey: held.window), same(known.placed, held.start) { held.window.set(known.original.size) } // pulled out of place, so it gets its size back
            }
            if let snap, let screen { aim(snap, screen) } else { target = nil; unpark(); ghost.orderOut(nil) }
        case .leftMouseUp:
            if let held, held.moving, parks { park(held.window, held.start) } else if let held, held.moving, let target, let now = held.window.frame {
                place(held.window, from: CGRect(origin: held.start.origin, size: now.size), target.snap, on: target.screen, keep: false)
            }
            letGo()
        default: break
        }
    }

    private func unpark() { rests?.cancel(); parks = false }
    private func letGo() {
        unpark()
        held = nil
        looked = false
        target = nil
        ghost.orderOut(nil)
    }

    private func aim(_ snap: Snap, _ screen: NSScreen) {
        if let target, target.snap == snap, target.screen == screen { return }
        target = (snap, screen)
        guard let frame = snap.frame(for: .zero, in: area(screen)) else { return }
        ghost.setFrame(flipped(frame).insetBy(dx: 6, dy: 6), display: true)
        ghost.orderFrontRegardless()
        unpark()
        guard Prefs.on("park"), snap == .rightHalf, screen.frame.maxX >= NSScreen.screens.map(\.frame.maxX).max() ?? 0 else { return }
        let rest = DispatchWorkItem { [weak self] in
            guard let self, self.held?.moving == true else { return }
            self.parks = true
            let area = screen.visibleFrame
            NSAnimationContext.runAnimationGroup { $0.duration = 0.2; self.ghost.animator().setFrame(NSRect(x: area.maxX - 54, y: area.minY + 60, width: 48, height: area.height - 120), display: true) }
        }
        rests = rest
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: rest)
    }

    private func makeGhost() -> NSPanel {
        let panel = desktopPanel(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(nsColor: NSColor(hex: "#ffe3b8")).opacity(0.8), lineWidth: 1.5)))
        panel.level = .floating
        panel.ignoresMouseEvents = true
        return panel
    }

    // MARK: Screens

    /// macOS measures its own windows up from the bottom left, and other apps' windows down from the top left.
    private func flipped(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - frame.maxY, width: frame.width, height: frame.height)
    }
    private func flipped(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y) }
    private func area(_ screen: NSScreen) -> CGRect { flipped(screen.visibleFrame) }

    private func screen(of window: CGRect) -> NSScreen? {
        func shared(_ screen: NSScreen) -> Double {
            let both = flipped(screen.frame).intersection(window)
            return both.isNull ? 0 : both.width * both.height
        }
        return NSScreen.screens.max { shared($0) < shared($1) }
    }

    private func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 2 && abs(a.minY - b.minY) < 2 && abs(a.width - b.width) < 2 && abs(a.height - b.height) < 2
    }
}

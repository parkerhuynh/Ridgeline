import ApplicationServices
import RidgelineCore
import SwiftUI

/// The window you're using, measured down from the top left. macOS tells this to any app, without a permission.
struct FrontWindow: Equatable {
    let number: Int, frame: CGRect, app: NSRunningApplication
    static func all() -> [(number: Int, frame: CGRect, pid: pid_t)] {
        ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).compactMap { one in
            guard one[kCGWindowLayer as String] as? Int == 0, one[kCGWindowAlpha as String] as? Double ?? 1 > 0.1, let number = one[kCGWindowNumber as String] as? Int, let pid = one[kCGWindowOwnerPID as String] as? pid_t,
                  let box = one[kCGWindowBounds as String], let frame = CGRect(dictionaryRepresentation: box as! CFDictionary), frame.width > 120, frame.height > 90 else { return nil }
            return (number, frame, pid)
        }
    }
    static func now(except: Set<Int> = []) -> FrontWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication, let one = all().first(where: { $0.pid == app.processIdentifier && !except.contains($0.number) }) else { return nil }
        return FrontWindow(number: one.number, frame: one.frame, app: app)
    }
}

/// Between the two ways macOS measures: up from the bottom left, and down from the top left.
@MainActor func upsideDown(_ frame: CGRect) -> CGRect { CGRect(x: frame.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - frame.maxY, width: frame.width, height: frame.height) }

// MARK: Dim the rest

/// Darkens everything behind the window in front. Clicks go straight through, and the menu bar, the notch and the dock stay as they are.
@MainActor final class Dimmer {
    var dockTop: () -> CGFloat = { 0 } // how high Ridgeline's dock reaches on the first screen, 0 when it isn't there
    private var shades: [NSPanel] = [], watch: Timer?, last: FrontWindow?, order: [Int] = []

    func match() {
        let on = Prefs.on("dim")
        guard on != (watch != nil) else { return shades.forEach { $0.contentView?.layer?.opacity = Float(Prefs.number("dimAmount")) } }
        watch?.invalidate()
        watch = nil
        if on {
            let next = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
            next.tolerance = 0.05
            RunLoop.main.add(next, forMode: .common)
            watch = next
            look()
        } else { fade(0) }
    }

    private func fade(_ to: CGFloat) {
        last = nil
        let old = shades
        if to == 0 { shades = [] }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.28; old.forEach { $0.animator().alphaValue = to } }) { if to == 0 { old.forEach { $0.orderOut(nil) } } }
    }

    private func look() {
        guard !Front.quiet else { return }
        let mine = Set(shades.map(\.windowNumber)), windows = FrontWindow.all().filter { !mine.contains($0.number) }
        guard let front = FrontWindow.now(except: mine) else { if !shades.isEmpty { fade(0) }; return }
        // Another window can come between without the front one changing, so the whole order counts.
        let now = windows.map(\.number)
        if front == last, now == order, shades.count == NSScreen.screens.count { return }
        let fresh = shades.count != NSScreen.screens.count
        if fresh { shades.forEach { $0.orderOut(nil) }; shades = NSScreen.screens.map(shade) }
        (last, order) = (front, now)
        for (shade, screen) in zip(shades, NSScreen.screens) {
            // Over the dock's strip only when a window is lying on it anyway.
            var area = screen.visibleFrame
            area.origin.y = screen.frame.minY
            area.size.height = screen.visibleFrame.maxY - screen.frame.minY
            let top = screen == NSScreen.screens.first ? dockTop() : 0, strip = upsideDown(CGRect(x: area.minX, y: area.minY, width: area.width, height: max(top - area.minY, 1)))
            let clear = top > area.minY && !windows.contains { $0.number != front.number && $0.frame.intersects(strip) }
            let mask = shade.contentView?.layer?.mask as? CAGradientLayer
            if shade.frame != area { shade.setFrame(area, display: true) }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mask?.frame = CGRect(origin: .zero, size: area.size)
            mask?.locations = clear ? [NSNumber(value: Double((top - area.minY) / area.height)), NSNumber(value: Double((top - area.minY + 70) / area.height))] : [-1, 0]
            CATransaction.commit()
            shade.order(.below, relativeTo: front.number)
            if fresh { shade.alphaValue = 0; NSAnimationContext.runAnimationGroup { $0.duration = 0.28; shade.animator().alphaValue = 1 } }
        }
    }

    private func shade(_ screen: NSScreen) -> NSPanel {
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = .normal
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        (panel.backgroundColor, panel.isOpaque, panel.hasShadow, panel.hidesOnDeactivate, panel.canHide, panel.ignoresMouseEvents) = (.clear, false, false, false, false, true)
        let view = NSView(), dark = CALayer(), mask = CAGradientLayer()
        dark.backgroundColor = cgColor("#03060d")
        dark.opacity = Float(Prefs.number("dimAmount"))
        mask.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)]
        (mask.startPoint, mask.endPoint) = (.zero, CGPoint(x: 0, y: 1))
        dark.mask = mask
        view.layer = dark
        view.wantsLayer = true
        view.setAccessibilityElement(false)
        panel.contentView = view
        return panel
    }
}

// MARK: Hold Command

/// Hold Command a moment to see every shortcut the app in front has. Letting go, or pressing any key, puts it away.
@MainActor final class KeyList: ObservableObject {
    struct Item: Identifiable { let id = UUID(), name: String, keys: String, element: AXUIElement }
    struct Group: Identifiable { let id = UUID(), name: String; var items: [Item] }
    @Published fileprivate var groups: [Group] = []
    @Published fileprivate var app = ""
    @Published fileprivate var open = false
    private var monitor: Any?, panel: NSPanel?, watch: Timer?, held: Date?, reading = false

    func match() {
        let on = Prefs.on("holdKeys") && Snapper.allowed
        if on, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                MainActor.assumeIsolated { if event.modifierFlags.intersection([.control, .option, .command, .shift]) == .command { self?.start() } }
            }
        } else if !on, let old = monitor { NSEvent.removeMonitor(old); monitor = nil; close() }
    }

    private func start() {
        guard watch == nil else { return }
        held = Date()
        watch = .scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    private func look() {
        guard let held else { return close() }
        let flags = CGEventSource.flagsState(.combinedSessionState), waited = Date().timeIntervalSince(held)
        let only = flags.contains(.maskCommand) && flags.isDisjoint(with: [.maskShift, .maskAlternate, .maskControl])
        guard only, CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) >= waited else { return close() }
        if panel?.isVisible != true, NSEvent.pressedMouseButtons != 0 || CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) < waited { return close() } // Command-click
        if waited > Prefs.number("holdSeconds"), panel?.isVisible != true, !reading { read() }
    }

    private func read(_ demo: Bool = false) {
        guard let front = NSWorkspace.shared.frontmostApplication else { return }
        reading = true
        let pid = front.processIdentifier, name = front.localizedName ?? ""
        Task {
            let found = await Task.detached { Self.menus(pid) }.value
            reading = false
            guard demo || watch != nil, !found.isEmpty else { return }
            (groups, app) = (found, name)
            show()
        }
    }

    private nonisolated static func menus(_ pid: pid_t) -> [Group] {
        func value(_ element: AXUIElement, _ name: String) -> Any? { var out: CFTypeRef?; return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil }
        func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        guard let bar = value(app, kAXMenuBarAttribute), CFGetTypeID(bar as CFTypeRef) == AXUIElementGetTypeID() else { return [] }
        let special: [Int: String] = [36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "⌤", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        let stop = Date().addingTimeInterval(1.5) // an app that's slow to answer shows what it has said by then
        func items(_ menu: AXUIElement, deep: Int) -> [Item] {
            children(menu).flatMap { item -> [Item] in
                guard Date() < stop else { return [] }
                let names = [kAXTitleAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXMenuItemCmdVirtualKeyAttribute, kAXEnabledAttribute, kAXChildrenAttribute]
                var out: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(item, names as CFArray, [], &out) == .success, let all = out as? [Any], all.count == names.count else { return [] }
                if let inside = all[5] as? [AXUIElement], let next = inside.first { return deep > 0 ? items(next, deep: deep - 1) : [] }
                guard let title = all[0] as? String, !title.isEmpty, all[4] as? Bool == true else { return [] }
                let char = (all[1] as? String ?? "").trimmingCharacters(in: .controlCharacters.union(.whitespaces))
                let key = (all[3] as? Int).flatMap { special[$0] } ?? (char.isEmpty ? nil : char.uppercased())
                return key.map { [Item(name: title, keys: shortcut($0, modifiers: all[2] as? Int ?? 0), element: item)] } ?? []
            }
        }
        return children(bar as! AXUIElement).dropFirst().compactMap { top in // the first is Apple's own menu
            guard let name = value(top, kAXTitleAttribute) as? String, let menu = children(top).first else { return nil }
            var seen = Set<String>()
            let found = items(menu, deep: 2).filter { seen.insert($0.name + $0.keys).inserted }
            return found.isEmpty ? nil : Group(name: name, items: found)
        }
    }

    private func show() {
        if panel == nil {
            let made = desktopPanel(KeyListView(list: self))
            made.level = .popUpMenu
            panel = made
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.screens.first else { return }
        panel?.setFrame(screen.frame, display: true)
        panel?.orderFrontRegardless()
        withAnimation(.easeOut(duration: 0.18)) { open = true }
    }
    private func close() {
        watch?.invalidate()
        (watch, held) = (nil, nil)
        panel?.orderOut(nil)
        open = false
    }
    fileprivate func press(_ item: Item) { close(); DispatchQueue.global().async { AXUIElementPerformAction(item.element, kAXPressAction as CFString) } }
    /// For the build's own check, which can't hold keys down.
    func demo() { read(true) }
}

private struct KeyListView: View {
    @ObservedObject var list: KeyList
    var body: some View {
        GeometryReader { area in
            ZStack {
                Frost().overlay(Color(nsColor: NSColor(hex: "#04080f")).opacity(0.62))
                VStack(alignment: .leading, spacing: 26) {
                    Text(list.app).font(.system(size: 30, weight: .light))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 30) {
                            ForEach(columns(Int((area.size.height - 260) / 32)), id: \.0) { _, rows in
                                VStack(alignment: .leading, spacing: 0) { ForEach(rows, id: \.id) { $0 } }.frame(width: 262)
                            }
                        }
                    }
                }
                .padding(.horizontal, 70).padding(.top, 90).padding(.bottom, 70).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .opacity(list.open ? 1 : 0)
        }
        .ignoresSafeArea()
    }

    struct Row: View, Identifiable {
        let id: UUID, name: String, keys: String?, press: () -> Void
        @State private var over = false
        var body: some View {
            if let keys {
                Button(action: press) {
                    HStack(spacing: 14) { Text(name).lineLimit(1); Spacer(minLength: 0); Text(keys).foregroundStyle(warm).fixedSize() }
                        .font(.system(size: 14)).padding(.horizontal, 10).frame(height: 32).background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(over ? 0.12 : 0))).contentShape(Rectangle())
                }
                .onHover { over = $0 }
            } else { Text(name).font(.system(size: 20, weight: .light)).padding(.leading, 10).frame(height: 32) }
        }
    }
    /// Menus one after another, onto a new column when one is full.
    private func columns(_ tall: Int) -> [(Int, [Row])] {
        let tall = max(tall, 6)
        var out: [[Row]] = [[]]
        for group in list.groups {
            if out[out.count - 1].count > tall - 3 { out.append([]) }
            out[out.count - 1].append(Row(id: group.id, name: group.name, keys: nil, press: {}))
            for item in group.items {
                if out[out.count - 1].count >= tall { out.append([]) }
                out[out.count - 1].append(Row(id: item.id, name: item.name, keys: item.keys) { list.press(item) })
            }
        }
        return Array(out.enumerated()).map { ($0.offset, $0.element) }
    }
}

// MARK: Park a window

/// Windows pushed against the right edge, with a strip left showing. Point at a strip to peek and click it to get the window back.
@MainActor final class Parking {
    final class Parked {
        let window: AppWindow, home: CGRect, icon: NSImage?, name: String, strip: NSPanel, screen: NSScreen
        var out = false, now: CGRect, moving: Timer?
        init(_ window: AppWindow, _ home: CGRect, _ icon: NSImage?, _ name: String, _ strip: NSPanel, _ screen: NSScreen) { (self.window, self.home, self.icon, self.name, self.strip, self.screen, now) = (window, home, icon, name, strip, screen, window.frame ?? home) }
    }
    private var parked: [Parked] = [], watch: Timer?, monitor: Any?
    var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }
    private static let sliver: CGFloat = 10, wide: CGFloat = 48, tall: CGFloat = 92

    func parkFront() {
        guard Permissions.accessibility.state == .on else { return Snapper.ask() }
        guard let window = AppWindow.front, !window.isFullScreen, let frame = window.frame else { return say("There's no window in front to park", nil, nil) }
        park(window, home: frame)
    }

    func park(_ window: AppWindow, home: CGRect) {
        // The rightmost screen: on any other, a window past the edge would show up on the next screen over.
        guard !parked.contains(where: { $0.window == window }), let screen = NSScreen.screens.max(by: { $0.frame.maxX < $1.frame.maxX }) else { return }
        guard parked.count < 6 else { return say("Six windows are parked already", nil, nil) }
        var pid: pid_t = 0
        AXUIElementGetPid(window.element, &pid)
        let app = NSRunningApplication(processIdentifier: pid), strip = desktopPanel(EmptyView())
        strip.level = .floating
        let one = Parked(window, home, app?.icon, window.title.isEmpty ? app?.localizedName ?? "Window" : window.title, strip, screen)
        strip.contentView = ClickThroughHost(rootView: Strip(icon: one.icon, name: one.name) { [weak self, weak one] in if let one { self?.back(one) } })
        parked.append(one)
        lineUp()
        slide(one, out: false)
        strip.alphaValue = 0
        strip.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.3; strip.animator().alphaValue = 1 }
        if app?.isActive == true { NSWorkspace.shared.runningApplications.first { $0.isActive == false && $0.activationPolicy == .regular && !$0.isHidden && $0 != app }?.activate() }
        guard watch == nil else { return }
        watch = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in MainActor.assumeIsolated { self?.clicked() } }
    }

    private func lineUp() {
        for (n, one) in parked.enumerated() {
            let area = one.screen.visibleFrame
            one.strip.setFrame(NSRect(x: area.maxX - Self.wide, y: area.maxY - 70 - CGFloat(n + 1) * (Self.tall + 10), width: Self.wide, height: Self.tall), display: true)
        }
    }

    private func look() {
        let at = NSEvent.mouseLocation
        for one in parked {
            if one.moving == nil, one.window.frame == nil { drop(one); continue } // it was closed
            let near = one.strip.frame.insetBy(dx: -4, dy: -4).contains(at) || one.out && upsideDown(one.now).insetBy(dx: -10, dy: -10).contains(at)
            let free = !parked.contains { $0 !== one && $0.out } // one at a time
            if near != one.out, !near || free { slide(one, out: near) }
        }
    }

    /// A click inside a window that's peeking means you want it.
    private func clicked() {
        let at = NSEvent.mouseLocation
        if let one = parked.first(where: { $0.out && upsideDown($0.now).contains(at) }) { back(one) }
    }

    private func place(_ one: Parked, out: Bool) -> CGRect {
        let area = upsideDown(one.screen.visibleFrame)
        return CGRect(x: out ? max(area.maxX - one.home.width - Self.wide - 8, area.minX) : one.screen.frame.maxX - Self.sliver, y: one.home.minY, width: one.home.width, height: one.home.height)
    }
    private func slide(_ one: Parked, out: Bool) {
        one.out = out
        if out { one.window.raise() }
        glide(one, to: place(one, out: out)) {}
    }
    private func glide(_ one: Parked, to: CGRect, _ done: @escaping () -> Void) {
        one.moving?.invalidate()
        let from = one.now, start = Date(), length = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.01 : 0.26
        let move = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak one] timer in
            MainActor.assumeIsolated {
                guard let one else { return timer.invalidate() }
                let t = min(Date().timeIntervalSince(start) / length, 1), k = 1 - pow(1 - t, 3)
                one.now = CGRect(x: from.minX + (to.minX - from.minX) * k, y: from.minY + (to.minY - from.minY) * k, width: to.width, height: to.height)
                one.window.put(one.now.origin)
                if t >= 1 { timer.invalidate(); one.moving = nil; done() }
            }
        }
        RunLoop.main.add(move, forMode: .common)
        one.moving = move
    }

    private func back(_ one: Parked) {
        one.window.raise()
        glide(one, to: one.home) {}
        drop(one)
    }
    private func drop(_ one: Parked) {
        parked.removeAll { $0 === one }
        held.append(one) // until it has slid home
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.held.removeAll { $0 === one } }
        one.strip.orderOut(nil)
        lineUp()
        if parked.isEmpty { watch?.invalidate(); watch = nil; if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    }
    private var held: [Parked] = []

    /// Everything goes back where it was, for when Ridgeline quits.
    func empty() { for one in parked { one.moving?.invalidate(); one.window.put(one.home.origin); one.strip.orderOut(nil) }; parked = [] }

    private struct Strip: View {
        let icon: NSImage?, name: String, open: () -> Void
        var body: some View {
            Button(action: open) {
                ZStack {
                    UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14).fill(Color(nsColor: NSColor(hex: "#2c364a")).opacity(0.94))
                    if let icon { Image(nsImage: icon).resizable().frame(width: 34, height: 34) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(name).accessibilityLabel("Bring back \(name)")
        }
    }
}

extension AppWindow {
    func put(_ origin: CGPoint) {
        var origin = origin
        if let value = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value) }
    }
    var title: String { var out: CFTypeRef?; return AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &out) == .success ? out as? String ?? "" : "" }
    func raise() {
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        var pid: pid_t = 0
        if AXUIElementGetPid(element, &pid) == .success { NSRunningApplication(processIdentifier: pid)?.activate() }
    }
}

// MARK: A note that stays with an app

/// One note for each app, next to its window, and only while that app is in front.
@MainActor final class Stickies: ObservableObject {
    @Published fileprivate var app = ""
    @Published fileprivate var id = ""
    @Published fileprivate var words = "" { didSet { keep() } }
    private var panel: KeyPanel?, watch: Timer?, wanted: String?, loading = false
    private static var all: [String: String] { get { Prefs.store.dictionary(forKey: "appNotes") as? [String: String] ?? [:] } set { Prefs.store.set(newValue, forKey: "appNotes") } }

    /// Opens the note for the app you're in, or puts an empty one away.
    func toggle() {
        guard let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier else { return }
        if panel?.isVisible == true, wanted == id || !words.isEmpty { return away() }
        hushed.remove(id)
        wanted = id
        look()
        panel?.makeKey()
    }
    private var hushed: Set<String> = [] // put away until you ask again
    fileprivate func away() { hushed.insert(id); wanted = nil; panel?.orderOut(nil) }
    fileprivate func throwAway() { words = ""; away(); hushed.remove(id) }

    func match() {
        let on = Prefs.on("stickies")
        guard on != (watch != nil) else { return }
        watch?.invalidate()
        watch = on ? .scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } } : nil
        if !on { panel?.orderOut(nil) }
    }

    private func keep() {
        guard !loading, !id.isEmpty else { return }
        Self.all[id] = words.isEmpty ? nil : words
    }

    private func look() {
        let front = NSWorkspace.shared.frontmostApplication, next = front?.bundleIdentifier ?? ""
        if wanted != nil, wanted != next { wanted = nil }
        guard let front, wanted == next || (Self.all[next] != nil && !hushed.contains(next)), let window = FrontWindow.now(except: panel.map { [$0.windowNumber] } ?? []) else { panel?.orderOut(nil); return }
        if id != next { loading = true; (id, app, words) = (next, front.localizedName ?? "this app", Self.all[next] ?? ""); loading = false }
        if panel == nil {
            let made = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            (made.isReleasedWhenClosed, made.level, made.backgroundColor, made.isOpaque, made.hasShadow, made.hidesOnDeactivate, made.canHide) = (false, .floating, .clear, false, true, false, false)
            made.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
            made.contentView = ClickThroughHost(rootView: StickyView(notes: self))
            panel = made
        }
        guard let panel else { return }
        // To the right of the window, or the left, or inside its corner when it fills the screen.
        let size = CGSize(width: 236, height: 206), area = upsideDown(window.frame), room = (NSScreen.screens.first { $0.frame.intersects(area) } ?? NSScreen.screens[0]).visibleFrame
        let x = area.maxX + size.width + 4 <= room.maxX ? area.maxX + 4 : area.minX - size.width - 4 >= room.minX ? area.minX - size.width - 4 : min(area.maxX, room.maxX) - size.width - 18
        let place = NSRect(x: x, y: max(min(area.maxY - 60, room.maxY - 40) - size.height, room.minY + 10), width: size.width, height: size.height)
        if panel.frame != place { panel.setFrame(place, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}

private struct StickyView: View {
    @ObservedObject var notes: Stickies
    @FocusState private var typing: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                Text("When I'm in \(notes.app)").fontWeight(.medium).foregroundStyle(warm).lineLimit(1)
                Spacer(minLength: 0)
                button("trash", "Throw this note away") { notes.throwAway() }
                button("xmark", "Put it away for now") { notes.away() }
            }
            TextEditor(text: $notes.words).font(.system(size: 15)).lineSpacing(3).scrollContentBackground(.hidden).focused($typing).padding(.leading, -5)
                .overlay(alignment: .topLeading) { if notes.words.isEmpty { Text("Something to remember here").font(.system(size: 15)).foregroundStyle(quiet.opacity(0.8)).allowsHitTesting(false) } }
        }
        .font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain).padding(EdgeInsets(top: 10, leading: 18, bottom: 14, trailing: 10))
        .background(Frost()).background(Color(nsColor: NSColor(hex: "#101622")).opacity(0.7)).clipShape(RoundedRectangle(cornerRadius: 16)).environment(\.colorScheme, .dark).tint(warm)
        .onAppear { typing = notes.words.isEmpty }
    }
    private func button(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 11)).foregroundStyle(quiet).frame(width: 26, height: 26).contentShape(Rectangle()) }.help(name).accessibilityLabel(name)
    }
}

// MARK: Tell me when it's done

/// Watches the progress bars other apps show, and says when a long one has finished while you were somewhere else.
@MainActor final class LongJobs {
    var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }
    private var jobs: [pid_t: (since: Date, part: Double?, seen: Date)] = [:], looking = false, count = 0

    /// Called every second. Looks every three.
    func tick() {
        count += 1
        guard Prefs.on("sayDone"), Snapper.allowed, count % 3 == 0, !looking else { return }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !$0.isTerminated }
        looking = true
        Task {
            let pids = apps.map(\.processIdentifier), found = await Task.detached(priority: .utility) { pids.reduce(into: [pid_t: Double?]()) { all, pid in if let bar = Self.bar(pid) { all[pid] = .some(bar.part) } } }.value
            looking = false
            let now = Date()
            for app in apps {
                let pid = app.processIdentifier
                if let part = found[pid] { jobs[pid] = (jobs[pid]?.since ?? now, part ?? jobs[pid]?.part, now); continue }
                guard let job = jobs[pid], now.timeIntervalSince(job.seen) > 4 else { continue }
                jobs[pid] = nil
                // One that stopped well short was called off.
                guard longEnough(job.seen.timeIntervalSince(job.since), last: job.part), !app.isActive else { continue }
                say("\(app.localizedName ?? "An app") is done", "Show") { app.activate() }
            }
            jobs = jobs.filter { job in apps.contains { $0.processIdentifier == job.key } }
        }
    }

    /// The first progress bar in an app's windows, not looking inside web pages or long lists.
    private nonisolated static func bar(_ pid: pid_t) -> (part: Double?, Bool)? {
        func value(_ element: AXUIElement, _ name: String) -> Any? { var out: CFTypeRef?; return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var left = 220
        func find(_ element: AXUIElement, _ deep: Int) -> (Double?, Bool)? {
            guard deep > 0, left > 0 else { return nil }
            left -= 1
            let role = value(element, kAXRoleAttribute) as? String ?? ""
            if role == kAXProgressIndicatorRole {
                let most = value(element, kAXMaxValueAttribute) as? Double ?? 1
                return ((value(element, kAXValueAttribute) as? Double).map { most > 0 ? $0 / most : $0 }, true)
            }
            guard !["AXWebArea", kAXTableRole, kAXOutlineRole, kAXBrowserRole, kAXToolbarRole, kAXTextAreaRole, kAXMenuBarRole].contains(role) else { return nil }
            for child in (value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(30) { if let found = find(child, deep - 1) { return found } }
            return nil
        }
        for window in (value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).prefix(6) { if let found = find(window, 6) { return (found.0, found.1) } }
        return nil
    }
}

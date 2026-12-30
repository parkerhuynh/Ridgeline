import RidgelineCore
import SwiftUI

/// One icon in the dock.
struct DockItem: Identifiable, Equatable {
    enum Kind { case app, downloads, trash }
    let kind: Kind, url: URL
    var running = false
    var id: String { url.path }
    var name: String { kind == .app ? url.deletingPathExtension().lastPathComponent : kind == .downloads ? "Downloads" : "Trash" }
    var process: NSRunningApplication? { NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == url } }
}

@MainActor final class Dock {
    fileprivate(set) var items: [DockItem] = []
    fileprivate(set) var raised = false
    fileprivate(set) var step: CGFloat = 54 // from one icon to the next
    private(set) var lift: CGFloat = 0 // how far the widgets must move up
    fileprivate var iconSize: CGFloat = 36, away = false // away: out of sight until the pointer touches the bottom edge
    private var panel: NSPanel!, row: DockRow!
    fileprivate static let headroom: CGFloat = 60
    private var monitor: Any?, watch: Timer?

    init() {
        panel = desktopPanel(EmptyView())
        row = DockRow(dock: self)
        panel.contentView = row
        // Watching the pointer needs no permission; watching keys would.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in self?.pointerMoved() }
    }

    /// Shows what is pinned in Apple's Dock, then anything else that is running, in the order you dragged them into.
    func refresh() {
        guard Prefs.on("dock"), let screen = NSScreen.screens.first else { return panel.orderOut(nil) }
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            .compactMap { $0.bundleURL?.standardizedFileURL }
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        let tiles = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [[String: Any]] ?? []
        let pinned = tiles.compactMap { tile -> URL? in
            guard let data = (tile["tile-data"] as? [String: Any])?["file-data"] as? [String: Any],
                  let text = data["_CFURLString"] as? String, let url = URL(string: text), url.isFileURL,
                  FileManager.default.fileExists(atPath: url.path) else { return nil }
            return url.standardizedFileURL
        }
        let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        var seen = Set<String>()
        let runningPaths = Set(running.map(\.path))
        var next = ([finder] + pinned + running).filter { seen.insert($0.path).inserted }.map { DockItem(kind: .app, url: $0, running: runningPaths.contains($0.path)) }
        if Prefs.on("dockExtras") {
            next.append(DockItem(kind: .downloads, url: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]))
            next.append(DockItem(kind: .trash, url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")))
        }
        items = inOrder(next.map(\.id), saved: Prefs.store.stringArray(forKey: "dockOrder") ?? []).compactMap { id in next.first { $0.id == id } }

        // A short row sits between the widgets. A long one gets the whole width, and the widgets move up.
        let count = CGFloat(max(items.count, 1)), fits = count * 54 <= screen.frame.width - 800
        step = min(54, (screen.frame.width - 80) / count)
        iconSize = step * 2 / 3
        away = Prefs.on("dockAway")
        lift = fits || away ? 0 : iconSize + 24
        panel.ignoresMouseEvents = away && !raised
        let size = NSSize(width: count * step + 24, height: iconSize + 24 + Self.headroom) // the row, and room above for the peak and the name
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 8,
                              width: size.width, height: size.height), display: true)
        row.fill()
        panel.orderFront(nil)
    }

    fileprivate func moved(_ ids: [String]) {
        items = ids.compactMap { id in items.first { $0.id == id } }
        // Apps that aren't here right now keep their place too.
        let before = Prefs.store.stringArray(forKey: "dockOrder") ?? []
        Prefs.store.set(ids + before.filter { !ids.contains($0) }, forKey: "dockOrder")
    }

    fileprivate func open(_ item: DockItem) {
        // Clicking the app you're already in puts it away.
        if Prefs.on("dockHides"), item.kind == .app, let front = NSWorkspace.shared.frontmostApplication, front.bundleURL?.standardizedFileURL.path == item.url.path, !front.isHidden { front.hide(); return lower() }
        if item.kind == .app { NSWorkspace.shared.openApplication(at: item.url, configuration: .init()) } else { NSWorkspace.shared.open(item.url) }
        lower()
    }

    // MARK: Window pictures

    let peek = Peek()
    private var looked: String?, wait: DispatchWorkItem?

    /// Resting on an app for a moment shows its windows.
    fileprivate func look(at item: DockItem?) {
        guard item?.id != looked else { return }
        looked = item?.id
        wait?.cancel()
        guard Prefs.on("dockPeek"), let item, item.running else { return leave() }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.looked == item.id, let process = item.process, let screen = NSScreen.screens.first, let at = self.items.firstIndex(where: { $0.id == item.id }) else { return }
            self.peek.show(process, at: self.panel.frame.minX + 12 + (CGFloat(at) + 0.5) * self.step, above: self.panel.frame.maxY - 8, on: screen) { [weak self] in self?.lower() }
        }
        wait = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (peek.frame == nil ? 0.45 : 0.1), execute: work)
    }

    /// The pointer may be on its way up to the pictures, so they wait a little before going away.
    private func leave() {
        guard peek.frame != nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.looked == nil, let frame = self.peek.frame else { return }
            let over = NSEvent.mouseLocation, reach = NSRect(x: frame.minX, y: self.panel.frame.minY, width: frame.width, height: frame.maxY - self.panel.frame.minY)
            reach.contains(over) ? self.leave() : self.peek.hide()
        }
        wait = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func hide() { panel.orderOut(nil); peek.hide() }
    var isShown: Bool { panel.isVisible }

    /// Touching the bottom edge brings the dock above your windows; leaving it sends it back to the desktop.
    private func pointerMoved() {
        guard !raised, panel.isVisible, let screen = NSScreen.screens.first else { return }
        let pointer = NSEvent.mouseLocation
        guard panel.frame.minX...panel.frame.maxX ~= pointer.x, screen.frame.minY - 1...screen.frame.minY + 2 ~= pointer.y else { return }
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        raised = true
        row.settle()
        // macOS doesn't report movement over Ridgeline's own widgets, so leaving is looked for instead. The timer waits while a menu is open.
        watch = .scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let pointer = NSEvent.mouseLocation, frame = self.panel.frame
                if let peek = self.peek.frame, peek.insetBy(dx: 0, dy: -20).contains(pointer) { return }
                if !self.panel.isVisible || !(frame.minX...frame.maxX ~= pointer.x) || pointer.y > frame.maxY - Self.headroom + 12 { self.lower() }
            }
        }
    }

    func lower() {
        watch?.invalidate()
        panel.level = desktopLevel
        panel.ignoresMouseEvents = away
        raised = false
        row.settle()
        peek.hide()
    }
}

/// The row itself, drawn with layers: moving the pointer only moves pictures that are already there.
private final class DockRow: NSView {
    private final class Icon {
        let layer = CALayer(), picture = CALayer(), dot = CALayer(), button = NSAccessibilityElement()
    }
    private unowned let dock: Dock
    private let back = CALayer(), name = CATextLayer()
    private var icons: [String: Icon] = [:], pointer: CGFloat?, held: (id: String, start: CGFloat, moving: Bool)?, overTrash = false
    private static var making: Set<String> = [], pictures: [String: CGImage] = [:] // one per icon and look, because making one takes a while

    init(dock: Dock) {
        self.dock = dock
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(back)
        back.cornerRadius = 16
        name.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        name.fontSize = 13
        name.alignmentMode = .center
        name.foregroundColor = cgColor("#e6eaf0")
        (name.shadowOpacity, name.shadowRadius, name.shadowOffset) = (0.7, 3, .zero)
        name.isHidden = true
        name.zPosition = 2
        layer?.addSublayer(name)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        registerForDraggedTypes([.fileURL])
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel("Dock")
    }
    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Makes the layers match the dock's items. Pictures it hasn't made yet appear a moment later.
    func fill() {
        let sharp = window?.backingScaleFactor ?? 2, clear = Prefs.text("dockIcons") != "Full color", lamps = Prefs.on("lamps")
        for (id, icon) in icons where !dock.items.contains(where: { $0.id == id }) { icon.layer.removeFromSuperlayer(); icons[id] = nil }
        name.contentsScale = sharp
        var missing: [(id: String, key: String, icon: NSImage)] = []
        for item in dock.items {
            let icon = icons[item.id] ?? {
                let made = Icon()
                made.dot.backgroundColor = cgColor("#ffe3b8")
                made.dot.cornerRadius = 1.5
                made.picture.contentsGravity = .resizeAspect
                made.layer.addSublayer(made.picture)
                made.layer.addSublayer(made.dot)
                made.layer.anchorPoint = CGPoint(x: 0.5, y: 0)
                layer?.addSublayer(made.layer)
                made.button.setAccessibilityRole(.button)
                made.button.setAccessibilityParent(self)
                icons[item.id] = made
                return made
            }()
            icon.button.setAccessibilityLabel(item.running ? "\(item.name), open" : item.name)
            icon.dot.isHidden = !item.running
            let changed = (try? item.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            let key = "\(item.id) \(clear) \(item.kind == .app ? "\(changed)" : "\(lamps)")"
            if let done = Self.pictures[key] { icon.picture.contents = done } else if Self.making.insert(key).inserted {
                missing.append((item.id, key, item.kind == .downloads && lamps ? Folders.picture(lit: true) : item.kind == .trash ? NSImage(named: NSImage.trashEmptyName) ?? NSImage() : NSWorkspace.shared.icon(forFile: item.url.path)))
            }
        }
        lay(moving: false)
        setAccessibilityChildren(dock.items.compactMap { icons[$0.id]?.button })
        guard !missing.isEmpty else { return }
        let began = Date()
        Task {
            let made = await Task.detached { missing.map { ($0.id, $0.key, dockPicture($0.icon, clear: clear)) } }.value
            for (id, key, picture) in made { Self.pictures[key] = picture; Self.making.remove(key); icons[id]?.picture.contents = picture }
            NSLog("Made \(made.count) dock pictures in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
        }
    }

    /// Puts everything where the pointer says. The icons themselves make a mountain under it.
    private func lay(moving: Bool) {
        CATransaction.begin()
        moving ? CATransaction.setAnimationDuration(0.18) : CATransaction.setDisableActions(true)
        let step = dock.step, size = dock.iconSize, still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, corner = window?.frame.origin ?? .zero
        back.frame = CGRect(x: 0, y: 0, width: bounds.width, height: size + 24)
        // Never fully clear: clicks fall through a window where there is nothing at all.
        back.backgroundColor = dock.raised ? CGColor(srgbRed: 0.06, green: 0.09, blue: 0.12, alpha: 0.88) : CGColor(gray: 0, alpha: 0.02)
        layer?.opacity = dock.away && !dock.raised ? 0 : 1
        for (at, item) in dock.items.enumerated() {
            guard let icon = icons[item.id] else { continue }
            let mine = held?.moving == true && held?.id == item.id, x = 12 + (CGFloat(at) + 0.5) * step
            let up = still ? 0 : mine ? 1 : pointer.map { rise(Double(x - 12 - $0)) } ?? 0
            icon.layer.bounds = CGRect(x: 0, y: 0, width: size, height: size + 8)
            icon.picture.frame = CGRect(x: 0, y: 8, width: size, height: size)
            icon.dot.frame = CGRect(x: size / 2 - 1.5, y: 0, width: 3, height: 3)
            icon.layer.position = CGPoint(x: mine ? 12 + (pointer ?? x - 12) : x, y: 8 + 14 * up)
            icon.layer.zPosition = mine ? 1 : 0
            let grow = 1 + 0.34 * up + (overTrash && item.kind == .trash ? 0.25 : 0)
            icon.layer.transform = CATransform3DMakeScale(grow, grow, 1)
            icon.button.setAccessibilityFrame(CGRect(x: corner.x + x - step / 2, y: corner.y, width: step, height: size + 24))
        }
        if let at = nearest {
            CATransaction.setDisableActions(true)
            name.string = dock.items[at].name
            name.frame = CGRect(x: 12 + (CGFloat(at) + 0.5) * step - 110, y: size + 16 + (still ? 4 : size * 0.34 + 18), width: 220, height: 18)
        }
        name.isHidden = nearest == nil || held?.moving == true
        CATransaction.commit()
    }
    func settle() { lay(moving: true) }

    private var nearest: Int? { pointer.flatMap { x in dock.items.isEmpty ? nil : max(0, min(dock.items.count - 1, Int(x / dock.step))) } }

    // MARK: The pointer

    private func along(_ place: NSPoint) -> CGFloat? {
        let at = convert(place, from: nil)
        return at.y < bounds.height - Dock.headroom + 12 && (12..<max(bounds.width - 12, 13)).contains(at.x) ? at.x - 12 : nil
    }
    private func point(_ x: CGFloat?) {
        guard x != pointer else { return }
        let entered = (x == nil) != (pointer == nil)
        pointer = x
        lay(moving: entered)
        dock.look(at: held == nil ? nearest.map { dock.items[$0] } : nil)
    }
    override func mouseEntered(with event: NSEvent) { point(along(event.locationInWindow)) }
    override func mouseMoved(with event: NSEvent) { point(along(event.locationInWindow)) }
    override func mouseExited(with event: NSEvent) { if held == nil { point(nil) } }

    override func mouseDown(with event: NSEvent) {
        guard let x = along(event.locationInWindow) else { return }
        pointer = x
        held = nearest.map { (dock.items[$0].id, x, false) }
        nearest.map { icons[dock.items[$0].id]?.picture.opacity = 0.6 }
    }

    /// Dragging an icon moves it along the row, and the others make room.
    override func mouseDragged(with event: NSEvent) {
        guard var now = held else { return }
        let x = min(max(convert(event.locationInWindow, from: nil).x - 12, 0), CGFloat(dock.items.count) * dock.step - 1)
        if !now.moving {
            guard abs(x - now.start) > 5 else { return }
            now.moving = true
            held = now
            dock.look(at: nil)
        }
        pointer = x
        var ids = dock.items.map(\.id)
        if let at = nearest, let from = ids.firstIndex(of: now.id), at != from {
            ids.insert(ids.remove(at: from), at: at)
            dock.moved(ids)
            lay(moving: true)
        } else { lay(moving: false) }
    }
    override func mouseUp(with event: NSEvent) {
        guard let last = held else { return }
        held = nil
        icons[last.id]?.picture.opacity = 1
        pointer = along(event.locationInWindow)
        lay(moving: true)
        if !last.moving, let at = nearest, dock.items[at].id == last.id { dock.open(dock.items[at]) }
    }

    // MARK: Files on the Trash

    private func isOnTrash(_ info: NSDraggingInfo) -> Bool {
        guard let x = along(info.draggingLocation) else { return false }
        return dock.items.indices.contains(Int(x / dock.step)) && dock.items[Int(x / dock.step)].kind == .trash
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { draggingUpdated(info) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        let over = isOnTrash(info)
        if over != overTrash { overTrash = over; lay(moving: true) }
        return over ? .delete : []
    }
    override func draggingExited(_ info: NSDraggingInfo?) { overTrash = false; lay(moving: true) }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        defer { overTrash = false; lay(moving: true) }
        guard isOnTrash(info), let files = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty else { return false }
        NSWorkspace.shared.recycle(files) // the same as dragging to Apple's Trash, so it can be put back
        return true
    }

    // MARK: The menu

    private final class Choice: NSMenuItem {
        private var run: () -> Void = {}
        convenience init(_ title: String, _ run: @escaping () -> Void) {
            self.init(title: title, action: #selector(go), keyEquivalent: "")
            self.run = run
            target = self
        }
        @objc private func go() { run() }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let x = along(event.locationInWindow), dock.items.indices.contains(Int(x / dock.step)) else { return nil }
        let item = dock.items[Int(x / dock.step)], menu = NSMenu()
        dock.look(at: nil)
        menu.addItem(withTitle: item.name, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(Choice("Open") { [dock] in dock.open(item) })
        if item.kind == .trash { menu.addItem(Choice("Empty Trash…") { emptyTrash() }); return menu }
        let running = item.kind == .app ? item.process : nil
        if let running {
            menu.addItem(running.isHidden ? Choice("Show") { running.unhide() } : Choice("Hide") { running.hide() })
            menu.addItem(Choice("Close Windows") { closeWindows(of: running) })
        }
        menu.addItem(Choice("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) })
        if let running, running.bundleIdentifier != "com.apple.finder" { // macOS needs Finder
            menu.addItem(.separator())
            menu.addItem(Choice("Quit") { running.terminate() }) // asks to save first, like Apple's Dock
            menu.addItem(Choice("Force Quit") { running.forceTerminate() })
        }
        return menu
    }
}

/// An app's icon as clear glass, or in full color, at the same visual size as the others.
private func dockPicture(_ icon: NSImage, clear: Bool) -> CGImage? {
    let side = 144
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    func canvas(_ data: UnsafeMutableRawPointer?) -> CGContext? {
        CGContext(data: data, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    var whole = CGRect(x: 0, y: 0, width: side, height: side)
    guard let picture = icon.cgImage(forProposedRect: &whole, context: nil, hints: nil) else { return nil }
    pixels.withUnsafeMutableBytes { canvas($0.baseAddress)?.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side)) }
    if clear { makeGlass(&pixels, side: side) }
    guard let (box, scale) = iconFit(pixels, side: side),
          let part = pixels.withUnsafeMutableBytes({ canvas($0.baseAddress)?.makeImage() })?.cropping(to: box), let context = canvas(nil) else { return picture }
    let size = CGSize(width: box.width * scale, height: box.height * scale)
    context.interpolationQuality = .high
    if clear { context.setShadow(offset: .zero, blur: 9, color: CGColor(gray: 0, alpha: 0.5)) } // so it can be seen on snow
    context.draw(part, in: CGRect(x: (Double(side) - size.width) / 2, y: (Double(side) - size.height) / 2, width: size.width, height: size.height))
    return context.makeImage()
}

/// Finder does the emptying, so macOS asks once whether Ridgeline may control it.
@MainActor private func emptyTrash() {
    let alert = NSAlert()
    alert.messageText = "Empty the Trash?"
    alert.informativeText = "Everything in it is deleted for good."
    alert.addButton(withTitle: "Cancel")
    alert.addButton(withTitle: "Empty Trash").hasDestructiveAction = true
    NSApp.activate(ignoringOtherApps: true)
    guard alert.runModal() == .alertSecondButtonReturn else { return }
    let script = Process()
    script.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    script.arguments = ["-e", "tell application \"Finder\" to empty trash"]
    try? script.run()
}

/// Presses each window's own red button, so apps can still ask about unsaved work. macOS only allows it with Accessibility permission.
@MainActor private func closeWindows(of running: NSRunningApplication) {
    guard Snapper.allowed else { return Snapper.ask() }
    let element = AXUIElementCreateApplication(running.processIdentifier)
    AXUIElementSetMessagingTimeout(element, 1)
    var windows: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &windows)
    for window in windows as? [AXUIElement] ?? [] {
        var close: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &close) == .success, let close {
            AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString)
        }
    }
}

/// Apple's Dock can't be removed, only told to hide and wait a very long time before it comes back.
/// Mission Control shows it even then, so it is also shrunk to a sliver.
enum AppleDock {
    private static let id = "com.apple.dock" as CFString
    private static let saved = "appleDockBefore"
    private static let values: [String: NSNumber] = ["autohide": true, "autohide-delay": 1000, "tilesize": 1, "magnification": false, "show-recents": false]

    static var hidden: Bool { UserDefaults.standard.object(forKey: saved) != nil }

    static func hide() {
        var before = UserDefaults.standard.dictionary(forKey: saved) ?? ["keys": [String]()]
        // Version 0.2 kept these two, without a list. After a crash, what was kept is still the real thing.
        var kept = before["keys"] as? [String] ?? ["autohide", "autohide-delay"]
        for key in values.keys where !kept.contains(key) {
            before[key] = CFPreferencesCopyAppValue(key as CFString, id) // stays missing if it was never set
            kept.append(key)
        }
        before["keys"] = kept
        UserDefaults.standard.set(before, forKey: saved)
        apply(values)
    }

    /// `forget` is false when the app quits, so the Dock hides again next time.
    static func restore(forget: Bool) {
        guard let before = UserDefaults.standard.dictionary(forKey: saved) else { return }
        apply(before.compactMapValues { $0 as? NSNumber })
        if forget { UserDefaults.standard.removeObject(forKey: saved) } else { UserDefaults.standard.set(["keys": [String]()], forKey: saved) }
    }

    private static func apply(_ next: [String: NSNumber]) {
        for key in values.keys { CFPreferencesSetAppValue(key as CFString, next[key], id) }
        CFPreferencesAppSynchronize(id)
        let restart = Process()
        restart.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        restart.arguments = ["Dock"]
        try? restart.run()
        restart.waitUntilExit()
    }
}

/// Some of System Settings' own switches, put back the way they were on quitting.
enum AppleDesktop: String, CaseIterable {
    case hideWidgets, keepWindows, snapDrag, plainTime // also the names of Ridgeline's settings for them
    private var id: CFString { (self == .plainTime ? "com.apple.menuextra.clock" : "com.apple.WindowManager") as CFString }

    private var values: [String: Bool] {
        switch self {
        case .hideWidgets: ["StandardHideWidgets": true, "StageManagerHideWidgets": true]
        case .keepWindows: ["EnableStandardClickToShowDesktop": false]
        case .snapDrag: ["EnableTilingByEdgeDrag": false, "EnableTopTilingByEdgeDrag": false] // Apple's own version, which would move the window too
        case .plainTime: ["IsAnalog": false, "ShowAMPM": false]
        }
    }

    func set(_ on: Bool) {
        let saved = rawValue + "Before", before = UserDefaults.standard.dictionary(forKey: saved)
        guard on == (before == nil) else { return } // already the way it should be
        // A switch that was never touched has no value, and goes back to having none.
        let old = values.keys.reduce(into: [String: Any]()) { $0[$1] = CFPreferencesCopyAppValue($1 as CFString, id) }
        for (key, value) in values { CFPreferencesSetAppValue(key as CFString, on ? NSNumber(value: value) : before?[key] as? NSNumber, id) }
        CFPreferencesAppSynchronize(id)
        if on { UserDefaults.standard.set(old, forKey: saved) } else { UserDefaults.standard.removeObject(forKey: saved) }
    }
}

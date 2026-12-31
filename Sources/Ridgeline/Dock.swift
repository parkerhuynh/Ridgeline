import RidgelineCore
import SwiftUI

/// One icon in the dock.
struct DockItem: Identifiable, Equatable {
    enum Kind { case app, downloads, trash }
    let kind: Kind, url: URL
    var running = false
    var id: String { url.path }
    var isFinder: Bool { url.path == Dock.finder.path }
    var name: String { kind == .app ? isFinder && Prefs.on("ownFiles") ? "Files" : url.deletingPathExtension().lastPathComponent : kind == .downloads ? "Downloads" : "Trash" }
    var process: NSRunningApplication? { NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == url } }
}

@MainActor final class Dock {
    fileprivate(set) var items: [DockItem] = []
    fileprivate(set) var raised = false
    fileprivate(set) var step: CGFloat = 54 // from one icon to the next
    private(set) var lift: CGFloat = 0 // how far the widgets must move up
    fileprivate var iconSize: CGFloat = 36, away = false // away: out of sight until the pointer touches the bottom edge
    private var panel: NSPanel!, row: DockRow!
    var floor = desktopLevel { didSet { if !raised { panel.level = floor; if panel.isVisible { panel.orderFront(nil) } } } } // where it rests: higher while the widgets are being edited
    fileprivate static let headroom: CGFloat = 60
    private var monitor: Any?, watch: Timer?
    nonisolated static let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")

    init() {
        panel = desktopPanel(EmptyView())
        row = DockRow(dock: self)
        let holder = NSView(), frost = row.frost
        holder.wantsLayer = true
        for view in [frost, row!] { view.autoresizingMask = [.width, .height]; holder.addSubview(view) }
        panel.contentView = holder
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
        var seen = Set<String>()
        let runningPaths = Set(running.map(\.path))
        var next = ([Self.finder] + pinned + running).filter { $0 != Bundle.main.bundleURL.standardizedFileURL }.filter { seen.insert($0.path).inserted }.map { DockItem(kind: .app, url: $0, running: runningPaths.contains($0.path)) }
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
        if Prefs.on("ownFiles"), item.kind != .app || item.isFinder {
            Files.open(item.isFinder ? nil : item.kind == .trash ? Files.trash : item.url)
            return lower()
        }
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
    var window: NSWindow { panel }

    /// Touching the bottom edge brings the dock above your windows; leaving it sends it back to the desktop.
    private func pointerMoved() {
        guard !raised, !Front.quiet, panel.isVisible, let screen = NSScreen.screens.first else { return }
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
        panel.level = floor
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
        var at: CGFloat? // where along the row it is right now, on its way to its place
    }
    private unowned let dock: Dock
    private let back = CALayer(), name = CATextLayer()
    /// Behind the icons while the dock is over your windows.
    let frost: NSVisualEffectView = {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.alphaValue = 0
        return view
    }()
    // Eased a little every frame, so nothing ever jumps: how much of the peak is up, where it is, how far raised the dock is, and how far in sight.
    private var peak: CGFloat = 0, spot: CGFloat = 0, lit: CGFloat = 0, seen: CGFloat = 1, link: CADisplayLink?, last: CFTimeInterval = 0
    private var icons: [String: Icon] = [:], pointer: CGFloat?, held: (id: String, start: CGFloat, moving: Bool)?, overTrash = false
    private static var making: Set<String> = [], pictures: [String: CGImage] = [:] // one per icon and look, because making one takes a while

    init(dock: Dock) {
        self.dock = dock
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(back)
        back.backgroundColor = CGColor(gray: 0, alpha: 0.02) // clicks fall through a window where there is nothing at all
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
        var missing: [(id: String, key: String, icon: NSImage?, path: String?)] = []
        for item in dock.items {
            let icon = icons[item.id] ?? {
                let made = Icon()
                made.dot.backgroundColor = cgColor("#ffe3b8")
                made.dot.cornerRadius = 1.5
                made.picture.contentsGravity = .resizeAspect
                made.picture.minificationFilter = .trilinear // stays sharp at every size on the way up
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
            icon.dot.isHidden = !(item.isFinder && Prefs.on("ownFiles") ? Files.isOpen : item.running)
            let changed = (try? item.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            let key = "\(item.id) \(clear) \(item.isFinder ? "\(Prefs.on("ownFiles"))" : item.kind == .app ? "\(changed)" : "\(lamps)")"
            if let done = Self.pictures[key] { icon.picture.contents = done } else if Self.making.insert(key).inserted {
                missing.append((item.id, key, item.kind == .downloads && lamps ? Folders.picture(lit: true) : item.kind == .trash ? nil : item.isFinder && Prefs.on("ownFiles") ? Folders.picture(lit: false) : nil, item.kind == .trash ? nil : item.url.path))
            }
        }
        lay()
        settle()
        setAccessibilityChildren(dock.items.compactMap { icons[$0.id]?.button })
        guard !missing.isEmpty else { return }
        let began = Date()
        Task {
            // macOS can take seconds to hand over the first icon, so nothing waits for it here.
            let missing = await withCheckedContinuation { done in
                DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: missing.map { ($0.id, $0.key, tile: $0.icon == nil, icon: $0.icon ?? $0.path.map(NSWorkspace.shared.icon(forFile:)) ?? NSImage(named: NSImage.trashEmptyName) ?? NSImage()) }) }
            }
            await withTaskGroup(of: (String, String, CGImage?).self) { group in
                for one in missing { group.addTask { (one.0, one.1, dockPicture(one.icon, clear: clear, tile: one.tile)) } }
                for await (id, key, picture) in group { Self.pictures[key] = picture; Self.making.remove(key); icons[id]?.picture.contents = picture }
            }
            NSLog("Made \(missing.count) dock pictures in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
        }
    }

    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Starts moving, and stops by itself once everything has arrived.
    func settle() {
        guard link == nil else { return }
        last = 0
        link = displayLink(target: self, selector: #selector(move))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func move(_ link: CADisplayLink) {
        // Leaving isn't always reported, such as when a window opens over the dock.
        if pointer != nil, held == nil, let window, !window.frame.contains(NSEvent.mouseLocation) { point(nil) }
        let part = still ? 1 : 1 - exp(-CGFloat(min(last == 0 ? 1.0 / 60 : link.timestamp - last, 0.05)) * 19)
        last = link.timestamp
        var moving = false
        func ease(_ now: CGFloat, _ to: CGFloat, _ close: CGFloat) -> CGFloat {
            if abs(to - now) < close { return to }
            moving = true
            return now + (to - now) * part
        }
        if let pointer { spot = peak < 0.02 ? pointer : ease(spot, pointer, 0.1) } // the peak grows where the pointer came in
        peak = ease(peak, pointer == nil || still ? 0 : 1, 0.004)
        lit = ease(lit, dock.raised ? 1 : 0, 0.004)
        seen = ease(seen, dock.away && !dock.raised ? 0 : 1, 0.004)
        for (at, item) in dock.items.enumerated() {
            guard let icon = icons[item.id] else { continue }
            let mine = held?.moving == true && held?.id == item.id
            icon.at = mine ? pointer : ease(icon.at ?? place(at), place(at), 0.1)
        }
        lay()
        if !moving { link.invalidate(); self.link = nil }
    }

    private func place(_ at: Int) -> CGFloat { (CGFloat(at) + 0.5) * dock.step }

    /// Puts everything where it is right now. The icons themselves make a mountain under the pointer.
    private func lay() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let step = dock.step, size = dock.iconSize, corner = window?.frame.origin ?? .zero, sharp = window?.backingScaleFactor ?? 2
        back.frame = CGRect(x: 0, y: 0, width: bounds.width, height: size + 24)
        if frost.frame != back.frame {
            frost.autoresizingMask = []
            frost.frame = back.frame
            frost.maskImage = Self.round(20)
        }
        frost.alphaValue = lit
        layer?.opacity = Float(seen)
        for (at, item) in dock.items.enumerated() {
            guard let icon = icons[item.id] else { continue }
            let mine = held?.moving == true && held?.id == item.id, x = icon.at ?? place(at), up = mine ? 1 : rise(Double(x - spot)) * peak
            icon.layer.bounds = CGRect(x: 0, y: 0, width: size, height: size + 8)
            icon.picture.frame = CGRect(x: 0, y: 8, width: size, height: size)
            icon.dot.frame = CGRect(x: size / 2 - 1.5, y: 0, width: 3, height: 3)
            icon.layer.position = CGPoint(x: up == 0 ? ((12 + x) * sharp).rounded() / sharp : 12 + x, y: 8 + 14 * up)
            icon.layer.zPosition = mine ? 1 : 0
            let grow = 1 + 0.34 * up + (overTrash && item.kind == .trash ? 0.25 : 0)
            icon.layer.transform = CATransform3DMakeScale(grow, grow, 1)
            icon.button.setAccessibilityFrame(CGRect(x: corner.x + 12 + place(at) - step / 2, y: corner.y, width: step, height: size + 24))
        }
        if let at = nearest {
            name.string = dock.items[at].name
            name.frame = CGRect(x: 12 + place(at) - 110, y: size + 16 + (still ? 4 : size * 0.34 + 18), width: 220, height: 18)
        }
        name.isHidden = nearest == nil || held?.moving == true
        name.opacity = still ? 1 : Float(peak)
        CATransaction.commit()
    }

    private static func round(_ r: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { NSColor.black.setFill(); NSBezierPath(roundedRect: $0, xRadius: r, yRadius: r).fill(); return true }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        return image
    }

    private var nearest: Int? { pointer.flatMap { x in dock.items.isEmpty ? nil : max(0, min(dock.items.count - 1, Int(x / dock.step))) } }

    // MARK: The pointer

    private func along(_ place: NSPoint) -> CGFloat? {
        let at = convert(place, from: nil)
        return at.y < bounds.height - Dock.headroom + 12 && (12..<max(bounds.width - 12, 13)).contains(at.x) ? at.x - 12 : nil
    }
    private func point(_ x: CGFloat?) {
        guard x != pointer else { return }
        pointer = x
        settle()
        dock.look(at: held == nil ? nearest.map { dock.items[$0] } : nil)
    }
    override func mouseEntered(with event: NSEvent) { point(along(event.locationInWindow)) }
    override func mouseMoved(with event: NSEvent) { point(along(event.locationInWindow)) }
    override func mouseExited(with event: NSEvent) { if held == nil { point(nil) } }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }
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
        }
        settle()
    }
    override func mouseUp(with event: NSEvent) {
        guard let last = held else { return }
        held = nil
        icons[last.id]?.picture.opacity = 1
        pointer = along(event.locationInWindow)
        settle()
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
        if over != overTrash { overTrash = over; settle() }
        return over ? .delete : []
    }
    override func draggingExited(_ info: NSDraggingInfo?) { overTrash = false; settle() }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        defer { overTrash = false; settle() }
        guard isOnTrash(info), let files = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty else { return false }
        NSWorkspace.shared.recycle(files) // the same as dragging to Apple's Trash, so it can be put back
        return true
    }

    // MARK: The menu

    /// It opens over the icon, clear of it, the way Apple's Dock does. By itself macOS opens it at the pointer, on top of the icons.
    override func rightMouseDown(with event: NSEvent) {
        guard let x = along(event.locationInWindow), let menu = choices(for: event) else { return }
        let middle = 12 + (CGFloat(Int(x / dock.step)) + 0.5) * dock.step, foot = bounds.height - Dock.headroom + 10
        menu.popUp(positioning: nil, at: NSPoint(x: middle - menu.size.width / 2, y: foot + menu.size.height), in: self)
    }

    private func choices(for event: NSEvent) -> NSMenu? {
        guard let x = along(event.locationInWindow), dock.items.indices.contains(Int(x / dock.step)) else { return nil }
        let item = dock.items[Int(x / dock.step)], menu = NSMenu()
        dock.look(at: nil)
        menu.addItem(withTitle: item.name, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(MenuChoice("Open") { [dock] in dock.open(item) })
        if item.kind == .trash { menu.addItem(MenuChoice("Empty Trash…") { emptyTrash() }); return menu }
        if item.isFinder, Prefs.on("ownFiles") {
            menu.addItem(MenuChoice("New Window") { Files.open(anew: true) })
            menu.addItem(MenuChoice("Apple's Finder") { Files.apple(Files.home) })
            return menu
        }
        let running = item.kind == .app ? item.process : nil
        if let running {
            menu.addItem(running.isHidden ? MenuChoice("Show") { running.unhide() } : MenuChoice("Hide") { running.hide() })
            menu.addItem(MenuChoice("Close Windows") { closeWindows(of: running) })
        }
        menu.addItem(MenuChoice("Show in Finder") { Files.reveal([item.url]) })
        if let running, running.bundleIdentifier != "com.apple.finder" { // macOS needs Finder
            menu.addItem(.separator())
            menu.addItem(MenuChoice("Quit") { running.terminate() }) // asks to save first, like Apple's Dock
            menu.addItem(MenuChoice("Force Quit") { running.forceTerminate() })
        }
        return menu
    }
}

/// An app's icon as clear glass, or in full color, at the same visual size as the others.
private func dockPicture(_ icon: NSImage, clear: Bool, tile: Bool) -> CGImage? {
    let side = 288 // four times its size at rest, so it stays sharp on its way up
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    func canvas(_ data: UnsafeMutableRawPointer?) -> CGContext? {
        CGContext(data: data, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    var whole = CGRect(x: 0, y: 0, width: side, height: side)
    guard let picture = icon.cgImage(forProposedRect: &whole, context: nil, hints: nil) else { return nil }
    pixels.withUnsafeMutableBytes { canvas($0.baseAddress)?.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side)) }
    if clear { makeGlass(&pixels, side: side, tile: tile) }
    guard let (box, scale) = iconFit(pixels, side: side),
          let part = pixels.withUnsafeMutableBytes({ canvas($0.baseAddress)?.makeImage() })?.cropping(to: box), let context = canvas(nil) else { return picture }
    let size = CGSize(width: box.width * scale, height: box.height * scale)
    context.interpolationQuality = .high
    if clear { context.setShadow(offset: CGSize(width: 0, height: -4), blur: 12, color: CGColor(gray: 0, alpha: 0.4)) } // so it can be seen on snow
    context.draw(part, in: CGRect(x: (Double(side) - size.width) / 2, y: (Double(side) - size.height) / 2, width: size.width, height: size.height))
    return context.makeImage()
}

/// Finder does the emptying, so macOS asks once whether Ridgeline may control it.
@MainActor func emptyTrash() {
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
    @discardableResult static func restore(forget: Bool) -> Bool {
        guard let before = UserDefaults.standard.dictionary(forKey: saved) else { return false }
        let changed = before["keys"] as? [String] != [] // an empty list means it's already back
        if changed { apply(before.compactMapValues { $0 as? NSNumber }) }
        if forget { UserDefaults.standard.removeObject(forKey: saved) } else { UserDefaults.standard.set(["keys": [String]()], forKey: saved) }
        return changed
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

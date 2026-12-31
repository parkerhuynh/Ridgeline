import RidgelineCore
import SwiftUI

/// The widgets on the desktop. Drag one to move it. In the editor they can also be added, resized and changed.
@MainActor final class HomeScreen: ObservableObject {
    /// What one widget's view watches, so changing one doesn't draw the others again.
    final class Live: ObservableObject {
        @Published var tile: Tile
        @Published var editing = false
        @Published var picked = false
        var size = CGSize.zero, resized: () -> Void = {}
        init(_ tile: Tile) { self.tile = tile }
    }
    private final class Slot {
        let live: Live, panel: NSPanel
        var shown = false
        init(_ live: Live, _ panel: NSPanel) { (self.live, self.panel) = (live, panel) }
    }
    /// Lines that show while something is being lined up.
    final class Lines: ObservableObject { @Published var x: CGFloat?; @Published var y: CGFloat? }

    let model: Model, media: Media, voice: Voice, notices: Notices, notch: Notch, feed = Feed()
    @Published private(set) var tiles: [Tile] = []
    @Published var picked: String? { didSet { if picked != oldValue { mark() } } }
    @Published private(set) var canUndo = false
    private(set) var editing = false
    var lift: () -> CGFloat = { 0 }, cover: (Bool) -> Void = { _ in } // cover: brings the wallpaper over your windows while you edit
    private var slots: [String: Slot] = [:], shown = false, focusing = false, monitor: Any?, pinned: (id: String, corner: CGPoint)?
    private var past: [[Tile]] = [], pastKey = "", pastAt = Date.distantPast
    private var studio: KeyPanel?, sheets: [(panel: NSPanel, lines: Lines, screen: NSScreen)] = []
    static let rim: CGFloat = 6 // how far outside a widget its outline is drawn
    static let bleed: CGFloat = 16 // room around a widget for its shadow and handles
    private static let over = NSWindow.Level(rawValue: 2)

    init(model: Model, media: Media, voice: Voice, notices: Notices, notch: Notch) {
        (self.model, self.media, self.voice, self.notices, self.notch) = (model, media, voice, notices, notch)
        if let saved = Tile.read(Prefs.text("tiles")) { tiles = saved } else { tiles = Self.first(); save() }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self.map { event.type == .keyDown ? $0.key(event) : $0.press(event) } ?? event }
        }
    }

    /// What was always on the desktop before 0.7, minus anything that had been hidden.
    static func first() -> [Tile] {
        func on(_ key: String) -> Bool { Prefs.store.object(forKey: key) as? Bool ?? true }
        var all: [Tile] = []
        if on("podium") { all.append(Tile(TileKind.podium.rawValue, width: 300, h: -1, v: -1, x: 40, y: 28)) }
        if on("closet") { all.append(Tile(TileKind.closet.rawValue, width: 400, h: 1, v: -1, x: 40, y: 28)) }
        if on("media") { all.append(Tile(TileKind.music.rawValue, width: 320, v: -1, y: 88, more: on("vantage") ? [:] : ["idle": "Disappear"])) }
        else if on("vantage") { all.append(Tile(TileKind.voice.rawValue, width: 320, v: -1, y: 88)) }
        return all
    }

    /// The widgets that can be seen now on the main screen.
    var windows: [NSWindow] { slots.values.filter { $0.shown && $0.panel.screen == NSScreen.screens.first }.map(\.panel) }
    var kinds: Set<String> { Set(tiles.map(\.kind)) }

    // MARK: Showing

    /// Safe to call often: nothing happens unless something changed.
    func match(_ on: Bool, focusing: Bool) {
        (shown, self.focusing) = (on, focusing)
        sync()
        if on || editing { feed.tick(kinds, notices: notices); if kinds.contains(TileKind.scores.rawValue) { notch.scores.tick(shown: true) } }
    }

    /// Makes the panels follow `tiles`.
    func sync() {
        for (id, slot) in slots where !tiles.contains(where: { $0.id == id }) { slot.panel.orderOut(nil); slots[id] = nil }
        for tile in tiles {
            let slot = slots[tile.id] ?? make(tile)
            if slot.live.tile != tile { slot.live.tile = tile }
            settle(slot)
            let on = editing || shown && !(focusing && tile.on("focus") && (Prefs.on("focusHides") || tile.h == 0 && tile.v < 0)) // the timer itself sits at the bottom, in the middle
            guard slot.shown != on else { continue }
            slot.shown = on
            if on { slot.panel.alphaValue = 0; slot.panel.orderFront(nil) }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; slot.panel.animator().alphaValue = on ? 1 : 0 }) { MainActor.assumeIsolated { if !slot.shown { slot.panel.orderOut(nil) } } }
        }
    }

    private func make(_ tile: Tile) -> Slot {
        let live = Live(tile), panel = desktopPanel(TileView(live: live, home: self), fits: false)
        live.editing = editing
        if editing { panel.level = .floating }
        let slot = Slot(live, panel)
        live.resized = { [weak self, weak slot] in if let slot { self?.settle(slot) } }
        slots[tile.id] = slot
        return slot
    }

    /// Puts a panel where its widget belongs.
    private func settle(_ slot: Slot) {
        guard moving != slot.live.tile.id, let at = tiles.firstIndex(where: { $0.id == slot.live.tile.id }), let screen = screen(tiles[at]) else { return }
        let size = CGSize(width: max(slot.live.size.width, 1), height: max(slot.live.size.height, 1)), area = area(screen)
        var frame = tiles[at].frame(size, in: area)
        if let pinned, pinned.id == tiles[at].id { // while it's being resized its top left corner stays put
            frame = kept(CGRect(x: pinned.corner.x, y: pinned.corner.y - size.height, width: size.width, height: size.height), in: area)
            var next = tiles[at]
            next.put(frame, in: area)
            if next != tiles[at] { tiles[at] = next; slot.live.tile = next }
        }
        let outer = frame.insetBy(dx: -Self.bleed, dy: -Self.bleed)
        if slot.panel.frame != outer { slot.panel.setFrame(outer, display: true) }
    }

    private func screen(_ tile: Tile) -> NSScreen? { NSScreen.screens.first { !tile.screen.isEmpty && $0.key == tile.screen } ?? NSScreen.screens.first }
    private func area(_ screen: NSScreen) -> CGRect {
        var area = screen.visibleFrame
        if screen == NSScreen.screens.first { let up = lift(); area.origin.y += up; area.size.height -= up }
        return area
    }
    private func inner(_ slot: Slot) -> CGRect { slot.panel.frame.insetBy(dx: Self.bleed, dy: Self.bleed) }

    // MARK: Changing

    private func save() { let text = Tile.write(tiles); if text != Prefs.text("tiles") { Prefs.store.set(text, forKey: "tiles") } }

    /// Moving a slider is one step to undo, not a hundred.
    private func remember(_ key: String) {
        defer { pastAt = Date() }
        if !key.isEmpty, key == pastKey, Date().timeIntervalSince(pastAt) < 1.5 { return }
        pastKey = key
        past = past.suffix(49) + [tiles]
        canUndo = true
    }
    func undo() {
        guard let last = past.popLast() else { return }
        (tiles, pinned, pastKey, canUndo) = (last, nil, "", !past.isEmpty)
        if let picked, !tiles.contains(where: { $0.id == picked }) { self.picked = nil }
        done()
    }
    private func done() { sync(); mark(); save() }

    func change(_ id: String, _ key: String, _ change: (inout Tile) -> Void) {
        guard let at = tiles.firstIndex(where: { $0.id == id }) else { return }
        var next = tiles[at]
        change(&next)
        guard next != tiles[at] else { return }
        remember(id + key)
        tiles[at] = next
        done()
    }
    func set(_ id: String, _ key: String, _ value: String) { change(id, key) { $0.more[key] = value } }

    /// New ones arrive in the middle, a little below the last one if that spot is taken.
    func add(_ kind: TileKind) {
        remember("")
        var tile = Tile(kind.rawValue, width: kind.width)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }), screen != NSScreen.screens.first { tile.screen = screen.key }
        while tiles.contains(where: { $0.h == 0 && $0.v == 0 && $0.screen == tile.screen && abs($0.x - tile.x) < 10 && abs($0.y - tile.y) < 10 }), tile.x < 400 { tile.x += 30; tile.y -= 30 }
        tiles.append(tile)
        done()
        picked = tile.id
    }
    func copy(_ id: String) {
        guard let old = tiles.first(where: { $0.id == id }) else { return }
        remember("")
        var tile = old
        tile.id = UUID().uuidString
        tile.x += tile.h > 0 ? -30 : 30
        tile.y += tile.v < 0 ? 30 : tile.v > 0 ? 30 : -30
        tiles.append(tile)
        done()
        picked = tile.id
    }
    func remove(_ id: String) {
        remember("")
        tiles.removeAll { $0.id == id }
        if picked == id { picked = nil }
        done()
    }
    /// The look of one widget, on all of them.
    func dressAll(like id: String) {
        guard let one = tiles.first(where: { $0.id == id }) else { return }
        remember("")
        for at in tiles.indices { for option in TileKind.looks where option.key != "align" { tiles[at].more[option.key] = one.text(option.key) } }
        done()
    }
    func startOver() { remember(""); picked = nil; tiles = Self.first(); done() }

    // MARK: Editing

    func toggle() { editing ? finish() : edit(nil) }

    func edit(_ id: String?) {
        if editing { picked = id; return }
        editing = true
        cover(true)
        for screen in NSScreen.screens {
            let lines = Lines(), panel = desktopPanel(LinesView(lines: lines) { [weak self] in self?.picked = nil })
            panel.level = Self.over
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            sheets.append((panel, lines, screen))
        }
        for slot in slots.values { slot.panel.level = .floating; slot.live.editing = true }
        sync()
        for slot in slots.values { slot.panel.orderFrontRegardless() }
        let made = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        made.isReleasedWhenClosed = false
        made.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        made.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        made.backgroundColor = .clear
        made.isOpaque = false
        made.hasShadow = true
        made.hidesOnDeactivate = false
        made.contentView = ClickThroughHost(rootView: Studio(home: self).font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain).environment(\.colorScheme, .dark).tint(warm))
        studio = made
        picked = id
        placeStudio(false)
        made.makeKeyAndOrderFront(nil)
    }

    func finish() {
        guard editing else { return }
        (editing, picked, pinned) = (false, nil, nil)
        (past, canUndo) = ([], false)
        studio?.orderOut(nil)
        studio = nil
        sheets.forEach { $0.panel.orderOut(nil) }
        sheets = []
        cover(false)
        for slot in slots.values { slot.panel.level = desktopLevel; slot.live.editing = false; if slot.shown { slot.panel.orderFront(nil) } }
        sync()
        save()
    }

    private func mark() {
        for (id, slot) in slots where slot.live.picked != (id == picked) { slot.live.picked = id == picked }
        placeStudio(true)
    }

    /// On the side of the screen away from the widget you're changing.
    private func placeStudio(_ glide: Bool) {
        guard let studio else { return }
        let slot = picked.flatMap { slots[$0] }, screen = slot?.panel.screen ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.screens.first
        guard let area = screen?.visibleFrame else { return }
        let left = slot.map { inner($0).midX > area.midX } ?? (studio.frame.width > 1 && studio.frame.midX < area.midX), size = NSSize(width: 372, height: min(660, area.height - 60))
        let frame = NSRect(x: left ? area.minX + 24 : area.maxX - size.width - 24, y: area.midY - size.height / 2, width: size.width, height: size.height)
        guard studio.frame != frame else { return }
        if glide, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { NSAnimationContext.runAnimationGroup { $0.duration = 0.35; $0.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); studio.animator().setFrame(frame, display: true) } } else { studio.setFrame(frame, display: true) }
    }

    private func key(_ event: NSEvent) -> NSEvent? {
        guard editing, let studio, event.window === studio else { return event }
        if event.keyCode == 53 { if picked == nil { finish() } else { picked = nil }; return nil }
        guard !(studio.firstResponder is NSTextView) else { return event }
        let command = event.modifierFlags.contains(.command), step = event.modifierFlags.contains(.shift) ? 10.0 : 1
        if command, event.charactersIgnoringModifiers == "z" { undo(); return nil }
        guard let id = picked else { return event }
        switch event.keyCode {
        case 51, 117: remove(id)
        case 123: nudge(id, -step, 0)
        case 124: nudge(id, step, 0)
        case 125: nudge(id, 0, -step)
        case 126: nudge(id, 0, step)
        default:
            guard command, event.charactersIgnoringModifiers == "d" else { return event }
            copy(id)
        }
        return nil
    }
    private func nudge(_ id: String, _ dx: Double, _ dy: Double) {
        guard let slot = slots[id], let screen = screen(slot.live.tile) else { return }
        let area = area(screen), frame = kept(inner(slot).offsetBy(dx: dx, dy: dy), in: area)
        pinned = nil
        change(id, "nudge") { $0.put(frame, in: area) }
    }

    // MARK: The pointer

    private var moving: String?
    private enum Grip { case move, wide, size, remove }
    private func grip(_ at: CGPoint, _ box: CGRect) -> Grip {
        if hypot(at.x - box.minX, at.y - box.maxY) < 15 { return .remove }
        if hypot(at.x - box.maxX, at.y - box.minY) < 18 { return .size }
        return abs(at.x - box.maxX) < 11 && abs(at.y - box.midY) < 24 ? .wide : .move
    }

    /// Where the pointer was when this happened, even if the app only gets to it later.
    private static func place(_ event: NSEvent) -> CGPoint {
        guard let at = event.cgEvent?.location, let screen = NSScreen.screens.first else { return NSEvent.mouseLocation }
        return CGPoint(x: at.x, y: screen.frame.maxY - at.y) // Core Graphics counts from the top
    }

    /// A press that doesn't move is an ordinary click, and goes on to the widget's own buttons.
    private func press(_ event: NSEvent) -> NSEvent? {
        guard let (id, slot) = slots.first(where: { $0.value.panel === event.window }), editing || Prefs.on("tilesMove"), !event.modifierFlags.contains(.control) else { return event }
        let start = Self.place(event), box = inner(slot), old = slot.live.tile
        var held = Grip.move, moved = false
        if editing {
            held = grip(start, box.insetBy(dx: -Self.rim, dy: -Self.rim))
            if held == .remove { remove(id); return nil }
            picked = id
            slot.panel.orderFrontRegardless()
        }
        defer { sheets.forEach { ($0.lines.x, $0.lines.y) = (nil, nil) } }
        while let next = NSApp.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            let now = Self.place(next), dx = now.x - start.x, dy = now.y - start.y
            if next.type == .leftMouseUp {
                if !moved, !editing { NSApp.postEvent(next, atStart: true); return event }
                break
            }
            if !moved {
                guard hypot(dx, dy) >= 4 else { continue }
                moved = true
                if editing { remember("") }
                pinned = held == .move ? nil : (id, CGPoint(x: box.minX, y: box.maxY))
            }
            guard let at = tiles.firstIndex(where: { $0.id == id }) else { return nil }
            switch held {
            case .wide: tiles[at].width = min(max(old.width + dx / old.scale, 90), 1200)
            case .size: tiles[at].scale = min(max(old.scale * (box.width + dx) / box.width, 0.5), 4)
            default:
                moving = id
                guard let screen = NSScreen.screens.first(where: { $0.frame.contains(now) }) else { continue }
                let area = area(screen), others = slots.values.filter { $0 !== slot && $0.shown && $0.panel.screen == screen }.map(inner)
                let want = kept(box.offsetBy(dx: dx, dy: dy), in: area)
                let line = next.modifierFlags.contains(.command) ? (frame: want, x: nil, y: nil) : lined(want, with: others, in: area) // Command moves freely
                let frame = kept(line.frame, in: area)
                slot.panel.setFrameOrigin(NSPoint(x: frame.minX - Self.bleed, y: frame.minY - Self.bleed))
                for sheet in sheets { (sheet.lines.x, sheet.lines.y) = sheet.screen == screen ? (line.x.map { $0 - screen.frame.minX }, line.y.map { screen.frame.maxY - $0 }) : (nil, nil) }
                continue
            }
            slot.live.tile = tiles[at] // it says its new size a moment later, and settles then
        }
        guard moved else { return nil }
        if held == .move, let at = tiles.firstIndex(where: { $0.id == id }), let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? slot.panel.screen {
            tiles[at].screen = screen == NSScreen.screens.first ? "" : screen.key
            tiles[at].put(inner(slot), in: area(screen))
        }
        moving = nil
        done()
        if editing { placeStudio(true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in if self?.pinned?.id == id { self?.pinned = nil; self?.save() } }
        return nil
    }
}

extension NSScreen {
    /// The same for a display every time it's plugged in.
    var key: String {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID, let id = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return localizedName }
        return CFUUIDCreateString(nil, id) as String
    }
}

/// Covers the wallpaper while editing. Clicking it lets go of the widget you picked.
private struct LinesView: View {
    @ObservedObject var lines: HomeScreen.Lines
    let letGo: () -> Void
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.18).contentShape(Rectangle()).onTapGesture(perform: letGo).accessibilityHidden(true)
            if let x = lines.x { Rectangle().fill(warm.opacity(0.8)).frame(width: 1).offset(x: x) }
            if let y = lines.y { Rectangle().fill(warm.opacity(0.8)).frame(height: 1).offset(y: y) }
        }
        .ignoresSafeArea()
    }
}

/// What the widgets read by themselves. Only the kinds on the desktop are looked up.
@MainActor final class Feed: ObservableObject {
    @Published private(set) var chats: [Library.Message] = []
    @Published private(set) var notes: [Library.Note] = []
    @Published private(set) var calls: [Library.Call] = []
    @Published private(set) var allowed = true
    @Published private(set) var processor = 0.0
    @Published private(set) var memory = 0.0
    @Published private(set) var disk: (left: Int64, all: Int64) = (0, 1)
    @Published private(set) var battery: (percent: Int, charging: Bool, plugged: Bool)?
    private var read = Date.distantPast, had: Set<String> = [], newest: Int?, loaded = Date.distantPast, reading = false

    func tick(_ kinds: Set<String>, notices: Notices) {
        let now = Date(), library: Set<String> = [TileKind.messages.rawValue, TileKind.notes.rawValue, TileKind.calls.rawValue], wanted = kinds.intersection(library)
        let new = notices.all.first?.id
        if !wanted.isEmpty, !reading, wanted != had || new != newest || now.timeIntervalSince(read) > 60 {
            (read, had, newest, reading) = (now, wanted, new, true)
            Task {
                let found = await Task.detached { (wanted.contains(TileKind.messages.rawValue) ? Library.chats(12) : [], wanted.contains(TileKind.notes.rawValue) ? Library.readNotes(limit: 10) : [], wanted.contains(TileKind.calls.rawValue) ? Library.readCalls(10) : [], Library.allowed) }.value
                if chats != found.0 { chats = found.0 }
                if notes != found.1 { notes = found.1 }
                if calls != found.2 { calls = found.2 }
                if allowed != found.3 { allowed = found.3 }
                reading = false
            }
        }
        guard now.timeIntervalSince(loaded) > 4 else { return }
        loaded = now
        if kinds.contains(TileKind.mac.rawValue) {
            processor = MacLoad.processor
            let used = MacLoad.memory
            memory = used.all > 0 ? used.used / used.all : 0
            if let room = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) { disk = (room.volumeAvailableCapacityForImportantUsage ?? 0, Int64(room.volumeTotalCapacity ?? 1)) }
        }
        if kinds.contains(TileKind.battery.rawValue) {
            let next = Battery.now
            if next?.percent != battery?.percent || next?.plugged != battery?.plugged || next?.charging != battery?.charging { battery = next }
        }
    }
}

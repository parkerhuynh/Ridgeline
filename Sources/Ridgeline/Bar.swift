import RidgelineCore
import SwiftUI

/// Clear windows over two of Apple's own menu bar items. The far right corner, with the time, opens Ridgeline's notifications, the month and the rest of your day. The switches next to it open Ridgeline's controls.
@MainActor final class DayBar {
    private var covers: [String: NSPanel] = [:]
    private let time: () -> Void, switches: () -> Void
    init(time: @escaping () -> Void, switches: @escaping () -> Void) { (self.time, self.switches) = (time, switches) }

    private final class Cover: NSView {
        var clicked: () -> Void = {}, name = ""
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { clicked() }
        override func rightMouseDown(with event: NSEvent) { clicked() }
        override func draw(_ rect: NSRect) { NSColor(white: 0, alpha: 0.01).setFill(); rect.fill() } // fully clear parts let clicks through
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .button }
        override func accessibilityLabel() -> String? { name }
        override func accessibilityPerformPress() -> Bool { clicked(); return true }
    }
    /// macOS keeps ordinary windows out of the menu bar.
    private final class Pane: NSPanel { override func constrainFrameRect(_ frame: NSRect, to _: NSScreen?) -> NSRect { frame } }

    /// The time's width changes with its words, so this is called every second.
    func match() {
        var wanted: [String: (NSRect, String, () -> Void)] = [:]
        for (at, screen) in NSScreen.screens.enumerated() {
            let places = Self.places(on: screen)
            if Prefs.on("plainTime"), let place = places.time { wanted["time\(at)"] = (place, "Notifications and calendar", time) }
            if Prefs.on("ownControls"), let place = places.switches { wanted["switches\(at)"] = (place, "Controls", switches) }
        }
        for (key, cover) in covers where wanted[key] == nil { cover.orderOut(nil) }
        for (key, (place, name, action)) in wanted {
            let cover = covers[key] ?? {
                let made = Pane(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false), view = Cover()
                made.isReleasedWhenClosed = false
                made.level = .popUpMenu // above the bar's own items on every version of macOS
                made.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
                made.backgroundColor = .clear
                made.isOpaque = false
                made.hasShadow = false
                made.hidesOnDeactivate = false
                made.canHide = false
                (view.name, view.clicked) = (name, action)
                made.contentView = view
                covers[key] = made
                return made
            }()
            if cover.frame != place { cover.setFrame(place, display: true) }
            if !cover.isVisible { cover.orderFrontRegardless() }
        }
    }

    /// Where the time and the switches are. The time always reaches the very corner of the screen.
    private static func places(on screen: NSScreen) -> (time: NSRect?, switches: NSRect?) {
        let area = screen.frame, high = area.maxY - screen.visibleFrame.maxY
        guard high > 5 else { return (nil, nil) } // no bar, such as over a full screen app
        func strip(_ from: CGFloat, _ to: CGFloat) -> NSRect { NSRect(x: from, y: area.maxY - high, width: to - from, height: high) }
        // macOS says which item is which once Ridgeline has Accessibility permission, for the screen with the menu bar.
        if screen == NSScreen.screens.first, let time = BarIcons.apple("com.apple.menuextra.clock"), time.maxX > area.maxX - 60 {
            return (strip(time.minX - 6, area.maxX), BarIcons.apple("com.apple.menuextra.controlcenter").flatMap { $0.width > 0 && $0.minX > area.midX ? strip($0.minX - 6, min($0.maxX + 6, time.minX - 6)) : nil })
        }
        // Without it, the item furthest right is the time and the one before it the switches.
        let top = NSScreen.screens.first?.frame.maxY ?? 0, all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let items = all.compactMap { one -> NSRect? in
            guard one[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.statusWindow)), one[kCGWindowOwnerPID as String] as? pid_t != getpid(), let bounds = one[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return NSRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
        }.filter { abs($0.maxY - area.maxY) < 8 && $0.maxX <= area.maxX + 1 && $0.minX >= area.minX && $0.width < 320 }.sorted { $0.maxX > $1.maxX }
        guard let time = items.first, time.maxX > area.maxX - 40 else { return (strip(area.maxX - 134, area.maxX), nil) } // about as wide as the time usually is
        let next = items.dropFirst().first { $0.maxX <= time.minX + 2 && $0.maxX > time.minX - 20 && $0.width < 70 }
        return (strip(time.minX, area.maxX), next.map { strip($0.minX, time.minX) })
    }
}

/// Every icon in the menu bar, and moving them the way you would: holding Command and dragging.
@MainActor final class BarIcons: ObservableObject {
    struct Icon: Identifiable, Equatable { let id: String, name: String, bundle: String, frame: CGRect } // measured down from the top left
    @Published private(set) var icons: [Icon] = [] // the ones you can see
    @Published private(set) var all: [Icon] = [] // and the ones pushed off the screen
    @Published private(set) var said = ""
    @Published private(set) var moving = false
    /// Keeps the notch open and out of the way while icons move.
    static var hold: (Bool) -> Void = { _ in }

    nonisolated private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var found: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &found) == .success ? found : nil
    }
    nonisolated private static func frame(_ element: AXUIElement) -> CGRect {
        var origin = CGPoint.zero, size = CGSize.zero
        if let at = value(element, kAXPositionAttribute), CFGetTypeID(at) == AXValueGetTypeID() { AXValueGetValue(at as! AXValue, .cgPoint, &origin) }
        if let area = value(element, kAXSizeAttribute), CFGetTypeID(area) == AXValueGetTypeID() { AXValueGetValue(area as! AXValue, .cgSize, &size) }
        return CGRect(origin: origin, size: size)
    }
    nonisolated private static func items(_ pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let bar = value(app, "AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        return value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static var known: [String: AXUIElement] = [:]
    /// Where one of Apple's own items is.
    static func apple(_ id: String) -> CGRect? {
        guard Snapper.allowed else { return nil }
        if let item = known[id], value(item, kAXIdentifierAttribute) as? String == id { return frame(item) }
        guard let center = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first else { return nil }
        for item in items(center.processIdentifier) { if let name = value(item, kAXIdentifierAttribute) as? String { known[name] = item } }
        return known[id].map(frame)
    }

    func look() async {
        guard Snapper.allowed, let screen = NSScreen.screens.first else { (icons, all) = ([], []); return }
        let apps = NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0.localizedName ?? "", $0.bundleIdentifier ?? "") }, from = screen.auxiliaryTopRightArea?.minX ?? 0, wide = screen.frame.width
        all = await Task.detached { () -> [Icon] in
            apps.flatMap { pid, name, bundle in
                Self.items(pid).enumerated().compactMap { at, item -> Icon? in
                    let id = Self.value(item, kAXIdentifierAttribute) as? String ?? "", place = Self.frame(item)
                    // Apple keeps the time and the switches where they are. One with no width isn't showing.
                    guard !["com.apple.menuextra.clock", "com.apple.menuextra.controlcenter"].contains(id), (6..<400).contains(place.width), place.minY < 40, place.maxX <= wide else { return nil }
                    let label = Self.value(item, kAXDescriptionAttribute) as? String ?? ""
                    return Icon(id: "\(bundle.isEmpty ? name : bundle) \(id.isEmpty ? "\(at)" : id)", name: bundle.hasPrefix("com.apple.") && !label.isEmpty ? label : name, bundle: bundle, frame: place)
                }
            }.sorted { $0.frame.minX < $1.frame.minX }
        }.value
        icons = all.filter { $0.frame.minX >= from }
    }

    func move(_ from: Int, to: Int) {
        guard from != to, icons.indices.contains(from), icons.indices.contains(to), !moving else { return }
        let one = icons[from], end = to > from ? icons[to].frame.maxX - 2 : icons[to].frame.minX + 2
        moving = true
        said = ""
        Self.hold(true)
        Task {
            await Self.drag(one, to: end)
            await look()
            if icons.firstIndex(where: { $0.id == one.id }) == from { said = "macOS keeps \(one.name) where it is" }
            Self.hold(false)
            moving = false
        }
    }

    /// Hidden icons sit left of a line that's wide enough to push them off the screen.
    static func isHidden(_ icon: Icon) -> Bool { Tidy.line.map { icon.frame.midX < $0.midX } ?? false }

    func hide(_ id: String, _ hidden: Bool) {
        guard !moving, Snapper.allowed, let tidy = Tidy.shared else { return }
        moving = true
        said = ""
        Self.hold(true)
        Task {
            if hidden { Prefs.store.set(true, forKey: "barHides") }
            tidy.open(true) // everything has to be on the screen to be moved
            try? await Task.sleep(for: .seconds(0.7))
            await settle()
            var want = Set(all.filter(Self.isHidden).map(\.id))
            tell("wanted \(want)")
            if hidden { want.insert(id) } else { want.remove(id) }
            // The bar can shift under the pointer and give it the wrong icon. Whatever isn't where it should be goes back.
            for _ in 0..<4 {
                let wrong = all.filter { Self.isHidden($0) != want.contains($0.id) }
                guard let one = wrong.first(where: { $0.id == id }) ?? wrong.first, let line = Tidy.line else { break }
                await Self.drag(one, to: want.contains(one.id) ? line.minX - 2 : (Tidy.tucked ?? line).maxX + 4)
                await settle()
                tell("dragged \(one.name) from \(one.frame.midX)")
            }
            if let one = all.first(where: { $0.id == id }), Self.isHidden(one) != hidden { said = "macOS keeps \(one.name) where it is" }
            if !all.contains(where: { Self.isHidden($0) && $0.bundle != Bundle.main.bundleIdentifier }) { Prefs.store.set(false, forKey: "barHides") }
            tidy.open(false)
            try? await Task.sleep(for: .seconds(0.5))
            await look()
            Self.hold(false)
            moving = false
        }
    }

    /// Only for the build's own check.
    private func tell(_ what: String) {
        guard CommandLine.arguments.contains("--test") else { return }
        NSLog("\(what): \(all.map { "\($0.name) \(Int($0.frame.minX))-\(Int($0.frame.maxX))" }), line \(Tidy.line.map { "\(Int($0.minX))-\(Int($0.maxX))" } ?? "none")")
    }

    /// Looks until nothing has moved for a moment.
    private func settle() async {
        var last: [Icon] = []
        for _ in 0..<12 {
            await look()
            if all == last { return }
            last = all
            try? await Task.sleep(for: .seconds(0.35))
        }
    }

    /// Holds Command and drags one along the bar, then puts the pointer back.
    private static func drag(_ one: Icon, to x: CGFloat) async {
        let start = CGPoint(x: one.frame.midX, y: one.frame.midY), end = CGPoint(x: x, y: start.y), back = CGEvent(source: nil)?.location
            await Task.detached {
                func send(_ kind: CGEventType, _ at: CGPoint, _ keys: CGEventFlags) {
                    let event = CGEvent(mouseEventSource: CGEventSource(stateID: .combinedSessionState), mouseType: kind, mouseCursorPosition: at, mouseButton: .left)
                    event?.flags = keys
                    event?.post(tap: .cghidEventTap)
                    usleep(16000)
                }
                send(.mouseMoved, start, [])
                send(.leftMouseDown, start, .maskCommand)
                usleep(90000)
                for step in 1...18 { send(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * Double(step) / 18, y: start.y), .maskCommand) }
                usleep(140000)
                send(.leftMouseUp, end, .maskCommand)
                if let back { CGWarpMouseCursorPosition(back) }
                usleep(500000) // the others slide over
            }.value
    }
}

/// The icons in a row, to drag around.
struct BarRow: View {
    @ObservedObject var bar: BarIcons
    @State private var held: (id: String, by: CGFloat)?
    private static let step: CGFloat = 46
    private static let symbols = ["wifi": "wifi", "battery": "battery.75percent", "bluetooth": "dot.radiowaves.left.and.right", "sound": "speaker.wave.2.fill", "volume": "speaker.wave.2.fill", "display": "sun.max.fill", "focus": "moon.fill", "nowplaying": "play.circle", "now-playing": "play.circle", "airdrop": "airplayaudio", "screen": "rectangle.on.rectangle", "user": "person.crop.circle", "keyboard": "keyboard", "spotlight": "magnifyingglass", "siri": "waveform", "input": "character.bubble"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !bar.icons.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(Array(bar.icons.enumerated()), id: \.element.id) { at, icon in
                            Self.picture(icon).frame(width: Self.step, height: 46).contentShape(Rectangle())
                                .offset(x: shift(at)).zIndex(held?.id == icon.id ? 1 : 0).scaleEffect(held?.id == icon.id ? 1.18 : 1)
                                .animation(held?.id == icon.id ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: held?.by)
                                .gesture(DragGesture(minimumDistance: 3).onChanged { held = (icon.id, $0.translation.width) }.onEnded { drag in
                                    let to = place(at, drag.translation.width)
                                    held = nil
                                    bar.move(at, to: to)
                                })
                                .help(icon.name).accessibilityLabel(icon.name)
                                .accessibilityAction(named: "Move left") { bar.move(at, to: at - 1) }.accessibilityAction(named: "Move right") { bar.move(at, to: at + 1) }
                        }
                    }
                }
                .opacity(bar.moving ? 0.4 : 1).disabled(bar.moving)
            }
            Text(bar.moving ? "Moving it in the bar" : !bar.said.isEmpty ? bar.said : bar.icons.isEmpty ? (Snapper.allowed ? "No icons of your own up there yet." : "Needs Accessibility permission.") : "Drag them into the order you want. The switches and the time always stay at the right.").foregroundStyle(quiet)
        }
        .task { while !Task.isCancelled { if held == nil, !bar.moving { await bar.look() }; try? await Task.sleep(for: .seconds(3)) } }
    }
    private func place(_ at: Int, _ by: CGFloat) -> Int { min(max(at + Int((by / Self.step).rounded()), 0), bar.icons.count - 1) }
    /// The one you hold follows the pointer, and the ones it passes step aside.
    private func shift(_ at: Int) -> CGFloat {
        guard let held, let from = bar.icons.firstIndex(where: { $0.id == held.id }) else { return 0 }
        if at == from { return held.by }
        let to = place(from, held.by)
        return from < at && at <= to ? -Self.step : to <= at && at < from ? Self.step : 0
    }
    @ViewBuilder static func picture(_ icon: BarIcons.Icon) -> some View {
        let id = icon.id.lowercased()
        if icon.bundle == Bundle.main.bundleIdentifier { Image(systemName: "mountain.2").font(.system(size: 16)) }
        else if icon.bundle.hasPrefix("com.apple."), let symbol = symbols.first(where: { id.contains($0.key) })?.value { Image(systemName: symbol).font(.system(size: 16)) }
        else if let app = appIcon(icon.bundle) { Image(nsImage: app).resizable().frame(width: 26, height: 26) } else { Text(icon.name.prefix(2)).fontWeight(.semibold) }
    }
}

struct DayView: View {
    @ObservedObject var model: Model
    @State private var month = Date()
    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 4) {
                    Text(month.formatted(.dateTime.month(.wide).year())).font(.system(size: 22, weight: .light))
                    Spacer()
                    arrow("chevron.left", "Last month", -1)
                    arrow("chevron.right", "Next month", 1)
                }
                let calendar = Calendar.current, first = calendar.firstWeekday - 1, letters = calendar.veryShortWeekdaySymbols, today = calendar.component(.day, from: Date()), here = calendar.isDate(month, equalTo: Date(), toGranularity: .month)
                Grid(horizontalSpacing: 0, verticalSpacing: 6) {
                    GridRow { ForEach(0..<7, id: \.self) { Text(letters[(first + $0) % 7]).foregroundStyle(quiet).frame(width: 54) } }
                    ForEach(Array(monthGrid(month).enumerated()), id: \.offset) { _, week in
                        GridRow {
                            ForEach(0..<7, id: \.self) { at in
                                let day = week[at], isToday = here && day == today
                                Text(day.map(String.init) ?? "").monospacedDigit().fontWeight(isToday ? .semibold : .regular)
                                    .foregroundStyle(isToday ? Color(nsColor: NSColor(hex: "#14181f")) : here && (day ?? 0) < today ? quiet.opacity(0.6) : bright)
                                    .frame(width: 54, height: 32).background(Capsule().fill(isToday ? warm : .clear).padding(.horizontal, 8))
                                    .overlay(alignment: .bottom) { if let day, marked.contains(day) { Circle().fill(warm).frame(width: 4, height: 4) } }
                            }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 15) {
                Text("Rest of today").font(.system(size: 17, weight: .semibold))
                if model.coming.isEmpty { Text("Nothing else today").foregroundStyle(quiet) }
                ForEach(Array(model.coming.prefix(8).enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 14) {
                        Text(item.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(quiet).monospacedDigit().frame(width: 72, alignment: .trailing)
                        Rectangle().fill(warm).frame(width: 2, height: 16)
                        Text(item.title).lineLimit(1)
                        Spacer(minLength: 0)
                        if let link = item.link { Button("Join") { NSWorkspace.shared.open(link) }.buttonStyle(Pill()) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                if let p = model.podium, let name = p.tournament { HStack { Text(name).lineLimit(1); Spacer(); Text("\(p.daysAway) \(p.daysAway == 1 ? "day" : "days")").foregroundStyle(warm) } }
                if let sun = model.weather { Text("Sunset \(sun.sunset.formatted(date: .omitted, time: .shortened)), \(moonName(moonPhase(Date())))").foregroundStyle(quiet) }
                Button("Open Calendar") { openID("com.apple.iCal") }.buttonStyle(Pill()).padding(.top, 6)
            }
        }
        .frame(width: 380)
        .task(id: month) { marked = model.days(in: month) }
    }
    @State private var marked: Set<Int> = []
    private func arrow(_ icon: String, _ name: String, _ by: Int) -> some View {
        Button { month = Calendar.current.date(byAdding: .month, value: by, to: month) ?? month } label: { Image(systemName: icon).frame(width: 34, height: 34).contentShape(Rectangle()) }.accessibilityLabel(name)
    }
    private func moonName(_ phase: Double) -> String { ["new moon", "waxing crescent", "first quarter", "waxing gibbous", "full moon", "waning gibbous", "last quarter", "waning crescent"][Int((phase * 8).rounded()) % 8] }
}

/// Tucks menu bar icons away behind a dot. macOS keeps their order, so a wide gap pushes everything on its left out of sight.
@MainActor final class Tidy: NSObject {
    private var dot: NSStatusItem?, tuck: NSStatusItem?, never: NSStatusItem?, monitor: Any?, closing: DispatchWorkItem?, shown = false, deep = false, look = ""
    private static let wide: CGFloat = 10_000
    private(set) static weak var shared: Tidy?
    override init() { super.init(); Self.shared = self }
    /// Everything left of the first is hidden for good, and between it and the second is tucked away.
    static var line: NSRect? { shared?.never?.button?.window?.frame }
    static var tucked: NSRect? { shared?.tuck?.button?.window?.frame }

    func match() {
        let on = Prefs.on("tidy"), hides = Prefs.on("barHides")
        if on, dot == nil {
            // Beside the line that's already there, or they'd start out hidden behind it. macOS counts these places from the right.
            if never != nil, let place = Prefs.store.object(forKey: "NSStatusItem Preferred Position tidyNever") as? Double {
                Prefs.store.set(place - 2, forKey: "NSStatusItem Preferred Position tidyDot")
                Prefs.store.set(place - 1, forKey: "NSStatusItem Preferred Position tidyLine")
            }
            // Made from right to left. New ones start at the far left, so nothing is hidden until you drag it past the line.
            dot = made("tidyDot", #selector(click))
            tuck = made("tidyLine", nil)
            shown = !Prefs.on("tidyArranged")
            deep = shown
            look = ""
        } else if !on, dot != nil {
            [dot, tuck].compactMap { $0 }.forEach(NSStatusBar.system.removeStatusItem)
            (dot, tuck) = (nil, nil)
        }
        if on || hides, never == nil { never = made("tidyNever", nil); look = "" } else if !on, !hides, let old = never { NSStatusBar.system.removeStatusItem(old); never = nil }
        let points = on && Prefs.text("tidyShows") == "When I point at the bar"
        if points, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in MainActor.assumeIsolated { self?.pointed() } }
        } else if !points, let old = monitor { NSEvent.removeMonitor(old); monitor = nil }
        let next = Prefs.text("tidyMark") + "\(shown)\(deep)"
        if on || hides, next != look { look = next; draw() }
    }

    private func made(_ name: String, _ action: Selector?) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = name
        item.button?.target = self
        item.button?.action = action
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        return item
    }

    private func draw() {
        let mark = Prefs.text("tidyMark")
        dot?.button?.image = NSImage(systemSymbolName: mark == "Arrow" ? (shown ? "chevron.right" : "chevron.left") : mark == "Line" ? "line.diagonal" : shown ? "circle" : "circle.fill", accessibilityDescription: shown ? "Hide the tucked icons" : "Show the tucked icons")?
            .withSymbolConfiguration(.init(pointSize: mark == "Arrow" ? 11 : 7, weight: .semibold))
        dot?.length = 22
        for (line, open, name) in [(tuck, shown, "Icons left of this line are tucked away"), (never, deep, "Icons left of this line never show")] {
            line?.length = open ? 12 : Self.wide
            line?.button?.title = open ? (line === never ? "⦙" : "|") : ""
            line?.button?.toolTip = name
        }
    }

    /// While you're arranging, both lines show and nothing is hidden.
    func arrange(_ on: Bool) { Prefs.store.set(!on, forKey: "tidyArranged"); shown = on; deep = on; match() }

    /// Brings every icon onto the screen while one of them moves.
    func open(_ on: Bool) { shown = on; deep = on; match() }

    @objc private func click() {
        let special = NSApp.currentEvent?.modifierFlags.contains(.option) == true
        if !Prefs.on("tidyArranged") { return arrange(false) }
        shown ? hide() : show(all: special)
    }
    private func show(all: Bool = false) {
        shown = true
        deep = all
        match()
        wait()
    }
    private func hide() { shown = false; deep = false; match() }

    private func wait() {
        closing?.cancel()
        guard let seconds = ["After 2 seconds": 2.0, "After 10 seconds": 10][Prefs.text("tidyHides")] else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.shown, Prefs.on("tidyArranged") else { return }
            self.overBar ? self.wait() : self.hide() // not while you're reaching for one
        }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
    private var overBar: Bool {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.contains { $0.frame.contains(p) && p.y > $0.frame.maxY - 30 && p.x > $0.frame.midX }
    }
    private func pointed() { if !shown, overBar { show() } }

    /// macOS uses these two numbers for the room around every menu bar icon. Apps pick them up when they next open.
    static func space(_ look: String) {
        let points: Int? = ["Tight": 4, "Snug": 8][look]
        for key in ["NSStatusItemSpacing", "NSStatusItemSelectionPadding"] { CFPreferencesSetValue(key as CFString, points as CFNumber?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) }
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
}

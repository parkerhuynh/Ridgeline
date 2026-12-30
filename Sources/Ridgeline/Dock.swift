import RidgelineCore
import SwiftUI

struct DockApp: Identifiable {
    let url: URL
    let running: Bool, icon: NSImage
    var id: String { url.path }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var process: NSRunningApplication? { NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == url } }
}

@MainActor final class Dock: ObservableObject {
    @Published var apps: [DockApp] = []
    @Published var raised = false
    @Published private(set) var away = false // out of sight until the pointer touches the bottom edge
    @Published var iconSize: CGFloat = 36
    @Published private(set) var step: CGFloat = 54 // from one icon to the next
    private(set) var downloads = NSImage(), trash = NSImage()
    private(set) var lift: CGFloat = 0 // how far the widgets must move up
    private var panel: NSPanel!
    private static let headroom: CGFloat = 60
    private var monitor: Any?, watch: Timer?
    private let pointing = PointerWatch()
    @Published fileprivate var pointer: CGFloat? // along the row of icons, while it's over them

    init() {
        panel = desktopPanel(DockView(dock: self))
        pointing.moved = { [weak self] in self?.point($0) }
        panel.contentView?.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: pointing))
        // Watching the pointer needs no permission; watching keys would.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in self?.pointerMoved() }
    }

    /// Shows what is pinned in Apple's Dock, then anything else that is running.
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
        apps = ([finder] + pinned + running).filter { seen.insert($0.path).inserted }
            .map { DockApp(url: $0, running: runningPaths.contains($0.path), icon: dockPicture(NSWorkspace.shared.icon(forFile: $0.path))) }
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        downloads = Prefs.on("lamps") ? Folders.picture(lit: Folders.isNew(folder)) : dockPicture(NSWorkspace.shared.icon(forFile: folder.path))
        trash = dockPicture(NSImage(named: NSImage.trashEmptyName) ?? NSImage())

        // A short row sits between the widgets. A long one gets the whole width, and the widgets move up.
        let count = CGFloat(max(apps.count, 1) + (Prefs.on("dockExtras") ? 2 : 0)), fits = count * 54 <= screen.frame.width - 800
        step = min(54, (screen.frame.width - 80) / count)
        iconSize = step * 2 / 3
        away = Prefs.on("dockAway")
        lift = fits || away ? 0 : iconSize + 24
        panel.ignoresMouseEvents = away && !raised
        let size = NSSize(width: count * step + 24, height: iconSize + 24 + Self.headroom) // the row, and room above for the peak and the name
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 8,
                              width: size.width, height: size.height), display: true)
        panel.orderFront(nil)
    }

    private func point(_ place: NSPoint?) {
        let x = place.flatMap { $0.y < panel.frame.height - Self.headroom + 12 && (12..<panel.frame.width - 12).contains($0.x) ? $0.x - 12 : nil }
        guard x != pointer else { return }
        if (x == nil) != (pointer == nil) { withAnimation(.easeOut(duration: 0.18)) { pointer = x } } else { pointer = x }
        look(at: x)
    }

    // MARK: Window pictures

    let peek = Peek()
    private var looked: String?, wait: DispatchWorkItem?

    /// Resting on an app for a moment shows its windows.
    private func look(at x: CGFloat?) {
        let app = x.flatMap { x in apps.indices.contains(Int(x / step)) ? apps[Int(x / step)] : nil }
        guard app?.id != looked else { return }
        looked = app?.id
        wait?.cancel()
        guard Prefs.on("dockPeek"), let app, app.running else { return leave() }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.looked == app.id, let process = app.process, let screen = NSScreen.screens.first, let at = self.apps.firstIndex(where: { $0.id == app.id }) else { return }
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
        peek.hide()
    }
}

private struct DockView: View {
    @ObservedObject var dock: Dock
    @AppStorage("dockExtras") private var extras = true
    @Environment(\.accessibilityReduceMotion) private var still
    private var pointer: CGFloat { dock.pointer ?? 0 }
    private var over: Bool { dock.pointer != nil }

    private var names: [String] { dock.apps.map(\.name) + (extras ? ["Downloads", "Trash"] : []) }
    private var nearest: Int { max(0, min(names.count - 1, Int(pointer / dock.step))) }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(dock.apps.enumerated()), id: \.element.id) { index, app in
                DockIcon(app: app, size: dock.iconSize, hovering: over && nearest == index) {
                    NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
                    dock.lower()
                }
                .modifier(peak(index))
            }
            if extras {
                DownloadsAndTrash(size: dock.iconSize, icons: (dock.downloads, dock.trash), lower: dock.lower, peak: { peak(dock.apps.count + $0) })
            }
        }
        .overlay(alignment: .topLeading) {
            if over, names.indices.contains(nearest) {
                Text(names[nearest]).fontWeight(.medium).lineLimit(1).fixedSize()
                    .position(x: (CGFloat(nearest) + 0.5) * dock.step, y: still ? -12 : -dock.iconSize * 0.34 - 26)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.06, green: 0.09, blue: 0.12).opacity(dock.raised ? 0.88 : 0)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .opacity(dock.away && !dock.raised ? 0 : 1)
        .animation(.easeOut(duration: 0.2), value: dock.raised)
    }

    /// The icons themselves make a mountain under the pointer.
    private func peak(_ index: Int) -> Peak {
        Peak(up: over && !still ? rise(Double((CGFloat(index) + 0.5) * dock.step - pointer)) : 0, width: dock.step)
    }
}

private struct Peak: ViewModifier {
    let up: Double, width: CGFloat
    func body(content: Content) -> some View {
        content.scaleEffect(1 + 0.34 * up, anchor: .bottom).offset(y: -14 * up).frame(width: width)
            .animation(.easeOut(duration: 0.1), value: up)
    }
}

/// Follows the pointer even while another app is in front.
private final class PointerWatch: NSResponder {
    var moved: (NSPoint?) -> Void = { _ in }
    override func mouseEntered(with event: NSEvent) { moved(event.locationInWindow) }
    override func mouseMoved(with event: NSEvent) { moved(event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { moved(nil) }
}

/// An app's icon without its grey tile, at the same visual size as the others.
@MainActor private func dockPicture(_ icon: NSImage) -> NSImage {
    let side = 144
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    func canvas(_ data: UnsafeMutableRawPointer?) -> CGContext? {
        CGContext(data: data, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    var whole = CGRect(x: 0, y: 0, width: side, height: side)
    guard let picture = icon.cgImage(forProposedRect: &whole, context: nil, hints: nil) else { return icon }
    pixels.withUnsafeMutableBytes { canvas($0.baseAddress)?.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side)) }
    if Prefs.on("dockClear") { _ = removeTile(&pixels, side: side) }
    guard let (box, scale) = iconFit(pixels, side: side),
          let clear = pixels.withUnsafeMutableBytes({ canvas($0.baseAddress)?.makeImage() })?.cropping(to: box), let context = canvas(nil) else { return icon }
    let size = CGSize(width: box.width * scale, height: box.height * scale)
    context.interpolationQuality = .high
    context.draw(clear, in: CGRect(x: (Double(side) - size.width) / 2, y: (Double(side) - size.height) / 2, width: size.width, height: size.height))
    return context.makeImage().map { NSImage(cgImage: $0, size: NSSize(width: side / 2, height: side / 2)) } ?? icon
}

/// The two things in Apple's Dock that aren't apps.
private struct DownloadsAndTrash: View {
    let size: CGFloat, icons: (downloads: NSImage, trash: NSImage), lower: () -> Void, peak: (Int) -> Peak
    @State private var over = false
    @AppStorage("dockGrey") private var grey = false

    var body: some View {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        item("Downloads", icons.downloads) { NSWorkspace.shared.open(downloads) }.modifier(peak(0))
        item("Trash", icons.trash) {
            NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
        }
        .scaleEffect(over ? 1.15 : 1)
        .dropDestination(for: URL.self) { files, _ in
            NSWorkspace.shared.recycle(files.filter(\.isFileURL)) // the same as dragging to Apple's Trash, so it can be put back
            return true
        } isTargeted: { over = $0 }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")) }
            Button("Empty Trash…", action: empty)
        }
        .modifier(peak(1))
    }

    private func item(_ name: String, _ icon: NSImage, _ action: @escaping () -> Void) -> some View {
        Button { action(); lower() } label: {
            Image(nsImage: icon).resizable().frame(width: size, height: size).saturation(grey ? 0 : 1).padding(.bottom, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name)
    }

    /// Finder does the emptying, so macOS asks once whether Ridgeline may control it.
    private func empty() {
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
}

private struct DockIcon: View {
    let app: DockApp
    let size: CGFloat, hovering: Bool
    let open: () -> Void
    @AppStorage("dockGrey") private var grey = false

    var body: some View {
        Button(action: open) {
            VStack(spacing: 5) {
                Image(nsImage: app.icon)
                    .resizable().frame(width: size, height: size)
                    .saturation(hovering || !grey ? 1 : 0)
                Circle().fill(Color(nsColor: NSColor(hex: "#ffe3b8"))).frame(width: 3, height: 3).opacity(app.running ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { menu }
        .accessibilityLabel(app.running ? "\(app.name), open" : app.name)
    }
}

extension DockIcon {
    @ViewBuilder fileprivate var menu: some View {
        Text(app.name)
        Divider()
        Button("Open", action: open)
        if let running = app.process {
            Button(running.isHidden ? "Show" : "Hide") { if running.isHidden { running.unhide() } else { running.hide() } }
            Button("Close Windows") { closeWindows(of: running) }
        }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
        if let running = app.process, running.bundleIdentifier != "com.apple.finder" { // macOS needs Finder
            Divider()
            Button("Quit") { running.terminate() } // asks to save first, like Apple's Dock
            Button("Force Quit") { running.forceTerminate() }
        }
    }

    /// Presses each window's own red button, so apps can still ask about unsaved work. macOS only allows it with Accessibility permission.
    private func closeWindows(of running: NSRunningApplication) {
        guard AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary) else { return }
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
        case .plainTime: ["IsAnalog": true] // the smallest Apple's clock gets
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

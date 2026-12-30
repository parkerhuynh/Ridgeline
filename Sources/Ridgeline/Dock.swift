import SwiftUI

struct DockApp: Identifiable {
    let url: URL
    let running: Bool
    var id: String { url.path }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var process: NSRunningApplication? { NSWorkspace.shared.runningApplications.first { $0.bundleURL?.standardizedFileURL == url } }
}

@MainActor final class Dock: ObservableObject {
    @Published var apps: [DockApp] = []
    @Published var raised = false
    @Published private(set) var away = false // out of sight until the pointer touches the bottom edge
    @Published var iconSize: CGFloat = 38
    private(set) var lift: CGFloat = 0 // how far the widgets must move up
    private var panel: NSPanel!
    private var monitor: Any?, watch: Timer?

    init() {
        panel = desktopPanel(DockView(dock: self))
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
            .map { DockApp(url: $0, running: runningPaths.contains($0.path)) }

        // A short row sits between the widgets. A long one gets the whole width, and the widgets move up.
        let extras: CGFloat = Prefs.on("dockExtras") ? 2.3 : 0
        let count = CGFloat(max(apps.count, 1)) + extras, fits = count * 52 <= screen.frame.width - 800
        iconSize = fits ? 38 : max(18, min(38, (screen.frame.width - 80) / count - 14))
        away = Prefs.on("dockAway")
        lift = fits || away ? 0 : iconSize + 24
        panel.ignoresMouseEvents = away && !raised
        let size = NSSize(width: count * (iconSize + 14) + 24, height: iconSize + 34)
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 8,
                              width: size.width, height: size.height), display: true)
        panel.orderFront(nil)
    }

    func hide() { panel.orderOut(nil) }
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
                if !self.panel.isVisible || !(frame.minX...frame.maxX ~= pointer.x) || pointer.y > frame.maxY + 12 { self.lower() }
            }
        }
    }

    func lower() {
        watch?.invalidate()
        panel.level = desktopLevel
        panel.ignoresMouseEvents = away
        raised = false
    }
}

private struct DockView: View {
    @ObservedObject var dock: Dock
    @AppStorage("dockExtras") private var extras = true

    var body: some View {
        HStack(spacing: 14) {
            ForEach(dock.apps) { app in
                DockIcon(app: app, size: dock.iconSize) {
                    NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
                    dock.lower()
                }
            }
            if extras {
                Rectangle().fill(bright.opacity(0.25)).frame(width: 1, height: dock.iconSize * 0.7).padding(.bottom, 8)
                DownloadsAndTrash(size: dock.iconSize, lower: dock.lower)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.06, green: 0.09, blue: 0.12).opacity(dock.raised ? 0.88 : 0)))
        .opacity(dock.away && !dock.raised ? 0 : 1)
        .animation(.easeOut(duration: 0.2), value: dock.raised)
    }
}

/// The two things in Apple's Dock that aren't apps.
private struct DownloadsAndTrash: View {
    let size: CGFloat, lower: () -> Void
    @State private var over = false
    @AppStorage("dockGrey") private var grey = false

    var body: some View {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        item("Downloads", NSWorkspace.shared.icon(forFile: downloads.path)) { NSWorkspace.shared.open(downloads) }
        item("Trash", NSImage(named: NSImage.trashEmptyName) ?? NSImage()) {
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
    }

    private func item(_ name: String, _ icon: NSImage, _ action: @escaping () -> Void) -> some View {
        Button { action(); lower() } label: {
            Image(nsImage: icon).resizable().frame(width: size, height: size).saturation(grey ? 0 : 1).opacity(0.86).padding(.bottom, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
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
    let size: CGFloat
    let open: () -> Void
    @State private var hovering = false
    @AppStorage("dockGrey") private var grey = false

    var body: some View {
        Button(action: open) {
            VStack(spacing: 5) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                    .resizable().frame(width: size, height: size)
                    .saturation(hovering || !grey ? 1 : 0)
                    .opacity(hovering ? 1 : 0.86)
                Circle().fill(bright).frame(width: 3, height: 3).opacity(app.running ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .whileHovered { over in withAnimation(.easeOut(duration: 0.2)) { hovering = over } }
        .help(app.name)
        .contextMenu { menu }
        .accessibilityLabel(app.name)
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

/// Two of System Settings' own desktop switches, put back the way they were on quitting.
enum AppleDesktop: String, CaseIterable {
    case hideWidgets, keepWindows, snapDrag // also the names of Ridgeline's settings for them
    private static let id = "com.apple.WindowManager" as CFString

    private var values: [String: Bool] {
        switch self {
        case .hideWidgets: ["StandardHideWidgets": true, "StageManagerHideWidgets": true]
        case .keepWindows: ["EnableStandardClickToShowDesktop": false]
        case .snapDrag: ["EnableTilingByEdgeDrag": false, "EnableTopTilingByEdgeDrag": false] // Apple's own version, which would move the window too
        }
    }

    func set(_ on: Bool) {
        let saved = rawValue + "Before", before = UserDefaults.standard.dictionary(forKey: saved)
        guard on == (before == nil) else { return } // already the way it should be
        // A switch that was never touched has no value, and goes back to having none.
        let old = values.keys.reduce(into: [String: Any]()) { $0[$1] = CFPreferencesCopyAppValue($1 as CFString, Self.id) }
        for (key, value) in values { CFPreferencesSetAppValue(key as CFString, on ? NSNumber(value: value) : before?[key] as? NSNumber, Self.id) }
        CFPreferencesAppSynchronize(Self.id)
        if on { UserDefaults.standard.set(old, forKey: saved) } else { UserDefaults.standard.removeObject(forKey: saved) }
    }
}

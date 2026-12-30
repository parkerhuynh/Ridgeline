import SwiftUI

struct DockApp: Identifiable {
    let url: URL
    let running: Bool
    var id: String { url.path }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

@MainActor final class Dock: ObservableObject {
    @Published var apps: [DockApp] = []
    @Published var raised = false
    @Published var iconSize: CGFloat = 38
    private(set) var lift: CGFloat = 0 // how far the widgets must move up
    private var panel: NSPanel!
    private var monitor: Any?

    init() {
        panel = desktopPanel(DockView(dock: self))
        // Watching the pointer needs no permission; watching keys would.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.pointerMoved() }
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
        let count = CGFloat(max(apps.count, 1)), fits = count * 52 <= screen.frame.width - 800
        iconSize = fits ? 38 : max(18, min(38, (screen.frame.width - 80) / count - 14))
        lift = fits ? 0 : iconSize + 24
        let size = NSSize(width: CGFloat(apps.count) * (iconSize + 14) + 24, height: iconSize + 34)
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 8,
                              width: size.width, height: size.height), display: true)
        panel.orderFront(nil)
    }

    func hide() { panel.orderOut(nil) }
    var isShown: Bool { panel.isVisible }

    /// Touching the bottom edge brings the dock above your windows; leaving it sends it back to the desktop.
    private func pointerMoved() {
        guard panel.isVisible, let screen = NSScreen.screens.first else { return }
        let pointer = NSEvent.mouseLocation
        let across = panel.frame.minX...panel.frame.maxX ~= pointer.x
        if !raised, across, pointer.y <= screen.frame.minY + 2, pointer.y >= screen.frame.minY - 1 {
            panel.level = .popUpMenu
            panel.orderFrontRegardless()
            raised = true
        } else if raised, !across || pointer.y > panel.frame.maxY + 12 {
            lower()
        }
    }

    func lower() {
        panel.level = desktopLevel
        raised = false
    }
}

private struct DockView: View {
    @ObservedObject var dock: Dock

    var body: some View {
        HStack(spacing: 14) {
            ForEach(dock.apps) { app in
                DockIcon(app: app, size: dock.iconSize) {
                    NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
                    dock.lower()
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.06, green: 0.09, blue: 0.12).opacity(dock.raised ? 0.88 : 0)))
        .animation(.easeOut(duration: 0.2), value: dock.raised)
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
        .accessibilityLabel(app.name)
    }
}

/// Apple's Dock can't be removed, only told to hide and wait a very long time before it comes back.
enum AppleDock {
    private static let id = "com.apple.dock" as CFString
    private static let saved = "appleDockBefore"

    static var hidden: Bool { UserDefaults.standard.object(forKey: saved) != nil }

    static func hide() {
        if !hidden { // after a crash, the saved settings are still the real ones
            var before: [String: Any] = ["autohide": CFPreferencesCopyAppValue("autohide" as CFString, id) as? Bool ?? false]
            before["autohide-delay"] = CFPreferencesCopyAppValue("autohide-delay" as CFString, id) as? Double
            UserDefaults.standard.set(before, forKey: saved)
        }
        apply(autohide: true, delay: 1000)
    }

    /// `forget` is false when the app quits, so the Dock hides again next time.
    static func restore(forget: Bool) {
        guard let before = UserDefaults.standard.dictionary(forKey: saved) else { return }
        apply(autohide: before["autohide"] as? Bool ?? false, delay: before["autohide-delay"] as? Double)
        if forget { UserDefaults.standard.removeObject(forKey: saved) }
    }

    private static func apply(autohide: Bool, delay: Double?) {
        CFPreferencesSetAppValue("autohide" as CFString, NSNumber(value: autohide), id)
        CFPreferencesSetAppValue("autohide-delay" as CFString, delay.map { NSNumber(value: $0) }, id)
        CFPreferencesAppSynchronize(id)
        let restart = Process()
        restart.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        restart.arguments = ["Dock"]
        try? restart.run()
        restart.waitUntilExit()
    }
}

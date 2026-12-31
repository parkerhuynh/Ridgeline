import Carbon.HIToolbox
import ScreenCaptureKit
import SwiftUI

/// A window of another app, and the picture of it.
struct Win: Identifiable {
    let id: CGWindowID, app: NSRunningApplication, title: String, frame: CGRect
    var name: String { title.isEmpty ? app.localizedName ?? "" : title }
}

@MainActor enum Windows {
    /// Front to back, on this desktop. macOS only gives titles with Screen Recording permission.
    static func open(of pid: pid_t? = nil) -> [Win] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var apps: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular || app.processIdentifier == getpid() { apps[app.processIdentifier] = app }
        return list.compactMap { one in
            guard one[kCGWindowLayer as String] as? Int == 0, (one[kCGWindowAlpha as String] as? Double ?? 1) > 0.05, let owner = one[kCGWindowOwnerPID as String] as? pid_t, pid == nil || owner == pid, let app = apps[owner],
                  let id = one[kCGWindowNumber as String] as? CGWindowID, let area = (one[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), area.width > 90, area.height > 90 else { return nil }
            return Win(id: id, app: app, title: one[kCGWindowName as String] as? String ?? "", frame: area)
        }
    }

    static var canPicture: Bool { CGPreflightScreenCaptureAccess() }

    /// Hands over each picture as soon as it's ready.
    static func picture(_ windows: [Win], wide: CGFloat, _ done: @escaping @MainActor (CGWindowID, NSImage) -> Void) {
        guard canPicture, !windows.isEmpty else { return }
        Task {
            guard let all = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return }
            for one in windows {
                guard let window = all.windows.first(where: { $0.windowID == one.id }) else { continue }
                Task {
                    let config = SCStreamConfiguration(), scale = min(wide * 2 / max(window.frame.width, 1), 2)
                    config.width = Int(window.frame.width * scale)
                    config.height = Int(window.frame.height * scale)
                    config.showsCursor = false
                    do {
                        let shot = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config)
                        done(one.id, NSImage(cgImage: shot, size: NSSize(width: shot.width / 2, height: shot.height / 2)))
                    } catch { NSLog("No picture of \(one.name): \(error.localizedDescription)") }
                }
            }
        }
    }

    private static let number = hidden("_AXUIElementGetWindow", in: "Frameworks/ApplicationServices.framework/ApplicationServices", as: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self)

    static func element(_ window: Win) -> AXUIElement? {
        guard Snapper.allowed else { return nil }
        let app = AXUIElementCreateApplication(window.app.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.4)
        var found: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &found) == .success, let all = found as? [AXUIElement] else { return nil }
        return all.first { one in
            var id = CGWindowID(0)
            if let number { return number(one, &id) == .success && id == window.id }
            return AppWindow(element: one).frame == window.frame
        }
    }

    static func raise(_ window: Win) {
        if let mine = own(window) { NSApp.activate(ignoringOtherApps: true); return mine.makeKeyAndOrderFront(nil) }
        if let element = element(window) { AXUIElementPerformAction(element, kAXRaiseAction as CFString) }
        front(window.app)
    }

    /// Ridgeline's own file and settings windows.
    private static func own(_ window: Win) -> NSWindow? { window.app.processIdentifier == getpid() ? NSApp.window(withWindowNumber: Int(window.id)) : nil }

    static func close(_ window: Win) {
        if let mine = own(window) { return mine.performClose(nil) }
        guard let element = element(window) else { return Snapper.ask() }
        var button: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &button) == .success, let button { AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) }
    }

    /// Brings an app forward even though Ridgeline itself never is.
    static func front(_ app: NSRunningApplication) {
        app.unhide()
        if Snapper.allowed, AXUIElementSetAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success { return }
        if let url = app.bundleURL { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }
}

/// A picture of a window, or its app's icon until there is one.
struct WinPicture: View {
    let app: NSRunningApplication?, picture: NSImage?
    var body: some View {
        if let picture { Image(nsImage: picture).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 9)) } else {
            RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.08)).overlay { if let icon = app?.icon { Image(nsImage: icon).resizable().frame(width: 72, height: 72) } }
        }
    }
}

/// Command Tab, with the windows themselves instead of a row of icons.
@MainActor final class Switcher: ObservableObject {
    struct Choice: Identifiable { let id: String, app: NSRunningApplication, window: Win? }
    @Published fileprivate var choices: [Choice] = []
    @Published fileprivate var at = 0
    @Published fileprivate var pictures: [CGWindowID: NSImage] = [:]
    private var on = false, panel: NSPanel?, watch: Timer?, began = Date()
    /// macOS keeps Command Tab for itself unless it's told to let go. It gets it back when this is turned off or Ridgeline quits.
    private static let apple = hidden("CGSSetSymbolicHotKeyEnabled", in: "PrivateFrameworks/SkyLight.framework/SkyLight", as: (@convention(c) (Int32, Bool) -> Int32).self)

    func match() {
        let next = Prefs.on("switcher") && Self.apple != nil
        guard next != on else { return }
        on = next
        for key: Int32 in [1, 2] { _ = Self.apple?(key, !next) }
        guard next else { HotKeys.clear(20); HotKeys.clear(21); return cancel() }
        let first = HotKeys.set(20, kVK_Tab, cmdKey) { [weak self] in self?.press(1) }
        HotKeys.set(21, kVK_Tab, cmdKey | shiftKey) { [weak self] in self?.press(-1) }
        if !first { on = false; Self.appleOwnsCommandTab() }
    }
    func giveBack() { if on { Self.appleOwnsCommandTab() } }
    static func appleOwnsCommandTab() { for key: Int32 in [1, 2] { _ = apple?(key, true) } }

    fileprivate func press(_ by: Int) {
        if watch == nil { gather() }
        guard !choices.isEmpty else { return }
        at = (at + by + choices.count) % choices.count
        if panel?.isVisible == true { return }
        // A quick tap goes straight to the last window, without anything flashing up.
        if Date().timeIntervalSince(began) > 0.12 { show() }
    }

    private func gather() {
        let windows = Windows.open()
        var seen = Set<pid_t>()
        choices = windows.prefix(18).map { seen.insert($0.app.processIdentifier); return Choice(id: "\($0.id)", app: $0.app, window: $0) }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !seen.contains(app.processIdentifier) { choices.append(Choice(id: "app\(app.processIdentifier)", app: app, window: nil)) } // hidden, or on another desktop
        at = 0
        // On the empty desktop, the first window is the one to go to.
        if let front = choices.first, front.app != NSWorkspace.shared.frontmostApplication { at = -1 }
        began = Date()
        Windows.picture(windows, wide: 260) { [weak self] id, shot in self?.pictures[id] = shot }
        watch = .scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let keys = CGEventSource.flagsState(.combinedSessionState)
                if !keys.contains(.maskCommand) { return self.go() }
                if CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Escape)) { return self.cancel() }
                if self.panel?.isVisible != true, Date().timeIntervalSince(self.began) > 0.16 { self.show() }
            }
        }
    }

    fileprivate func pick(_ index: Int) { at = index; go() }
    fileprivate func point(_ index: Int) { at = index }

    private func go() {
        let pick = choices.indices.contains(at) ? choices[at] : nil
        cancel()
        guard let pick else { return }
        if let window = pick.window { Windows.raise(window) } else if let url = pick.app.bundleURL { pick.app.unhide(); NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }

    private func cancel() {
        watch?.invalidate()
        watch = nil
        panel?.orderOut(nil)
        (choices, pictures) = ([], [:])
    }

    private func show() {
        if panel == nil {
            let made = desktopPanel(SwitcherView(switcher: self))
            made.level = .popUpMenu
            panel = made
        }
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.screens.first else { return }
        panel?.setFrame(screen.frame, display: true)
        panel?.orderFrontRegardless()
    }

    /// For the build's own check, which has no hand on the keyboard.
    func demo() { gather(); watch?.invalidate(); at = 0; show() }
}

private struct SwitcherView: View {
    @ObservedObject var switcher: Switcher
    var body: some View {
        GeometryReader { area in
            let across = min(max(switcher.choices.count, 1), switcher.choices.count > 10 ? 6 : 5), wide = min(250, (area.size.width - 160) / CGFloat(across) - 30)
            ZStack {
                Frost().overlay(Color(nsColor: NSColor(hex: "#04080f")).opacity(0.5))
                VStack(spacing: 34) {
                    ForEach(Array(stride(from: 0, to: switcher.choices.count, by: across)), id: \.self) { row in
                        HStack(alignment: .center, spacing: 30) {
                            ForEach(row..<min(row + across, switcher.choices.count), id: \.self) { index in tile(index, wide) }
                        }
                    }
                }
            }
        }
    }
    private func tile(_ index: Int, _ wide: CGFloat) -> some View {
        let one = switcher.choices[index], on = index == switcher.at
        return VStack(spacing: 14) {
            WinPicture(app: one.app, picture: one.window.flatMap { switcher.pictures[$0.id] }).frame(width: wide, height: wide * 0.66)
                .overlay { if on, one.window.flatMap({ switcher.pictures[$0.id] }) == nil { RoundedRectangle(cornerRadius: 9).strokeBorder(warm, lineWidth: 2) } }
            HStack(spacing: 8) {
                if let icon = one.app.icon { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                Text(one.window?.name ?? one.app.localizedName ?? "").fontWeight(on ? .semibold : .regular).foregroundStyle(on ? warm : quiet).lineLimit(1)
            }
            .frame(maxWidth: wide)
        }
        .scaleEffect(on ? 1.07 : 1).opacity(on ? 1 : 0.72).animation(.easeOut(duration: 0.12), value: on)
        .contentShape(Rectangle()).onTapGesture { switcher.pick(index) }.whileHovered { if $0 { switcher.point(index) } }
        .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// An app's windows, over its icon in the dock.
@MainActor final class Peek: ObservableObject {
    @Published fileprivate var windows: [Win] = []
    @Published fileprivate var pictures: [CGWindowID: NSImage] = [:]
    fileprivate var done: () -> Void = {}
    private var panel: NSPanel?
    var frame: NSRect? { panel?.isVisible == true ? panel?.frame : nil }

    func show(_ app: NSRunningApplication, at x: CGFloat, above y: CGFloat, on screen: NSScreen, done: @escaping () -> Void) {
        let found = Array(Windows.open(of: app.processIdentifier).prefix(6))
        guard !found.isEmpty else { return hide() }
        self.done = done
        windows = found
        pictures = [:]
        Windows.picture(found, wide: 210) { [weak self] id, shot in self?.pictures[id] = shot }
        if panel == nil {
            let made = desktopPanel(PeekView(peek: self))
            made.level = .popUpMenu
            panel = made
        }
        let size = NSSize(width: CGFloat(found.count) * 226 + 32, height: 212)
        let left = min(max(x - size.width / 2, screen.frame.minX + 12), screen.frame.maxX - size.width - 12)
        panel?.setFrame(NSRect(x: left, y: y, width: size.width, height: size.height), display: true)
        panel?.orderFrontRegardless()
    }
    func hide() { panel?.orderOut(nil); if !windows.isEmpty { (windows, pictures) = ([], [:]) } }
    fileprivate func forget(_ window: Win) { windows.removeAll { $0.id == window.id }; if windows.isEmpty { hide() } }
}

private struct PeekView: View {
    @ObservedObject var peek: Peek
    @State private var over: CGWindowID?
    var body: some View {
        HStack(spacing: 16) {
            ForEach(peek.windows) { window in
                Button { peek.hide(); peek.done(); Windows.raise(window) } label: {
                    VStack(spacing: 10) {
                        WinPicture(app: window.app, picture: peek.pictures[window.id]).frame(width: 210, height: 138)
                        Text(window.name).fontWeight(over == window.id ? .semibold : .regular).lineLimit(1).frame(width: 200)
                    }
                    .contentShape(Rectangle())
                }
                .overlay(alignment: .topLeading) {
                    if over == window.id {
                        Button { Windows.close(window); peek.forget(window) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 26, height: 26).background(Circle().fill(.black.opacity(0.7))) }.padding(6).accessibilityLabel("Close \(window.name)")
                    }
                }
                .whileHovered { over = $0 ? window.id : over == window.id ? nil : over }
            }
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(nsColor: NSColor(hex: "#0a0f18")).opacity(0.9)))
    }
}

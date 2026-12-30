import ApplicationServices
import RidgelineCore
import SwiftUI

/// Turns every key off while you wipe the keyboard. It ends on its own, and stops with the app, so the keys can't stay off.
@MainActor final class Clean: ObservableObject {
    @Published fileprivate(set) var lit: Set<Int> = []
    @Published fileprivate(set) var left = 0.0
    private var windows: [NSWindow] = [], tap: CFMachPort?, source: CFRunLoopSource?, monitor: Any?, clock: Timer?, until = Date()
    var isOn: Bool { !windows.isEmpty }

    func start() {
        guard !isOn else { return }
        guard AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary) else { return }
        // 14 is the volume, brightness and other function keys.
        let kinds = [CGEventType.keyDown.rawValue, CGEventType.keyUp.rawValue, CGEventType.flagsChanged.rawValue, 14].reduce(CGEventMask(0)) { $0 | 1 << CGEventMask($1) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: kinds, callback: { _, type, event, me in
            let clean = Unmanaged<Clean>.fromOpaque(me!).takeUnretainedValue()
            let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
            MainActor.assumeIsolated {
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let tap = clean.tap { CGEvent.tapEnable(tap: tap, enable: true) } }
                else if type != .keyUp, type.rawValue != 14 { clean.touched(key) }
            }
            return nil
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return NSSound.beep() }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        // A password box in another app hides its keys from the line above, but not from the window in front.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            let key = Int(event.keyCode)
            MainActor.assumeIsolated { self?.touched(key) }
            return nil
        }
        until = Date().addingTimeInterval(Prefs.number("cleanMinutes") * 60)
        left = until.timeIntervalSinceNow
        windows = NSScreen.screens.map { screen in
            let window = CleanWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            window.backgroundColor = NSColor(hex: "#07090d", alpha: 0.96)
            window.isOpaque = false
            window.contentView = ClickThroughHost(rootView: CleanView(clean: self).font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain))
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            return window
        }
        NSApp.activate(ignoringOtherApps: true)
        windows.first?.makeKey()
        clock = .scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.left = self.until.timeIntervalSinceNow
                if self.left <= 0 { self.stop() }
            }
        }
    }

    private func touched(_ key: Int) {
        lit.insert(key)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in withAnimation(.easeOut(duration: 0.8)) { _ = self?.lit.remove(key) } }
    }

    func stop() {
        clock?.invalidate()
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let monitor { NSEvent.removeMonitor(monitor) }
        (tap, source, monitor, lit) = (nil, nil, nil, [])
        windows.forEach { $0.close() }
        windows = []
        NSApp.hide(nil) // gives the keyboard back to the app you were in
        NSApp.unhideWithoutActivation()
    }
}

private final class CleanWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private struct CleanView: View {
    @ObservedObject var clean: Clean
    @State private var holding = false

    /// Each row: what the key says, its number, and its width.
    private static let rows: [[(String, Int, CGFloat)]] = [
        [("esc", 53, 1.5), ("F1", 122, 1), ("F2", 120, 1), ("F3", 99, 1), ("F4", 118, 1), ("F5", 96, 1), ("F6", 97, 1), ("F7", 98, 1), ("F8", 100, 1), ("F9", 101, 1), ("F10", 109, 1), ("F11", 103, 1), ("F12", 111, 1), ("", -1, 1)],
        [("`", 50, 1), ("1", 18, 1), ("2", 19, 1), ("3", 20, 1), ("4", 21, 1), ("5", 23, 1), ("6", 22, 1), ("7", 26, 1), ("8", 28, 1), ("9", 25, 1), ("0", 29, 1), ("-", 27, 1), ("=", 24, 1), ("delete", 51, 1.5)],
        [("tab", 48, 1.5), ("Q", 12, 1), ("W", 13, 1), ("E", 14, 1), ("R", 15, 1), ("T", 17, 1), ("Y", 16, 1), ("U", 32, 1), ("I", 34, 1), ("O", 31, 1), ("P", 35, 1), ("[", 33, 1), ("]", 30, 1), ("\\", 42, 1)],
        [("caps", 57, 1.8), ("A", 0, 1), ("S", 1, 1), ("D", 2, 1), ("F", 3, 1), ("G", 5, 1), ("H", 4, 1), ("J", 38, 1), ("K", 40, 1), ("L", 37, 1), (";", 41, 1), ("'", 39, 1), ("return", 36, 1.8)],
        [("shift", 56, 2.3), ("Z", 6, 1), ("X", 7, 1), ("C", 8, 1), ("V", 9, 1), ("B", 11, 1), ("N", 45, 1), ("M", 46, 1), (",", 43, 1), (".", 47, 1), ("/", 44, 1), ("shift", 60, 2.3)],
        [("fn", 63, 1), ("⌃", 59, 1), ("⌥", 58, 1), ("⌘", 55, 1.27), ("", 49, 5.3), ("⌘", 54, 1.27), ("⌥", 61, 1), ("←", 123, 1), ("↑", 126, 1), ("↓", 125, 1), ("→", 124, 1)],
    ]

    var body: some View {
        VStack(spacing: 0) {
            Text("Your keyboard is off. Wipe away.").font(.system(size: 44, weight: .ultraLight))
            Text("Keys you touch light up here and do nothing else.").font(.system(size: 17)).foregroundStyle(quiet).padding(.top, 10)
            VStack(spacing: 7) {
                ForEach(Array(Self.rows.enumerated()), id: \.offset) { index, row in
                    let keys = row.map(\.2).reduce(0, +), one = (903 - 7 * CGFloat(row.count - 1)) / keys
                    HStack(spacing: 7) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, key in
                            let on = clean.lit.contains(key.1)
                            Text(key.0).font(.system(size: key.0.count > 1 ? 12 : 15)).foregroundStyle(on ? Color(red: 0.08, green: 0.09, blue: 0.12) : quiet)
                                .frame(width: key.2 * one, height: index == 0 ? 34 : 52)
                                .background(RoundedRectangle(cornerRadius: 8).fill(on ? warm : .white.opacity(0.075)))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: NSColor(hex: "#ffb27a")), lineWidth: key.1 == -1 ? 1.5 : 0))
                        }
                    }
                }
            }
            .padding(.top, 56).accessibilityHidden(true)
            Text("The power key, top right, still works. Wipe it last.").foregroundStyle(Color(nsColor: NSColor(hex: "#ffb27a"))).padding(.top, 14)
            Text("Hold to turn it back on").font(.system(size: 16, weight: .semibold)).padding(.horizontal, 34).frame(height: 56)
                .background(alignment: .leading) { Capsule().fill(.white.opacity(0.14)); Rectangle().fill(warm.opacity(0.42)).scaleEffect(x: holding ? 1 : 0, anchor: .leading) }
                .clipShape(Capsule()).contentShape(Capsule())
                .onLongPressGesture(minimumDuration: 1.2, perform: clean.stop) { down in withAnimation(down ? .linear(duration: 1.2) : .easeOut(duration: 0.25)) { holding = down } }
                .accessibilityAddTraits(.isButton).accessibilityAction { clean.stop() }
                .padding(.top, 56)
            Text("Or it comes back by itself in \(clockText(clean.left))").monospacedDigit().foregroundStyle(quiet).padding(.top, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

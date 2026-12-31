import ApplicationServices
import RidgelineCore
import SwiftUI

/// "Show in Finder" in any app comes here in the first place, and a window Finder opens itself is swapped as it appears.
// macOS could send every folder here, but asks about it in two boxes each time that changes, which is each start and each quit.
@MainActor enum Takeover {
    private static let saved = "viewerBefore"
    private static var on = false

    /// Until it's off or Ridgeline quits.
    static func match(_ next: Bool) {
        if next { listen() } else { deaf() }
        guard next != on else { return }
        on = next
        next ? take() : giveBack()
    }

    private static func take() {
        guard let mine = Bundle.main.bundleIdentifier else { return }
        if Prefs.store.string(forKey: saved) == nil { // still there after a crash, and then it's the real one
            Prefs.store.set(CFPreferencesCopyValue("NSFileViewer" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String ?? "", forKey: saved)
        }
        viewer(mine)
    }
    static func giveBack() {
        guard let before = Prefs.store.string(forKey: saved) else { return }
        viewer(before.isEmpty ? nil : before)
        Prefs.store.removeObject(forKey: saved)
    }
    /// The app that “Show in Finder” goes to, in every app.
    private static func viewer(_ id: String?) {
        CFPreferencesSetValue("NSFileViewer" as CFString, id as CFString?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    // MARK: Folders on the desktop, which Finder always opens itself

    private static var watch: AXObserver?, watched: pid_t = 0

    /// Hears about Finder's new window as it's made, closes it and opens the same folder here. Needs Accessibility; without it Files.match does the same a moment later.
    private static func listen() {
        guard Snapper.allowed, let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first, finder.processIdentifier != watched else { return }
        deaf()
        var next: AXObserver?
        guard AXObserverCreate(finder.processIdentifier, { _, window, _, _ in MainActor.assumeIsolated { Takeover.came(window) } }, &next) == .success, let next else { return }
        guard AXObserverAddNotification(next, AXUIElementCreateApplication(finder.processIdentifier), kAXWindowCreatedNotification as CFString, nil) == .success else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(next), .commonModes)
        (watch, watched) = (next, finder.processIdentifier)
    }
    private static func deaf() {
        if let watch { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(watch), .commonModes) }
        (watch, watched) = (nil, 0)
    }

    /// Finder hides at once, then says which folder it was and closes it. Its desktop stays, and hiding leaves nothing behind for next time.
    private static func came(_ window: AXUIElement) {
        var kind: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXIdentifierAttribute as CFString, &kind)
        if CommandLine.arguments.contains("--takeover") { NSLog("Finder made a window: \(kind as? String ?? "no name")") }
        guard kind as? String == "FinderWindow" else { return } // copying and Get Info stay Finder's
        NSRunningApplication(processIdentifier: watched)?.hide()
        Files.match(hidden: true)
    }
}

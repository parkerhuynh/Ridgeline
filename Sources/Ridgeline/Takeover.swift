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
        NSAppleEventManager.shared().setEventHandler(Reveals.shared, andSelector: #selector(Reveals.show(_:)), forEventClass: AEEventClass(kAEMiscStandards), andEventID: AEEventID(kAEMakeObjectsVisible))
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

    private final class Reveals: NSObject {
        static let shared = Reveals()
        @objc func show(_ event: NSAppleEventDescriptor) {
            guard let list = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.coerce(toDescriptorType: DescType(typeAEList)), list.numberOfItems > 0 else { return }
            let files = (1...list.numberOfItems).compactMap { list.atIndex($0)?.fileURLValue }
            MainActor.assumeIsolated { Files.reveal(files) }
        }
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

    private static func came(_ window: AXUIElement) {
        func read(_ name: String) -> CFTypeRef? { var value: CFTypeRef?; return AXUIElementCopyAttributeValue(window, name as CFString, &value) == .success ? value : nil }
        let began = Date(), testing = CommandLine.arguments.contains("--test")
        func tell(_ what: String) { if testing { NSLog("\(what) after \(Int(Date().timeIntervalSince(began) * 1000)) ms") } }
        if testing { NSLog("Finder made a window: \(read(kAXSubroleAttribute) as? String ?? "") \(read(kAXIdentifierAttribute) as? String ?? "") \(read(kAXDocumentAttribute) as? String ?? "") \(read(kAXTitleAttribute) as? String ?? "")") }
        // An info window, copying and searches have no folder of their own, and stay Finder's.
        guard !Files.theirs, let folder = (read(kAXDocumentAttribute) as? String).flatMap(URL.init(string:)), folder.isFileURL, (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, let close = read(kAXCloseButtonAttribute) else { return }
        tell("knew the folder")
        Files.open(folder) // over Finder's, which can take a moment to go
        tell("opened it here")
        AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString)
        tell("closed Finder's")
    }
}

import ApplicationServices
import RidgelineCore
import SwiftUI

/// Makes folders open here in the first place, so Finder's own window has no time to flash up.
@MainActor enum Takeover {
    private static let mine = Bundle.main.bundleIdentifier as CFString?, kinds = ["public.folder", "public.volume"], saved = "foldersBefore"
    private static var on = false

    /// macOS sends folders here while this is on, and to whichever app had them before once it's off or Ridgeline quits.
    static func match(_ next: Bool) {
        if next { listen() } else { deaf() }
        guard next != on else { return }
        on = next
        next ? take() : giveBack()
    }

    private static func take() {
        guard let mine else { return }
        if Prefs.store.dictionary(forKey: saved) == nil { // still there after a crash, and then it's the real one
            var before = kinds.reduce(into: [String: String]()) { $0[$1] = LSCopyDefaultRoleHandlerForContentType($1 as CFString, .all)?.takeRetainedValue() as String? }
            before["viewer"] = CFPreferencesCopyValue("NSFileViewer" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String
            Prefs.store.set(before, forKey: saved)
        }
        for kind in kinds { LSSetDefaultRoleHandlerForContentType(kind as CFString, .all, mine) }
        viewer(mine as String)
        NSAppleEventManager.shared().setEventHandler(Reveals.shared, andSelector: #selector(Reveals.show(_:)), forEventClass: AEEventClass(kAEMiscStandards), andEventID: AEEventID(kAEMakeObjectsVisible))
    }
    static func giveBack() {
        guard let before = Prefs.store.dictionary(forKey: saved) as? [String: String] else { return }
        for kind in kinds { LSSetDefaultRoleHandlerForContentType(kind as CFString, .all, (before[kind] ?? "com.apple.finder") as CFString) }
        viewer(before["viewer"])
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
        if CommandLine.arguments.contains("--test") { NSLog("Finder made a window: \(read(kAXSubroleAttribute) as? String ?? "") \(read(kAXIdentifierAttribute) as? String ?? "") \(read(kAXDocumentAttribute) as? String ?? "") \(read(kAXTitleAttribute) as? String ?? "")") }
        // An info window, copying and searches have no folder of their own, and stay Finder's.
        guard !Files.theirs, let folder = (read(kAXDocumentAttribute) as? String).flatMap(URL.init(string:)), folder.isFileURL, (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, let close = read(kAXCloseButtonAttribute) else { return }
        AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString)
        Files.open(folder)
    }
}

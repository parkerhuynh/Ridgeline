import AppKit

/// "Show in Finder" in any app comes here in the first place. A window Finder opens itself is swapped by Files.match.
// macOS could send every folder here, but asks about it in two boxes each time that changes, which is each start and each quit.
@MainActor enum Takeover {
    private static let saved = "viewerBefore"
    private static var on = false

    /// Until it's off or Ridgeline quits.
    static func match(_ next: Bool) {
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
}

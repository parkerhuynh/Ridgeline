import AppKit

/// Puts the Mac back the way it was if Ridgeline ever dies without a chance to do it itself.
@MainActor enum Lifeline {
    private static var line: Pipe?

    /// A tiny shell waits on a pipe that only Ridgeline holds open. However Ridgeline ends, macOS closes it, and the shell runs Ridgeline once more to tidy up.
    static func hold() {
        guard let me = Bundle.main.executablePath else { return }
        let next = Pipe(), shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "trap '' INT HUP TERM; read x; sleep 1; exec \"$0\" --restore", me]
        shell.standardInput = next
        do { try shell.run() } catch { return NSLog("Nothing will bring Apple's Dock back after a crash: \(error.localizedDescription)") }
        try? next.fileHandleForReading.close()
        line = next
    }

    /// All of it does nothing when Ridgeline quit properly, because there's nothing left to put back.
    static func restore() {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").filter { $0.processIdentifier != getpid() }
        guard others.isEmpty else { return } // it's already open again
        _ = NSApplication.shared
        Prefs.store.register(defaults: Prefs.start)
        if AppleDock.restore(forget: false) { NSLog("Ridgeline stopped, so Apple's Dock is back.") }
        AppleDesktop.allCases.forEach { $0.set(false) }
        Takeover.giveBack()
        LockPicture.restore()
        if Prefs.on("switcher") { Switcher.appleOwnsCommandTab() }
        if Prefs.on("drowse") { for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular { setpriority(4, id_t(app.processIdentifier), 0) } }
    }
}

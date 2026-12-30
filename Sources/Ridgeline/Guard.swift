import LocalAuthentication
import RidgelineCore
import SwiftUI

/// An app picked in Settings, kept as "bundle id" lines.
enum AppList {
    static func ids(_ key: String) -> [String] { Prefs.text(key).split(separator: ",").map(String.init) }
    static func set(_ key: String, _ ids: [String]) { Prefs.store.set(ids.joined(separator: ","), forKey: key) }
}

/// While Podium's timer runs, the apps and sites you chose stay shut.
@MainActor final class Blocker {
    var say: (String) -> Void = { _ in }
    private var on = false, looked = Date.distantPast, told = Date.distantPast
    private static let browsers = ["com.apple.Safari": "URL of front document", "com.google.Chrome": "URL of active tab of front window", "company.thebrowser.Browser": "URL of active tab of front window",
                                   "com.brave.Browser": "URL of active tab of front window", "com.microsoft.edgemac": "URL of active tab of front window"]
    static let page = Pictures.folder.appendingPathComponent("blocked.html")

    func match(focusing: Bool) {
        let next = focusing && Prefs.on("block")
        if next, !on { for app in NSWorkspace.shared.runningApplications { shut(app) } }
        on = next
        guard on else { return }
        if let front = NSWorkspace.shared.frontmostApplication { shut(front); look(front) }
    }
    /// The moment an app opens or comes forward.
    func came(_ app: NSRunningApplication) { if on { shut(app); look(app) } }

    private func shut(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, AppList.ids("blockApps").contains(id) else { return }
        app.hide()
        app.terminate() // it can still ask about unsaved work
        tell("\(app.localizedName ?? "That app") waits until your timer stops")
    }

    private func look(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, let place = Self.browsers[id], !siteNames(Prefs.text("blockSites")).isEmpty, Date().timeIntervalSince(looked) > 1.5 else { return }
        looked = Date()
        let sites = Prefs.text("blockSites"), page = Self.page.absoluteString
        Task {
            let hit: String? = await Task.detached {
                let now = String(data: ask("/usr/bin/osascript", ["-e", "tell application id \"\(id)\" to get \(place)"]), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard isBlocked(now, by: sites) else { return nil }
                _ = ask("/usr/bin/osascript", ["-e", "tell application id \"\(id)\" to set \(place) to \"\(page)\""])
                return URL(string: now)?.host
            }.value
            if let hit { tell("\(hit.replacingOccurrences(of: "www.", with: "")) waits until your timer stops") }
        }
    }
    private func tell(_ words: String) {
        guard Date().timeIntervalSince(told) > 4 else { return }
        told = Date()
        say(words)
    }
}

/// Chosen apps stay hidden until your fingerprint or password says it's you.
@MainActor final class AppLock {
    private var open: Set<String> = [], asking: String?, left: [String: Date] = [:], refused: [String: Date] = [:]

    init() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.open = [] } }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.open = [] } }
    }

    static func confirm(_ why: String) async -> Bool { (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: why)) ?? false }

    func quit(_ app: NSRunningApplication) { if let id = app.bundleIdentifier { open.remove(id) } }
    func went(_ app: NSRunningApplication) { if let id = app.bundleIdentifier { left[id] = Date() } }

    func came(_ app: NSRunningApplication) {
        guard Prefs.on("lockApps"), let id = app.bundleIdentifier, AppList.ids("lockedApps").contains(id) else { return }
        if open.contains(id), let away = left[id], Date().timeIntervalSince(away) > Prefs.number("lockAfter") * 60 { open.remove(id) }
        guard !open.contains(id) else { return }
        app.hide()
        guard asking == nil, Date().timeIntervalSince(refused[id] ?? .distantPast) > 1 else { return }
        asking = id
        let name = app.localizedName ?? "this app"
        Task {
            let me = await Self.confirm("open \(name)")
            asking = nil
            guard me else { refused[id] = Date(); return }
            open.insert(id)
            left[id] = nil
            Windows.front(app)
        }
    }
    /// An app that opens its windows in the background is covered too.
    func tick() {
        guard Prefs.on("lockApps") else { return }
        let locked = AppList.ids("lockedApps")
        for app in NSWorkspace.shared.runningApplications { if let id = app.bundleIdentifier, locked.contains(id), !open.contains(id), !app.isHidden { app.isActive ? came(app) : { app.hide() }() } }
    }
}

/// Asking macOS for what Ridgeline needs, and opening the page in System Settings where it's turned on.
/// An update can leave an old permission behind that looks on but no longer counts, and macOS won't ask again until it's cleared.
@MainActor enum Permissions {
    /// The end of the page's address in System Settings.
    enum Page: String { case accessibility = "Accessibility", screen = "ScreenCapture", sound = "AudioCapture", files = "AllFiles", microphone = "Microphone", speech = "SpeechRecognition", camera = "Camera", calendar = "Calendars" }

    static func open(_ page: Page) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(page.rawValue)")!) }

    static func isOn(_ page: Page) -> Bool {
        switch page {
        case .accessibility: Snapper.allowed
        case .screen: Windows.canPicture
        case .sound: soundIsOn
        case .files: Library.allowed
        default: true // macOS asks for the others itself, the first time each is used
        }
    }

    /// Clears what's left of an old permission, for Ridgeline alone, then asks and opens the page.
    static func ask(_ page: Page) {
        guard !isOn(page), let id = Bundle.main.bundleIdentifier else { return }
        Task {
            await Task.detached { _ = Ridgeline.ask("/usr/bin/tccutil", ["reset", page == .files ? "SystemPolicyAllFiles" : page.rawValue, id]) }.value
            switch page { // asking is also what puts Ridgeline in the list
            case .accessibility: _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): false] as CFDictionary); _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
            case .screen: _ = CGRequestScreenCaptureAccess()
            case .sound: requestSound()
            default: _ = isOn(page)
            }
            try? await Task.sleep(for: .seconds(1))
            open(page)
        }
    }

    /// One after another: each page opens once the one before is turned on, or after a minute and a half.
    static func askForAll(_ pages: [Page], say: @escaping (String) -> Void) {
        Task {
            for page in pages where !isOn(page) {
                say([.accessibility: "Turn on Ridgeline for shortcuts and volume lines", .screen: "Turn on Ridgeline for pictures of your windows", .sound: "Turn on Ridgeline for the sound of each app", .files: "Turn on Ridgeline for notifications and search"][page] ?? "")
                ask(page)
                for _ in 0..<90 where !isOn(page) { try? await Task.sleep(for: .seconds(1)) }
            }
        }
    }

    // macOS has no public way to check or ask for the sound of single apps ahead of time.
    private static let tcc = "PrivateFrameworks/TCC.framework/TCC", sound = "kTCCServiceAudioCapture" as CFString
    private static var soundIsOn: Bool { hidden("TCCAccessPreflight", in: tcc, as: (@convention(c) (CFString, CFDictionary?) -> Int).self).map { $0(sound, nil) == 0 } ?? true }
    private static func requestSound() { hidden("TCCAccessRequest", in: tcc, as: (@convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void).self)?(sound, nil) { _ in } }
}

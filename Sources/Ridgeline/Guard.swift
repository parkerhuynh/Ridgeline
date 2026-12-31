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

    /// The page in the browser you're using.
    static func page() async -> URL? {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, let place = browsers[id] else { return nil }
        let found = await Task.detached { script("tell application id \"\(id)\" to get \(place)").out }.value
        return found.hasPrefix("http") ? URL(string: found) : nil
    }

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

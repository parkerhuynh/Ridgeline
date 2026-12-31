import AppKit
import RidgelineCore

/// Takes a downloaded disk image the rest of the way: opens it out of sight, copies its app to Applications and ejects it.
/// Anything unusual (an installer, several apps, a license to accept, an app macOS doesn't trust) is opened normally instead.
@MainActor final class Installer {
    private let say: (String, String?, (() -> Void)?) -> Void
    private var watch: DispatchSourceFileSystemObject?, folder: URL?, since = Date(), seen: Set<String> = [], waiting: [String: URL] = [:]

    init(say: @escaping (String, String?, (() -> Void)?) -> Void) {
        self.say = say
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if let id, let image = self?.waiting.removeValue(forKey: id) { self?.install(image) } }
        }
    }

    /// Watches the Downloads folder. macOS asks once whether Ridgeline may look in it.
    func match(folder next: URL) {
        let next = Prefs.on("installImages") ? next : nil
        guard next != folder else { return }
        watch?.cancel()
        watch = nil
        folder = next
        guard let next else { return }
        since = Date()
        let file = open(next.path, O_EVTONLY)
        guard file >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.look() } }
        source.setCancelHandler { close(file) }
        source.resume()
        watch = source
    }

    private func look() {
        guard let folder else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.addedToDirectoryDateKey])) ?? []
        for file in files where file.pathExtension.lowercased() == "dmg" && !seen.contains(file.path) {
            guard let added = try? file.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate, added > since else { continue }
            seen.insert(file.path)
            Task {
                // Browsers rename a finished download, but some tools write straight to the file. Wait until it stops growing.
                var size = -1
                while let now = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int, now != size || now == 0 {
                    size = now
                    try? await Task.sleep(for: .seconds(2))
                }
                if FileManager.default.fileExists(atPath: file.path) { install(file) }
                seen.remove(file.path)
                since = Date() // the same name can be downloaded again
            }
        }
    }

    private enum Result { case done(URL, updated: Bool), open(id: String, name: String), byHand(String) }

    func install(_ image: URL) {
        let binImage = Prefs.on("installBins")
        Task {
            switch await Task.detached(operation: { Self.place(image) }).value {
            case .done(let app, let updated):
                if binImage { try? FileManager.default.trashItem(at: image, resultingItemURL: nil) }
                say("\(app.deletingPathExtension().lastPathComponent) is \(updated ? "updated" : "in Applications")", "Open") { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
            case .open(let id, let name):
                waiting[id] = image
                say("Quit \(name) and its new version goes in", nil, nil)
            case .byHand(let why):
                NSWorkspace.shared.open(image)
                say(why, nil, nil)
            }
        }
    }

    private nonisolated static func run(_ tool: String, _ words: [String]) -> (ok: Bool, out: Data) {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = words
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice // an image with a license to accept fails here, on purpose
        guard (try? task.run()) != nil else { return (false, Data()) }
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return (task.terminationStatus == 0, out)
    }

    private nonisolated static func place(_ image: URL) -> Result {
        let name = image.deletingPathExtension().lastPathComponent, files = FileManager.default
        let attached = run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-plist", image.path])
        guard attached.ok, let mount = mountPoint(attached.out) else { return .byHand("\(name) needs you to finish it") }
        defer { if !run("/usr/bin/hdiutil", ["detach", mount]).ok { _ = run("/usr/bin/hdiutil", ["detach", "-force", mount]) } }

        let apps = ((try? files.contentsOfDirectory(at: URL(fileURLWithPath: mount), includingPropertiesForKeys: [.isSymbolicLinkKey], options: .skipsHiddenFiles)) ?? [])
            .filter { $0.pathExtension == "app" && (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true }
        guard apps.count == 1, let app = apps.first, let id = Bundle(url: app)?.bundleIdentifier else { return .byHand("\(name) needs you to finish it") }
        // The same check macOS makes when you first open an app. One that fails it is never copied for you.
        guard run("/usr/sbin/spctl", ["--assess", "--type", "execute", app.path]).ok else { return .byHand("macOS can't tell who made \(name), so it's yours to install") }

        let folder = URL(fileURLWithPath: "/Applications"), target = folder.appendingPathComponent(app.lastPathComponent), shown = target.deletingPathExtension().lastPathComponent
        let old = files.fileExists(atPath: target.path)
        if old {
            guard Bundle(url: target)?.bundleIdentifier == id else { return .byHand("Another app is already called \(shown)") }
            // An update has to come from whoever made the app that's there.
            let team = { (app: URL) in run("/usr/bin/codesign", ["-d", "--verbose=2", "-r-", app.path]).out }
            guard team(target) == team(app) else { return .byHand("\(shown) is signed by someone new, so it's yours to install") }
            if !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty { return .open(id: id, name: shown) }
        }
        // Copied beside its final place first, so a full disk can't leave half an app behind.
        let fresh = folder.appendingPathComponent(".\(UUID().uuidString).app")
        defer { try? files.removeItem(at: fresh) }
        guard run("/usr/bin/ditto", [app.path, fresh.path]).ok else { return .byHand("\(shown) couldn't be copied to Applications") }
        // Keeps the "downloaded from the internet" mark, so macOS still asks before the first opening.
        let mark = run("/usr/bin/xattr", ["-p", "com.apple.quarantine", image.path])
        if mark.ok, let text = String(data: mark.out, encoding: .utf8)?.trimmingCharacters(in: .newlines) { _ = run("/usr/bin/xattr", ["-w", "com.apple.quarantine", text, fresh.path]) }
        do {
            if old { try files.trashItem(at: target, resultingItemURL: nil) } // the old version can be put back
            try files.moveItem(at: fresh, to: target)
        } catch { return .byHand("macOS didn't let \(shown) into Applications") }
        return .done(target, updated: old)
    }
}

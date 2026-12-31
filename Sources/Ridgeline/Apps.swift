import CoreAudio
import IOKit.pwr_mgt
import RidgelineCore
import SwiftUI

/// Runs a script of Apple's and says whether it worked. The words go in as arguments, so nothing in them can become part of the script.
func script(_ lines: String, _ words: [String] = []) -> (ok: Bool, out: String) {
    let task = Process(), pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    task.arguments = ["-e", lines] + words
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    task.standardInput = FileHandle.nullDevice
    guard (try? task.run()) != nil else { return (false, "") }
    let said = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    return (task.terminationStatus == 0, String(decoding: said, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}

// MARK: Updates for your other apps

/// Asks each app's own maker, the App Store or Homebrew whether there's something newer.
@MainActor final class AppUpdates: ObservableObject {
    struct Old: Identifiable, Equatable, Sendable {
        enum From: Equatable, Sendable { case maker(URL?), store(URL), brew(String) }
        let app: URL, name: String, have: String, new: String, from: From
        var id: String { app.path }
        /// Only a disk image can be put in for you. Other makers' updates go in from inside the app.
        var goesIn: Bool { switch from { case .maker(let file): file?.pathExtension.lowercased() == "dmg"; case .brew: true; case .store: false } }
    }
    @Published private(set) var all: [Old] = []
    @Published private(set) var looking = false
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var looked: Date?
    var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }, install: (URL) -> Void = { _ in }, open: () -> Void = {}

    /// Once a day by itself.
    func tick() {
        guard Prefs.on("appUpdates"), !looking, Date().timeIntervalSinceReferenceDate - Prefs.number("appUpdatesLooked") > 86400 else { return }
        look(quietly: false)
    }

    func look(quietly: Bool = true) {
        guard !looking else { return }
        looking = true
        Prefs.store.set(Date().timeIntervalSinceReferenceDate, forKey: "appUpdatesLooked")
        Task {
            let found = await Self.find(), before = Set(all.map { $0.id + $0.new })
            (all, looking, looked) = (found, false, Date())
            let new = found.filter { !before.contains($0.id + $0.new) }
            if !quietly, !new.isEmpty { say(new.count == 1 ? "\(new[0].name) \(new[0].new) is out" : "\(new.count) of your apps have updates", "See") { [weak self] in self?.open() } }
        }
    }

    func update(_ one: Old) {
        switch one.from {
        case .store(let page): NSWorkspace.shared.open(page)
        case .brew(let cask):
            busy.insert(one.id)
            Task {
                let done = await Task.detached { () -> Bool in
                    guard let brew = Self.brew else { return false }
                    _ = ask(brew, ["upgrade", "--cask", cask])
                    return !Self.casks(brew).contains { $0.cask == cask }
                }.value
                busy.remove(one.id)
                if done { all.removeAll { $0 == one }; say("\(one.name) is updated", nil, nil) } else { say("Homebrew couldn't update \(one.name) without you. Try it in Terminal", nil, nil) }
            }
        case .maker(let file):
            guard one.goesIn, let file, file.scheme == "https" else { NSWorkspace.shared.openApplication(at: one.app, configuration: .init()); return }
            busy.insert(one.id)
            Task {
                defer { busy.remove(one.id) }
                guard let (got, answer) = try? await URLSession.shared.download(from: file), (answer as? HTTPURLResponse)?.statusCode == 200 else { return say("\(one.name)'s update couldn't be downloaded", nil, nil) }
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), image = folder.appendingPathComponent("\(one.name).dmg")
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try FileManager.default.moveItem(at: got, to: image)
                } catch { return say("\(one.name)'s update couldn't be saved", nil, nil) }
                install(image) // checked, and put in once the app is closed
                all.removeAll { $0 == one }
            }
        }
    }

    // MARK: Finding them

    private nonisolated static func find() async -> [Old] {
        let folders = ["/Applications", NSHomeDirectory() + "/Applications"].map { URL(fileURLWithPath: $0) }
        let apps = folders.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }.filter { $0.pathExtension == "app" }
        var found = await withTaskGroup(of: Old?.self) { group in
            for app in apps { group.addTask { await check(app) } }
            var all: [Old] = []
            for await one in group { if let one { all.append(one) } }
            return all
        }
        if let brew {
            for one in casks(brew) {
                guard let app = apps.first(where: { $0.deletingPathExtension().lastPathComponent.lowercased().replacingOccurrences(of: " ", with: "-") == one.cask }), !found.contains(where: { $0.app == app }) else { continue }
                found.append(Old(app: app, name: app.deletingPathExtension().lastPathComponent, have: one.have, new: one.new, from: .brew(one.cask)))
            }
        }
        return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private nonisolated static func check(_ app: URL) async -> Old? {
        guard let bundle = Bundle(url: app), let id = bundle.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return nil }
        let name = app.deletingPathExtension().lastPathComponent, build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "", have = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? build
        func get(_ url: URL) async -> Data? {
            guard let (data, answer) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)), (answer as? HTTPURLResponse)?.statusCode == 200, data.count < 20_000_000 else { return nil }
            return data
        }
        if FileManager.default.fileExists(atPath: app.appendingPathComponent("Contents/_MASReceipt/receipt").path) {
            struct Shelf: Decodable { struct Item: Decodable { let version: String, trackId: Int }; let results: [Item] }
            var url = URLComponents(string: "https://itunes.apple.com/lookup")!
            url.queryItems = [.init(name: "bundleId", value: id), .init(name: "entity", value: "macSoftware"), .init(name: "country", value: Locale.current.region?.identifier ?? "US")]
            guard let data = await get(url.url!), let item = (try? JSONDecoder().decode(Shelf.self, from: data))?.results.first, isLater(item.version, than: have) else { return nil }
            return Old(app: app, name: name, have: have, new: item.version, from: .store(URL(string: "macappstore://apps.apple.com/app/id\(item.trackId)")!))
        }
        let set = CFPreferencesCopyAppValue("SUFeedURL" as CFString, id as CFString) as? String ?? bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String
        guard let feed = set.flatMap(URL.init), feed.scheme == "https", let data = await get(feed), let new = newestRelease(data), isLater(new.build, than: build), new.version != have else { return nil }
        return Old(app: app, name: name, have: have, new: new.version, from: .maker(new.file))
    }

    nonisolated static let brew = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) }
    private nonisolated static func casks(_ brew: String) -> [(cask: String, have: String, new: String)] {
        struct List: Decodable { struct Cask: Decodable { let name: String, installed_versions: [String], current_version: String }; let casks: [Cask] }
        return ((try? JSONDecoder().decode(List.self, from: ask(brew, ["outdated", "--cask", "--json=v2"])))?.casks ?? []).map { ($0.name, $0.installed_versions.last ?? "", $0.current_version) }
    }
}

struct UpdatesPanel: View {
    @ObservedObject var updates: AppUpdates
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(updates.looking ? "Asking each app's maker…" : updates.all.isEmpty ? (updates.looked == nil ? "See which of your apps are out of date" : "Everything is up to date") : "\(updates.all.count) \(updates.all.count == 1 ? "app has" : "apps have") an update").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("Check Now") { updates.look() }.buttonStyle(Pill()).disabled(updates.looking)
            }
            ScrollView(showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(updates.all) { one in
                        HStack(spacing: 14) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: one.app.path)).resizable().frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 1) { Text(one.name).fontWeight(.semibold); Text("\(one.have) to \(one.new)").foregroundStyle(quiet) }.lineLimit(1)
                            Spacer(minLength: 0)
                            if updates.busy.contains(one.id) { ProgressView().controlSize(.small) } else {
                                Button(one.goesIn ? "Update" : { if case .store = one.from { "App Store" } else { "Open" } }()) { updates.update(one) }.buttonStyle(Pill(fill: one.goesIn ? tint : .white.opacity(0.12), ink: one.goesIn ? ink : bright))
                                    .help(one.goesIn ? "Downloads it and puts it in" : "Its update goes in from there")
                            }
                        }
                        .frame(height: 46)
                    }
                }
            }
        }
        .onAppear { if updates.looked == nil { updates.look() } }
    }
}

// MARK: What opens with the Mac

@MainActor final class Startup: ObservableObject {
    struct Item: Identifiable, Equatable, Sendable {
        enum Kind: Equatable, Sendable { case login, agent, system }
        let name: String, label: String, path: String, app: String?, kind: Kind
        var on: Bool
        var id: String { "\(kind)" + label + path }
    }
    @Published private(set) var items: [Item]?
    @Published private(set) var said = ""
    private static let off = "startupOff" // login items that were turned off here, so they can come back

    func look() { Task { items = await Task.detached { Self.find() }.value } }

    private nonisolated static func find() -> [Item] {
        var all: [Item] = []
        let logins = script("""
            tell application "System Events"
              set found to ""
              repeat with one in login items
                set found to found & (name of one) & tab & (path of one) & linefeed
              end repeat
              return found
            end tell
            """)
        for line in logins.out.split(separator: "\n") {
            let parts = line.split(separator: "\t").map(String.init)
            if parts.count == 2 { all.append(Item(name: parts[0], label: parts[0], path: parts[1], app: parts[1], kind: .login, on: true)) }
        }
        for path in Prefs.store.stringArray(forKey: off) ?? [] where !all.contains(where: { $0.path == path }) && FileManager.default.fileExists(atPath: path) {
            let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            all.append(Item(name: name, label: name, path: path, app: path, kind: .login, on: false))
        }
        let disabled = switchedOff(String(decoding: ask("/bin/launchctl", ["print-disabled", "gui/\(getuid())"]), as: UTF8.self)), system = switchedOff(String(decoding: ask("/bin/launchctl", ["print-disabled", "system"]), as: UTF8.self))
        for (folder, kind) in [(NSHomeDirectory() + "/Library/LaunchAgents", Item.Kind.agent), ("/Library/LaunchAgents", .agent), ("/Library/LaunchDaemons", .system)] {
            for file in (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "plist" {
                guard let data = try? Data(contentsOf: file), let about = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any], let label = about["Label"] as? String else { continue }
                let tool = about["Program"] as? String ?? (about["ProgramArguments"] as? [String])?.first ?? "", app = tool.range(of: ".app/").map { String(tool[..<$0.lowerBound]) + ".app" }
                let name = app.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent } ?? label.split(separator: ".").dropFirst().map { $0.capitalized }.joined(separator: " ")
                all.append(Item(name: name.isEmpty ? label : name, label: label, path: file.path, app: app, kind: kind, on: !(kind == .system ? system : disabled).contains(label)))
            }
        }
        return all.sorted { ($0.kind == .system ? 1 : 0, $0.name.lowercased()) < ($1.kind == .system ? 1 : 0, $1.name.lowercased()) }
    }

    /// Nothing is deleted. A login item is taken off macOS's list and remembered here, a helper is told not to start.
    func flip(_ item: Item) {
        let on = !item.on
        if item.kind == .login {
            var kept = Prefs.store.stringArray(forKey: Self.off) ?? []
            if on { kept.removeAll { $0 == item.path } } else if !kept.contains(item.path) { kept.append(item.path) }
            if !on { Prefs.store.set(kept, forKey: Self.off) } // before it's taken off, so it can't be lost
            Task {
                let ok = await Task.detached {
                    on ? script("on run argv\ntell application \"System Events\" to make login item at end with properties {path:item 1 of argv, hidden:false}\nend run", [item.path]).ok
                       : script("on run argv\ntell application \"System Events\" to delete (every login item whose path is (item 1 of argv))\nend run", [item.path]).ok
                }.value
                if on, ok { Prefs.store.set(kept, forKey: Self.off) }
                said = ok ? "" : "macOS didn't let Ridgeline change that. Allow it to control System Events, then try again."
                look()
            }
        } else {
            Task {
                let me = "gui/\(getuid())"
                await Task.detached {
                    _ = ask("/bin/launchctl", [on ? "enable" : "disable", "\(me)/\(item.label)"])
                    _ = on ? ask("/bin/launchctl", ["bootstrap", me, item.path]) : ask("/bin/launchctl", ["bootout", "\(me)/\(item.label)"])
                }.value
                look()
            }
        }
    }
}

struct StartupView: View {
    @ObservedObject var startup: Startup
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Opens with your Mac").font(.system(size: 28, weight: .light))
                Text("Turn off what you don't need at the start. The apps stay on your Mac and still open when you want them.").foregroundStyle(quiet)
            }
            if let items = startup.items {
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.flexible(maximum: 400), spacing: 60), GridItem(.flexible(maximum: 400))], alignment: .leading, spacing: 14) {
                        ForEach(items) { item in
                            HStack(spacing: 14) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: item.app ?? item.path)).resizable().frame(width: 30, height: 30).opacity(item.on ? 1 : 0.45)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name).fontWeight(.medium)
                                    Text(item.kind == .login ? "Opens when you log in" : item.kind == .agent ? "Works in the background" : "Works for the whole Mac").foregroundStyle(quiet)
                                }
                                .lineLimit(1)
                                Spacer(minLength: 0)
                                if item.kind == .system { Text(item.on ? "On" : "Off").foregroundStyle(quiet).help("Only System Settings can change this one") }
                                else { Toggle(item.name, isOn: Binding { item.on } set: { _ in startup.flip(item) }).toggleStyle(.switch).labelsHidden() }
                            }
                            .help(item.label)
                        }
                    }
                }
                .frame(maxHeight: 430)
                if items.isEmpty { Text("Nothing opens by itself").foregroundStyle(quiet) }
            } else { Text("Looking…").foregroundStyle(quiet) }
            if !startup.said.isEmpty { Text(startup.said).foregroundStyle(warm) }
            HStack(spacing: 14) {
                Button("Open Login Items Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!) }.buttonStyle(Pill())
                Text("Newer apps sign up there directly, and macOS doesn't let another app switch those.").foregroundStyle(quiet)
            }
        }
        .frame(maxWidth: 860, alignment: .leading).padding(.horizontal, 40)
        .onAppear { startup.look() }
    }
}

// MARK: Smart sleep

/// Apps you haven't touched for a while get only the time nobody else wants. They keep running, so nothing unsaved is ever at risk.
@MainActor final class Drowse {
    private var used: [pid_t: Date] = [:], slow: Set<pid_t> = [], looked = Date.distantPast, offered: [String: Date] = [:]
    var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }

    func came(_ app: NSRunningApplication) { used[app.processIdentifier] = Date(); wake(app.processIdentifier) }
    func went(_ app: NSRunningApplication) { used[app.processIdentifier] = Date() }

    func tick() {
        guard Prefs.on("drowse") else { return wakeAll() }
        guard Date().timeIntervalSince(looked) > 60 else { return }
        looked = Date()
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isActive && $0.bundleIdentifier != "com.apple.finder" }, busy = Self.busy, wait = Prefs.number("drowseMinutes") * 60
        for app in apps {
            let pid = app.processIdentifier
            guard let last = used[pid] else { used[pid] = Date(); continue }
            if busy.contains(pid) || AppList.ids("drowseNever").contains(app.bundleIdentifier ?? "") { wake(pid); used[pid] = Date(); continue }
            if Date().timeIntervalSince(last) > wait, !slow.contains(pid), setpriority(4 /* a process */, id_t(pid), 0x1000 /* background */) == 0 { slow.insert(pid) }
        }
        slow = slow.filter { pid in apps.contains { $0.processIdentifier == pid } }
        offer(apps)
    }

    /// Playing sound, calling, downloading or exporting: these ask macOS to stay awake, so they're never slowed.
    private static var busy: Set<pid_t> {
        var all: Set<pid_t> = [], holds: Unmanaged<CFDictionary>?
        if IOPMCopyAssertionsByProcess(&holds) == kIOReturnSuccess, let list = holds?.takeRetainedValue() as? [NSNumber: Any] { all.formUnion(list.keys.map(\.int32Value)) }
        if #available(macOS 14.2, *) {
            for one in Sound.processes where (Sound.read(one, kAudioProcessPropertyIsRunning, UInt32(0)) ?? 0) != 0 { if let pid = Sound.read(one, kAudioProcessPropertyPID, pid_t(0)) { all.insert(pid) } }
        }
        return all
    }

    /// A big app left alone for hours: offered once a day, and quitting asks about unsaved work like it always does.
    private func offer(_ apps: [NSRunningApplication]) {
        guard Prefs.on("drowseOffer"), MacLoad.memory.used / MacLoad.memory.all > 0.8 else { return }
        let old = apps.filter { slow.contains($0.processIdentifier) && Date().timeIntervalSince(used[$0.processIdentifier] ?? Date()) > 2 * 3600 && Date().timeIntervalSince(offered[$0.bundleIdentifier ?? ""] ?? .distantPast) > 86400 }
        guard !old.isEmpty else { return }
        Task {
            let all = await Task.detached { appUse(String(decoding: ask("/bin/ps", ["-Axo", "pcpu=,rss=,comm="]), as: UTF8.self)) }.value
            guard let (app, use) = old.compactMap({ app in all.first { $0.path == app.bundleURL?.path }.map { (app, $0) } }).max(by: { $0.1.bytes < $1.1.bytes }), use.bytes > 1_500_000_000 else { return }
            offered[app.bundleIdentifier ?? ""] = Date()
            say("\(app.localizedName ?? "An app") holds \(ByteCountFormatter.string(fromByteCount: Int64(use.bytes), countStyle: .memory)) and hasn't been used for hours", "Quit") { app.terminate() }
        }
    }

    private func wake(_ pid: pid_t) { if slow.remove(pid) != nil { setpriority(4, id_t(pid), 0) } }
    func wakeAll() { for pid in slow { setpriority(4, id_t(pid), 0) }; slow = [] }
}

// MARK: Quit when the last window closes

/// Off to begin with. Apps are asked to quit, so they can still ask about unsaved work.
@MainActor final class LastWindow {
    private var had: Set<pid_t> = [], empty: [pid_t: Int] = [:], count = 0
    func tick() {
        guard Prefs.on("quitEmpty") else { had = []; empty = [:]; return }
        count += 1
        guard count % 3 == 0, let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        var now: Set<pid_t> = []
        for one in all where one[kCGWindowLayer as String] as? Int == 0 {
            guard let pid = one[kCGWindowOwnerPID as String] as? pid_t, let box = one[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: box), frame.width > 90, frame.height > 60, one[kCGWindowAlpha as String] as? Double != 0 else { continue }
            now.insert(pid)
        }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.isFinishedLaunching && !app.isHidden && !["com.apple.finder", Bundle.main.bundleIdentifier].contains(app.bundleIdentifier) {
            let pid = app.processIdentifier
            if now.contains(pid) { had.insert(pid); empty[pid] = nil; continue }
            guard had.contains(pid), !AppList.ids("quitNever").contains(app.bundleIdentifier ?? "") else { continue }
            empty[pid, default: 0] += 1
            if empty[pid] == 2 { app.terminate(); had.remove(pid) }
        }
    }
}

// MARK: Taking an app off the Mac

@MainActor final class Remover: ObservableObject {
    struct App: Identifiable, Sendable { let url: URL, name: String, id: String }
    struct Rest: Sendable { let files: [URL], size: Int64 }
    @Published fileprivate var apps: [App] = []
    @Published fileprivate var picked: App?
    @Published fileprivate var rest: Rest?
    @Published fileprivate var said = ""

    fileprivate func look() {
        said = ""
        Task {
            apps = await Task.detached {
                ["/Applications", NSHomeDirectory() + "/Applications"].flatMap { (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: $0), includingPropertiesForKeys: nil)) ?? [] }.compactMap { url in
                    guard url.pathExtension == "app", let id = Bundle(url: url)?.bundleIdentifier, !id.hasPrefix("com.apple."), id != Bundle.main.bundleIdentifier else { return nil }
                    return App(url: url, name: url.deletingPathExtension().lastPathComponent, id: id)
                }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            }.value
        }
    }
    fileprivate func pick(_ app: App?) {
        (picked, rest) = (app, nil)
        guard let app else { return }
        Task { let found = await Task.detached { Self.leftovers(app) }.value; if picked?.id == app.id { rest = found } }
    }
    /// Only things filed under the app's own identifier, or in a folder with exactly its name.
    private nonisolated static func leftovers(_ app: App) -> Rest {
        let home = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library"), id = app.id.lowercased()
        var found = [app.url]
        for folder in ["Application Support", "Caches", "Preferences", "Containers", "Group Containers", "Logs", "Saved Application State", "HTTPStorages", "WebKit", "Cookies", "LaunchAgents", "Application Scripts"] {
            for one in (try? FileManager.default.contentsOfDirectory(at: home.appendingPathComponent(folder), includingPropertiesForKeys: nil)) ?? [] {
                let name = one.lastPathComponent.lowercased()
                if name == id || name.hasPrefix(id + ".") || (folder == "Group Containers" && name.hasSuffix("." + id)) || (["Application Support", "Caches", "Logs"].contains(folder) && name == app.name.lowercased()) { found.append(one) }
            }
        }
        return Rest(files: found, size: found.reduce(0) { $0 + Health.size($1) })
    }
    fileprivate func remove() {
        guard let app = picked, let rest else { return }
        guard NSRunningApplication.runningApplications(withBundleIdentifier: app.id).isEmpty else {
            NSRunningApplication.runningApplications(withBundleIdentifier: app.id).forEach { $0.terminate() }
            return said = "\(app.name) is closing. Press it once more when it's gone."
        }
        NSWorkspace.shared.recycle(rest.files) { [weak self] done, _ in
            DispatchQueue.main.async {
                self?.said = done.count == rest.files.count ? "\(app.name) is in the Trash. You can still put it back from there." : "Moved \(done.count) of \(rest.files.count) things to the Trash. macOS kept the rest."
                self?.pick(nil)
                self?.look()
            }
        }
    }
}

struct RemoverView: View {
    @ObservedObject var remover: Remover
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let app = remover.picked {
                HStack(spacing: 18) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 4) { Text("Uninstall \(app.name)?").font(.system(size: 28, weight: .light)); Text(remover.rest.map { "The app and \($0.files.count - 1) things it kept, \(ByteCountFormatter.string(fromByteCount: $0.size, countStyle: .file)). It all goes to the Trash." } ?? "Finding what it kept…").foregroundStyle(quiet) }
                }
                ScrollView { VStack(alignment: .leading, spacing: 7) { ForEach(remover.rest?.files ?? [], id: \.self) { Text(($0.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(quiet).lineLimit(1).truncationMode(.middle) } }.frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 230)
                HStack(spacing: 12) { Button("Move to Trash") { remover.remove() }.buttonStyle(Pill(fill: warm, ink: ink)).disabled(remover.rest == nil); Button("Back") { remover.pick(nil) }.buttonStyle(Pill()) }
            } else {
                VStack(alignment: .leading, spacing: 5) { Text("Uninstall an app").font(.system(size: 28, weight: .light)); Text("Takes what it left behind too. Apple's own apps aren't listed.").foregroundStyle(quiet) }
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 16), count: 7), spacing: 22) {
                        ForEach(remover.apps) { app in
                            Button { remover.pick(app) } label: { VStack(spacing: 8) { Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 52, height: 52); Text(app.name).lineLimit(1) }.frame(width: 104).contentShape(Rectangle()) }
                        }
                    }
                }
                .frame(maxHeight: 420)
            }
            if !remover.said.isEmpty { Text(remover.said).foregroundStyle(warm) }
        }
        .frame(width: 830, alignment: .leading).onAppear { remover.pick(nil); remover.look() }
    }
}

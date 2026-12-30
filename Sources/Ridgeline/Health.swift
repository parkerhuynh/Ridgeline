import RidgelineCore
import SwiftUI

/// How the Mac is doing, and what can be done about it.
@MainActor final class Health: ObservableObject {
    struct Leftover: Identifiable { let name: String, note: String, files: [URL], size: Int64; var id: String { name } }
    @Published fileprivate var apps: [AppUse] = []
    @Published fileprivate var processor = 0.0
    @Published fileprivate var memory = 0.0
    @Published fileprivate var free: (left: Int64, all: Int64) = (0, 1)
    @Published fileprivate var leftovers: [Leftover]?
    @Published fileprivate var battery = ""
    @Published fileprivate var said = ""

    func look() {
        processor = MacLoad.processor
        let now = MacLoad.memory
        memory = now.all > 0 ? now.used / now.all : 0
        if let room = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) { free = (room.volumeAvailableCapacityForImportantUsage ?? 0, Int64(room.volumeTotalCapacity ?? 1)) }
        Task { apps = await Task.detached { Array(appUse(String(data: ask("/bin/ps", ["-Axo", "pcpu=,rss=,comm="]), encoding: .utf8) ?? "").prefix(6)) }.value }
    }

    /// The slower things, once each time it opens.
    func open() {
        look()
        said = ""
        Task { battery = await Task.detached { Self.readBattery(ask("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"])) }.value }
        Task { leftovers = await Task.detached { Self.findLeftovers() }.value }
    }

    nonisolated static func readBattery(_ data: Data) -> String {
        let root = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["SPPowerDataType"] as? [[String: Any]] ?? []
        guard let about = root.lazy.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first else { return "" }
        let most = about["sppower_battery_health_maximum_capacity"] as? String, cycles = about["sppower_battery_cycle_count"] as? Int
        return [most.map { "Holds \($0) of a new battery's charge" }, cycles.map { "\($0) charge cycles" }].compactMap { $0 }.joined(separator: ", ")
    }

    nonisolated static func size(_ url: URL) -> Int64 {
        guard let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        let own = (try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0
        return all.reduce(Int64(own)) { $0 + Int64((try? ($1 as? URL)?.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0) }
    }

    nonisolated private static func findLeftovers() -> [Leftover] {
        let files = FileManager.default, home = files.homeDirectoryForCurrentUser
        func inside(_ folder: URL) -> [URL] { (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] }
        func old(_ url: URL, _ days: Double) -> Bool { ((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()) < Date().addingTimeInterval(-days * 86400) }
        let installers = inside(home.appendingPathComponent("Downloads")).filter { ["dmg", "pkg"].contains($0.pathExtension.lowercased()) && old($0, 7) }
        // Only caches nothing has touched in three months. Apps make them again when they need them.
        let caches = inside(home.appendingPathComponent("Library/Caches")).filter { old($0, 90) }
        let trash = inside(home.appendingPathComponent(".Trash"))
        return [("Old installers", "In Downloads for over a week", installers), ("Unused caches", "Nothing has touched them in three months", caches), ("Trash", "Already thrown away", trash)].compactMap { name, note, found in
            let all = found.reduce(Int64(0)) { $0 + size($1) }
            return all > 1_000_000 ? Leftover(name: name, note: note, files: found, size: all) : nil
        }
    }

    /// Goes to the Trash, so it can be put back. The Trash itself opens in Finder, where macOS asks before emptying.
    fileprivate func clear(_ one: Leftover) {
        guard one.name != "Trash" else { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")); return }
        NSWorkspace.shared.recycle(one.files) { [weak self] done, _ in
            DispatchQueue.main.async { self?.said = done.count == one.files.count ? "\(one.name) moved to the Trash" : "Moved \(done.count) of \(one.files.count). The rest are in use"; self?.leftovers?.removeAll { $0.id == one.id } }
        }
    }
}

struct HealthView: View {
    @ObservedObject var health: Health
    var run: (Act) -> Void = { _ in }
    private var heat: String {
        switch ProcessInfo.processInfo.thermalState { case .nominal: "Cool"; case .fair: "Warm"; case .serious: "Hot, so it's slowing down"; default: "Too hot. Give it a rest" }
    }
    private var up: String {
        let hours = Int(ProcessInfo.processInfo.systemUptime / 3600)
        return hours < 48 ? "On for \(hours < 2 ? "an hour" : "\(hours) hours")" : "On for \(hours / 24) days"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 44) {
            HStack(alignment: .top, spacing: 46) {
                Dial(part: health.processor, name: "Processor", low: health.processor > 0.85).frame(width: 150)
                Dial(part: health.memory, name: "Memory", low: health.memory > 0.9).frame(width: 150)
                Dial(part: 1 - Double(health.free.left) / Double(max(health.free.all, 1)), name: "\(size(health.free.left)) free", low: health.free.left < health.free.all / 12).frame(width: 150)
                if let now = Battery.now { Dial(part: Double(now.percent) / 100, name: now.plugged ? "Battery, plugged in" : "Battery", low: now.percent <= 20).frame(width: 150) }
            }
            HStack(alignment: .top, spacing: 70) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Working hardest").font(.system(size: 17, weight: .semibold))
                    ForEach(health.apps, id: \.path) { use in
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: use.path)).resizable().frame(width: 26, height: 26)
                            Text(URL(fileURLWithPath: use.path).deletingPathExtension().lastPathComponent).lineLimit(1).frame(width: 130, alignment: .leading)
                            Text("\(Int(use.cpu.rounded()))%").monospacedDigit().foregroundStyle(quiet).frame(width: 46, alignment: .trailing)
                            Text(size(Int64(use.bytes))).monospacedDigit().foregroundStyle(quiet).frame(width: 70, alignment: .trailing)
                            if let app = running(use.path) { Button("Quit") { app.terminate() }.buttonStyle(Pill()) } else { Color.clear.frame(width: 60, height: 34) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text("Safe to clear").font(.system(size: 17, weight: .semibold))
                    if let all = health.leftovers {
                        if all.isEmpty { Text("Nothing worth clearing").foregroundStyle(quiet) }
                        ForEach(all) { one in
                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 2) { Text("\(one.name), \(size(one.size))"); Text(one.note).foregroundStyle(quiet) }.frame(width: 230, alignment: .leading)
                                if one.name != "Trash" { Button("Show") { NSWorkspace.shared.activateFileViewerSelecting(Array(one.files.prefix(50))) }.buttonStyle(Pill(fill: .clear)) }
                                Button(one.name == "Trash" ? "Open" : "Move to Trash") { health.clear(one) }.buttonStyle(Pill())
                            }
                        }
                    } else { Text("Looking…").foregroundStyle(quiet) }
                    if !health.said.isEmpty { Text(health.said).foregroundStyle(warm) }
                    Text([health.battery, heat, up].filter { !$0.isEmpty }.joined(separator: "\n")).foregroundStyle(quiet).lineSpacing(5).padding(.top, 12)
                }
            }
        }
        .overlay(alignment: .bottomTrailing) { HStack(spacing: 10) { ForEach([Act.startup, .remover, .wifi], id: \.self) { act in Button(act.rawValue) { run(act) }.buttonStyle(Pill()) } }.offset(y: 62) }
        .onAppear { health.open() }.onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in health.look() }
    }
    private func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    private func running(_ path: String) -> NSRunningApplication? { NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == path && $0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder" } }
}

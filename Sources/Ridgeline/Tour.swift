import OSLog
import RidgelineCore
import SwiftUI

/// A short walk through what Ridgeline does. Every stop has a switch, so you can turn off what you don't want on the way.
struct TourView: View {
    struct Stop { let icon: String, title: String, words: String, keys: String, name: String, act: Act? }
    static var stops: [Stop] { [
        Stop(icon: "mountain.2", title: "The mountain is your day", words: "The climber crosses the ridge from morning to night, with your events along the way and a tent at the end. The sky, snow, wind and stars are the real ones outside. Click the climber to go closer.", keys: "climber", name: "The climber", act: nil),
        Stop(icon: "rectangle.topthird.inset.filled", title: "The notch holds everything", words: "Click it for music, your day, Podium's to-dos, notes, files and Claude's limits. Drag it down for a timer. Drop files on it to keep them. Every setting is in it too, last in the row.", keys: "notch", name: "The notch", act: .notes),
        Stop(icon: "dock.rectangle", title: "One dock", words: "Rest the pointer on an app to see its windows. Right-click to quit it. Drag icons into the order you like.", keys: "dock", name: "Ridgeline's dock", act: nil),
        Stop(icon: "folder", title: "Your files", words: "Folders open in Ridgeline's own windows. Press Space for a quick look, and Command Z to undo anything.", keys: "ownFiles", name: "Ridgeline's file windows", act: .browse),
        Stop(icon: "rectangle.lefthalf.filled", title: "Windows that stay tidy", words: "Drag one to an edge, or press \(Shortcuts.keys(Snap.leftHalf.rawValue).words). Rest it on the right edge a moment longer and it parks there until you click it.", keys: "park", name: "Park windows at the edge", act: nil),
        Stop(icon: "command", title: "Hold Command", words: "Every shortcut in the app you're using, for as long as you hold it. Hold Control and Option for the tool wheel instead.", keys: "holdKeys", name: "Show shortcuts", act: nil),
        Stop(icon: "magnifyingglass", title: "Search everything", words: "\(Shortcuts.keys("launcher").words) finds apps, files, notes and messages, and does sums.", keys: "searchAll", name: "Search files, notes and messages too", act: nil),
        Stop(icon: "circle.lefthalf.filled", title: "Dim the rest", words: "Darkens everything behind the window you're in. It's in the notch's settings, at the bottom right, and starts off.", keys: "dim", name: "Dim the rest", act: nil),
        Stop(icon: "ladybug", title: "If something looks wrong", words: "Press the ladybug in the notch's settings. It saves a picture of your screen and what you say went wrong in one file, ready to send. Nothing leaves your Mac by itself.", keys: "", name: "", act: nil),
    ] }
    let run: (Act) -> Void, close: () -> Void
    @ObservedObject var place: TourPlace
    var body: some View {
        let stop = Self.stops[place.at]
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: stop.icon).font(.system(size: 40, weight: .light)).foregroundStyle(warm).frame(height: 54)
                Text(stop.title).font(.system(size: 42, weight: .light)).padding(.top, 20)
                Text(stop.words).font(.system(size: 18)).lineSpacing(6).foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
                Spacer(minLength: 0)
                if !stop.keys.isEmpty { TourSwitch(name: stop.name, key: stop.keys).id(stop.keys) }
            }
            .frame(height: 330, alignment: .topLeading).id(place.at)
            .transition(.asymmetric(insertion: .offset(x: place.back ? -60 : 60).combined(with: .opacity), removal: .offset(x: place.back ? 60 : -60).combined(with: .opacity)))
            HStack(spacing: 12) {
                HStack(spacing: 7) { ForEach(Self.stops.indices, id: \.self) { Circle().fill($0 == place.at ? warm : .white.opacity(0.25)).frame(width: 6, height: 6) } }.accessibilityLabel("Stop \(place.at + 1) of \(Self.stops.count)")
                Spacer()
                if let act = stop.act { Button("Show me") { run(act) }.buttonStyle(Pill()) }
                if place.at > 0 { Button("Back") { place.go(-1) }.buttonStyle(Pill()) }
                Button(place.at == Self.stops.count - 1 ? "Done" : "Next") { if !place.go(1) { close() } }.buttonStyle(Pill(fill: warm, ink: ink))
            }
            .padding(.top, 34)
        }
        .frame(width: 640)
    }
}

/// What came with this version, from the same notes as its release page.
struct NewsView: View {
    let close: () -> Void
    private let parts = news((try? String(contentsOf: Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/NOTES.md"), encoding: .utf8)) ?? "")
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What's new").font(.system(size: 42, weight: .light))
            Text("Ridgeline \(Updater.current)").font(.system(size: 18)).foregroundStyle(quiet).padding(.top, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                        VStack(alignment: .leading, spacing: 8) {
                            if !part.title.isEmpty { Text(part.title).font(.system(size: 20, weight: .medium)).foregroundStyle(warm) }
                            ForEach(part.lines, id: \.self) { Text($0).font(.system(size: 16)).lineSpacing(4).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).frame(maxHeight: min((NSScreen.main?.frame.height ?? 900) - 330, 560)).fixedSize(horizontal: false, vertical: true).padding(.top, 30)
            HStack { Spacer(); Button("Done", action: close).buttonStyle(Pill(fill: warm, ink: ink)).keyboardShortcut(.defaultAction) }.padding(.top, 30)
        }
        .frame(width: 640)
    }
}

@MainActor final class TourPlace: ObservableObject {
    @Published private(set) var at = 0
    private(set) var back = false
    func start() { at = 0 }
    /// False past the end.
    @discardableResult func go(_ step: Int) -> Bool {
        guard TourView.stops.indices.contains(at + step) else { return step < 0 }
        back = step < 0
        withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { at += step }
        return true
    }
}

private struct TourSwitch: View {
    let name: String
    @AppStorage private var on: Bool
    init(name: String, key: String) { self.name = name; _on = AppStorage(wrappedValue: false, key) }
    var body: some View { Toggle(isOn: $on) { Text(name).font(.system(size: 16)) }.toggleStyle(.switch) }
}

/// One file with a picture of the screen, what went wrong in your words, and what Ridgeline was doing. It stays on this Mac until you send it.
enum Report {
    static func picture() -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        _ = ask("/usr/sbin/screencapture", ["-x", "-t", "jpg", file.path])
        return file
    }

    @MainActor static func save(_ words: String, _ picture: URL) throws -> URL {
        let files = FileManager.default, stamp = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash)) + " " + Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()).replacingOccurrences(of: ":", with: ".")
        let name = "Ridgeline report \(stamp)", folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent(name)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder.deletingLastPathComponent()); try? files.removeItem(at: picture) }
        if files.fileExists(atPath: picture.path) { try files.copyItem(at: picture, to: folder.appendingPathComponent("screen.jpg")) }
        // Switches, sizes and named choices only: nothing you typed, no city, notes, tokens or names of files.
        let safe = ["wall", "peak", "sky", "snow", "rain", "aurora", "climbPace", "dockIcons", "barLook", "notchPanels", "notchLeft", "notchRight", "notchOpens", "wheelActs", "tidyShows", "tidyHides"]
        let settings = Prefs.start.keys.sorted().compactMap { key -> String? in
            guard let value = Prefs.store.object(forKey: key) else { return nil }
            return value is NSNumber || safe.contains(key) ? "\(key): \(value)" : nil
        }
        let screens = NSScreen.screens.map { "\(Int($0.frame.width))x\(Int($0.frame.height)) at \($0.backingScaleFactor)x, notch \(Int($0.safeAreaInsets.top))" }
        let allowed = Permissions.allCases.map { "\($0): \($0.state)" }
        var log = [String]()
        if let store = try? OSLogStore(scope: .currentProcessIdentifier), let all = try? store.getEntries(at: store.position(date: Date().addingTimeInterval(-1800))) {
            log = all.compactMap { ($0 as? OSLogEntryLog).flatMap { $0.subsystem.isEmpty ? "\($0.date.formatted(date: .omitted, time: .standard)) \($0.composedMessage)" : nil } }.suffix(300)
        }
        try """
        What went wrong
        \(words)

        Ridgeline \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        Screens: \(screens.joined(separator: "; "))

        Permissions
        \(allowed.joined(separator: "\n"))

        Settings
        \(settings.joined(separator: "\n"))

        The last half hour
        \(log.joined(separator: "\n").replacingOccurrences(of: NSHomeDirectory(), with: "~"))
        """.write(to: folder.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
        let crashes = files.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")
        let last = ((try? files.contentsOfDirectory(at: crashes, includingPropertiesForKeys: [.creationDateKey])) ?? []).filter { $0.lastPathComponent.hasPrefix("Ridgeline") && $0.pathExtension == "ips" }.max { $0.lastPathComponent < $1.lastPathComponent }
        if let last { try? files.copyItem(at: last, to: folder.appendingPathComponent(last.lastPathComponent)) }
        let zip = files.urls(for: .downloadsDirectory, in: .userDomainMask)[0].appendingPathComponent(name + ".zip")
        try? files.removeItem(at: zip)
        _ = ask("/usr/bin/ditto", ["-c", "-k", "--keepParent", folder.path, zip.path])
        guard files.fileExists(atPath: zip.path) else { throw CocoaError(.fileWriteUnknown) }
        return zip
    }
}

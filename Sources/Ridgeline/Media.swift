import AppKit
import CoreAudio
import RidgelineCore
import SwiftUI

/// What is playing. Spotify and Music announce their songs to every app, and browsers say which page is open. Anything else is only known to be making sound.
@MainActor final class Media: NSObject, ObservableObject {
    struct Track: Equatable {
        var player: String? // "Spotify" or "Music", which can be controlled directly
        var app: URL?
        var page: String? // the address, when it's a page in a browser
        var title: String, artist = ""
        var length = 0.0
        var playing = true
    }
    private(set) var id: String?, changed = Date.distantPast // Spotify's name for the song, and when it last said something
    @Published private(set) var track: Track?
    @Published private(set) var art: NSImage?
    @Published private(set) var lyrics: [(at: Double, words: String)] = []
    private var pictured = "", sung = ""
    private var position = 0.0, since = Date(), heard: (url: URL, times: Int)?, silentSince: Date?

    override init() {
        super.init()
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(spotify), name: .init("com.spotify.client.PlaybackStateChanged"), object: nil)
        center.addObserver(self, selector: #selector(music), name: .init("com.apple.Music.playerInfo"), object: nil)
        Timer.scheduledTimer(timeInterval: 2, target: self, selector: #selector(listen), userInfo: nil, repeats: true)
    }

    @objc private func spotify(_ note: Notification) {
        announced("Spotify", note, length: (note.userInfo?["Duration"] as? Double ?? 0) / 1000, at: note.userInfo?["Playback Position"] as? Double)
    }

    @objc private func music(_ note: Notification) {
        announced("Music", note, length: (note.userInfo?["Total Time"] as? Double ?? 0) / 1000, at: nil)
    }

    private func announced(_ player: String, _ note: Notification, length: Double, at place: Double?) {
        let state = note.userInfo?["Player State"] as? String
        guard let title = note.userInfo?["Name"] as? String, state != "Stopped" else {
            if track?.player == player { track = nil }
            return
        }
        let next = Track(player: player, title: title, artist: note.userInfo?["Artist"] as? String ?? "", length: length, playing: state == "Playing")
        // Music doesn't say how far in it is, so a new song counts from its start and a pause keeps its place.
        let carried = track?.title == title ? played() : 0
        position = place ?? carried
        since = Date()
        (id, changed) = (note.userInfo?["Track ID"] as? String, since)
        track = next
    }

    func played(_ now: Date = Date()) -> Double {
        guard let track else { return 0 }
        let at = position + (track.playing ? now.timeIntervalSince(since) : 0)
        return track.length > 0 ? min(at, track.length) : at
    }

    // MARK: Controls

    enum Press: String { case playPause = "playpause", next = "next track", previous = "previous track" }

    func press(_ press: Press) {
        guard let track else { return }
        if let player = track.player { return tell(player, press.rawValue) }
        // A browser has no controls to call, so this presses the keyboard's own media key, which macOS only allows with permission.
        guard Snapper.allowed else { return Snapper.ask() }
        let key = [Press.playPause: 16, .next: 17, .previous: 18][press]!
        for state in [0xA, 0xB] { // down, then up
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)), timestamp: 0, windowNumber: 0,
                               context: nil, subtype: 8, data1: key << 16 | state << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    func seek(to fraction: Double) {
        guard let track, let player = track.player, track.length > 0 else { return }
        position = track.length * min(max(fraction, 0), 1)
        since = Date()
        objectWillChange.send()
        tell(player, "set player position to \(Int(position))")
    }

    func open() {
        if let player = track?.player { tell(player, "activate") } else if let app = track?.app { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
    }

    /// macOS asks once whether Ridgeline may control the player.
    private func tell(_ player: String, _ command: String) {
        let script = Process()
        script.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        script.arguments = ["-e", "tell application \"\(player)\" to \(command)"]
        script.standardOutput = FileHandle.nullDevice
        script.standardError = FileHandle.nullDevice
        try? script.run()
    }

    // MARK: Cover and lyrics

    /// Only asked for while the notch is open, because macOS checks with you before one app may ask another.
    func dress() {
        guard let track, track.player == "Spotify", pictured != track.title + track.artist else { return }
        pictured = track.title + track.artist
        art = nil
        let song = pictured
        Task {
            let answer = await Task.detached { () -> String in
                let script = Process(), pipe = Pipe()
                script.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                script.arguments = ["-e", "tell application \"Spotify\" to artwork url of current track"]
                script.standardOutput = pipe
                script.standardError = FileHandle.nullDevice
                guard (try? script.run()) != nil else { return "" }
                return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            }.value
            guard let url = URL(string: answer.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https",
                  let (data, _) = try? await URLSession.shared.data(from: url), song == pictured else { return }
            art = NSImage(data: data)
        }
    }

    /// From lrclib.net, a free library of lyrics. It's sent the song's name and artist, and only when lyrics are on.
    func findLyrics() {
        guard Prefs.on("notchLyrics"), let track, track.player != nil, sung != track.title + track.artist else { return }
        sung = track.title + track.artist
        lyrics = []
        let song = sung
        var url = URLComponents(string: "https://lrclib.net/api/get")!
        url.queryItems = [URLQueryItem(name: "track_name", value: track.title), URLQueryItem(name: "artist_name", value: track.artist)]
        Task {
            struct Answer: Decodable { let syncedLyrics: String? }
            guard let url = url.url, let (data, _) = try? await URLSession.shared.data(from: url), song == sung,
                  let text = (try? JSONDecoder().decode(Answer.self, from: data))?.syncedLyrics else { return }
            lyrics = lyricLines(text)
        }
    }

    // MARK: Pages in a browser

    private static let safari = "com.apple.Safari", chromes: Set = ["com.google.Chrome", "company.thebrowser.Browser", "com.brave.Browser", "com.microsoft.edgemac"]
    private var page: (app: URL, tab: PageTab)?, asked = Date.distantPast
    @Published private var icons: [String: NSImage] = [:]
    private var sought: Set<String> = []
    /// The song's cover, or the site's own icon.
    var cover: NSImage? { track?.player == "Spotify" ? art : track?.page.flatMap { URL(string: $0)?.host }.flatMap { icons[$0] } }

    private func playing(_ app: URL) -> Track {
        guard Prefs.on("notchPages"), let page, page.app == app else { return Track(app: app, title: "Playing in \(app.deletingPathExtension().lastPathComponent)") }
        let name = pageName(page.tab.title, link: page.tab.link)
        return Track(app: app, page: page.tab.link, title: name.title, artist: name.site)
    }

    /// macOS asks once whether Ridgeline may control the browser. Looks again every six seconds, or a minute after a no.
    private func findPage(_ app: URL) {
        guard Prefs.on("notchPages"), Date().timeIntervalSince(asked) > 6, let id = Bundle(url: app)?.bundleIdentifier, id == Self.safari || Self.chromes.contains(id) else { return }
        asked = .distantFuture
        let before = page?.tab.link, pid = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == id }?.processIdentifier
        Task {
            let said = await Task.detached { () -> (ok: Bool, tab: PageTab?) in
                let answer = script(Self.tabs(of: id))
                return (answer.ok, playingTab(pageTabs(answer.out), loud: pid.map(Self.loud) ?? [], before: before))
            }.value
            asked = Date().addingTimeInterval(said.ok ? 0 : 60)
            page = said.tab.map { (app, $0) }
            if track?.player == nil, track?.app == app, track?.playing == true { let next = playing(app); if track != next { track = next } }
            if let link = said.tab?.link { findIcon(link) }
        }
    }

    /// Every tab as "in front, address, title". Private windows in Chrome and its relatives stay out of it.
    nonisolated private static func tabs(of id: String) -> String {
        let safari = id == safari
        return """
        set t to character id 9
        set n to character id 10
        set out to ""
        tell application id "\(id)"
            repeat with w in windows
                try
                    set {m, f} to {"", 0}
                    try
                        set m to mode of w
                    end try
                    try
                        set f to \(safari ? "index of current tab" : "active tab index") of w
                    end try
                    if m is not "incognito" then
                    set names to \(safari ? "name" : "title") of every tab of w
                    set links to URL of every tab of w
                    repeat with i from 1 to count names
                        set out to out & (i = f) & t & (item i of links) & t & (item i of names) & n
                    end repeat
                    end if
                end try
            end repeat
        end tell
        return out
        """
    }

    /// The names of the tabs Chrome marks with its little speaker. Needs Accessibility; without it, playingTab makes a good guess.
    /// shortcut: only knows Chrome's English label, add others if a Mac in another language picks the wrong tab
    nonisolated private static func loud(_ pid: pid_t) -> [String] {
        guard AXIsProcessTrusted() else { return [] }
        func value(_ element: AXUIElement, _ name: String) -> Any? { var out: CFTypeRef?; return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil }
        var names: [String] = [], looked = 0
        func look(_ element: AXUIElement, _ deep: Int) {
            looked += 1
            guard deep < 16, looked < 1500, value(element, kAXRoleAttribute) as? String != "AXWebArea" else { return }
            for name in [kAXTitleAttribute, kAXDescriptionAttribute] {
                if deep > 0, let said = value(element, name) as? String, let mark = said.range(of: " - Audio playing") { names.append(String(said[..<mark.lowerBound])) }
            }
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { look(child, deep + 1) }
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        for window in value(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] { look(window, 0) }
        return names
    }

    /// Asked from the site itself, once.
    private func findIcon(_ link: String) {
        guard let host = URL(string: link)?.host, let home = URL(string: "https://\(host)/"), sought.insert(host).inserted else { return }
        Task {
            let session = URLSession(configuration: .ephemeral)
            let html = (try? await session.data(from: home)).map { String(decoding: $0.0, as: UTF8.self) } ?? ""
            for url in [pageIcon(html, at: home), home.appendingPathComponent("favicon.ico")].compactMap({ $0 }) {
                if let (data, _) = try? await session.data(from: url), let icon = NSImage(data: data), icon.isValid { icons[host] = icon; return }
            }
        }
    }

    // MARK: Everything else

    /// Notices apps such as browsers making sound. A short chime is ignored; something paused stays for two minutes.
    @objc private func listen() {
        if track?.player != nil, track?.playing == true { return }
        if let app = soundingApp() {
            heard = heard?.url == app ? (app, heard!.times + 1) : (app, 1)
            silentSince = nil
            if heard!.times >= 3 {
                let next = playing(app)
                if track != next { track = next }
                findPage(app)
            }
        } else if let now = track, now.player == nil {
            heard = nil
            if now.playing { track?.playing = false; silentSince = Date() }
            if let silentSince, Date().timeIntervalSince(silentSince) > 120 { track = nil }
        } else { heard = nil }
    }

    private func soundingApp() -> URL? {
        guard #available(macOS 14.2, *) else { return nil }
        func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        }
        var list = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return nil }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &processes) == noErr else { return nil }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        for process in processes {
            var running = address(kAudioProcessPropertyIsRunningOutput), on: UInt32 = 0, bytes = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(process, &running, 0, nil, &bytes, &on) == noErr, on != 0 else { continue }
            var name = address(kAudioProcessPropertyBundleID), id: Unmanaged<CFString>?, idSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(process, &name, 0, nil, &idSize, &id) == noErr, var bundle = id?.takeRetainedValue() as String? else { continue }
            if bundle.hasPrefix("com.apple.WebKit") { bundle = "com.apple.Safari" } // Safari plays through a helper
            guard !["com.spotify.client", "com.apple.Music", "io.github.parkerhuynh.neonmouse"].contains(bundle) else { continue }
            if let app = apps.first(where: { $0.bundleIdentifier.map { bundle == $0 || bundle.hasPrefix($0 + ".") } ?? false }) { return app.bundleURL }
        }
        return nil
    }
}

import AppKit
import CoreAudio
import RidgelineCore
import SwiftUI

/// What is playing. Spotify and Music announce their songs to every app; anything else is only known to be making sound.
@MainActor final class Media: NSObject, ObservableObject {
    struct Track: Equatable {
        var player: String? // "Spotify" or "Music", which can be controlled directly
        var app: URL?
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
        guard AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary) else { return }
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

    // MARK: Everything else

    /// Notices apps such as browsers making sound. A short chime is ignored; something paused stays for two minutes.
    @objc private func listen() {
        if track?.player != nil, track?.playing == true { return }
        if let app = soundingApp() {
            heard = heard?.url == app ? (app, heard!.times + 1) : (app, 1)
            silentSince = nil
            if heard!.times >= 3 {
                let next = Track(app: app, title: "Playing in \(app.deletingPathExtension().lastPathComponent)")
                if track != next { track = next }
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

import AppKit
import VantageCore

/// Finds and starts songs in Spotify or Music.
final class Jukebox {
    static let spotify = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil
    weak var model: Voice?
    private var turn = 0

    /// `done` gets what is playing, or a sentence about what went wrong.
    func play(_ song: Song, done: @escaping (_ playing: Bool, String) -> Void) {
        turn += 1
        guard model?.useSpotify == true else { playInMusic(song, done); return }
        if let id = model?.notebook.track(song) {
            script("on run argv\ntell application \"Spotify\" to play track (item 1 of argv)\nend run", [id]) { [weak self] ok in
                if ok { self?.confirm(song, since: Date() - 1, done) } else { self?.search(song, done) }
            }
        } else { search(song, done) }
    }

    /// shortcut: Spotify offers no free search to other apps, so this types into its Quick Search (Command-K) and plays the first result (Shift-Return). If Spotify changes those keys, this needs changing.
    private func search(_ song: Song, _ done: @escaping (Bool, String) -> Void) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") else { done(false, "Spotify isn't installed. You can choose Music in the voice settings."); return }
        let mine = turn, before = NSWorkspace.shared.frontmostApplication
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { app, _ in
            Task { @MainActor in
                func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
                var ready: Bool { self.turn == mine && app?.isActive == true }
                for _ in 0..<40 where app?.isActive != true { await wait(0.1) }
                await wait(running ? 0.5 : 5) // a fresh start takes a while to accept keys
                guard let app, ready else { if self.turn == mine { done(false, "I couldn't get to Spotify.") }; return }
                let pid = app.processIdentifier
                ScreenActions.key(53, [], to: pid) // closes a search that is still open
                await wait(0.3)
                ScreenActions.key(40, .maskCommand, to: pid)
                await wait(0.6)
                guard ready else { return }
                ScreenActions.type(song.words.replacingOccurrences(of: " by ", with: " ", options: .caseInsensitive), to: pid)
                await wait(2) // for the results
                guard ready else { if self.turn == mine { done(false, "I stopped because you switched away from Spotify.") }; return }
                let pressed = Date()
                ScreenActions.key(36, .maskShift, to: pid)
                self.confirm(song, since: pressed) { playing, text in
                    ScreenActions.key(53, [], to: pid)
                    if playing, before != app, let home = before?.bundleURL { NSWorkspace.shared.openApplication(at: home, configuration: .init()) } // activate() is ignored for an app in the background
                    done(playing, text)
                }
            }
        }
    }

    /// Believes it only when Spotify announces a song, and remembers which one it was.
    private func confirm(_ song: Song, since: Date, _ done: @escaping (Bool, String) -> Void, tries: Int = 12) {
        let mine = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, self.turn == mine, let now = self.model?.playing() else {
                if let self, self.turn == mine, tries > 0 { self.confirm(song, since: since, done, tries: tries - 1) } else { done(false, "I've asked for it, but nothing has started. It may need you to press play.") }
                return
            }
            if now.playing, now.changed >= since {
                if let id = now.id, song.fits(title: now.title, artist: now.artist) { self.model?.notebook.learn(song, id: id) }
                done(true, "\(now.title), \(now.artist)")
            } else if tries > 0 { self.confirm(song, since: since, done, tries: tries - 1) } else { done(false, "I've asked Spotify for it, but nothing has started. It may need you to press play.") }
        }
    }

    private func playInMusic(_ song: Song, _ done: @escaping (Bool, String) -> Void) {
        let find: String, words: [String]
        switch song {
        case .artist(let a): (find, words) = ("play (some track of library playlist 1 whose artist contains (item 1 of argv))", [a])
        case .playlist(let p): (find, words) = ("play (first playlist whose name contains (item 1 of argv))", [p])
        case .track(let t):
            let by = t.range(of: " by ", options: [.backwards, .caseInsensitive])
            (find, words) = ("""
                try
                play (first track of library playlist 1 whose name contains (item 1 of argv))
                on error
                play (first track of library playlist 1 whose name contains (item 2 of argv) and artist contains (item 3 of argv))
                end try
                """, [t, by.map { String(t[..<$0.lowerBound]) } ?? t, by.map { String(t[$0.upperBound...]) } ?? ""])
        }
        script("on run argv\ntell application \"Music\"\n\(find)\nend tell\nend run", words) { ok in
            if ok { done(true, song.words); return }
            var url = URLComponents(string: "music://music.apple.com/search")!
            url.queryItems = [URLQueryItem(name: "term", value: song.words)]
            NSWorkspace.shared.open(url.url!)
            done(false, "It's not in your Music library, so I've searched for it. Pick the one you want.")
        }
    }

    /// What was said is passed as an argument, never as part of the script. macOS asks once whether Vantage may control the player.
    private func script(_ source: String, _ words: [String], _ done: @escaping (Bool) -> Void) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", source, "--"] + words
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { p in DispatchQueue.main.async { done(p.terminationStatus == 0) } }
        do { try p.run() } catch { done(false) }
    }
}

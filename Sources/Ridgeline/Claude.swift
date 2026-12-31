import AppKit
import RidgelineCore

/// Claude Code's questions, answered from the notch. Claude Code runs a small script when it needs an answer; the script leaves the question in a folder and waits.
/// Nothing is ever allowed by itself: without an answer, or without Ridgeline, the script says nothing and Claude Code asks in its own window as always.
@MainActor final class ClaudeHooks: ObservableObject {
    struct Asking: Equatable { let ask: ClaudeAsk, file: URL, pid: pid_t }
    @Published private(set) var asking: Asking? { didSet { if asking != oldValue { changed() } } }
    var changed: () -> Void = {}, finished: (String, String, NSRunningApplication?) -> Void = { _, _, _ in }
    private static let folder = ClaudeLine.folder.appendingPathComponent("claude-asks"), script = ClaudeLine.folder.appendingPathComponent("claude-ask.sh")
    private static var command: String { "'\(script.path.replacingOccurrences(of: "'", with: "'\\''"))'" }
    private static let wait = 90 // seconds
    private var watch: Timer?

    static var isOn: Bool {
        guard let hooks = ClaudeLine.read()?["hooks"] as? [String: Any], let groups = hooks["PermissionRequest"] as? [[String: Any]] else { return false }
        return groups.contains { ($0["hooks"] as? [[String: Any]] ?? []).contains { $0["command"] as? String == command } }
    }

    /// Returns false, changing nothing, when Claude Code's settings can't be read. Every hook you already have stays.
    static func set(_ on: Bool) -> Bool {
        guard var all = ClaudeLine.read() else { return false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if on {
                let there = folder.path.replacingOccurrences(of: "'", with: "'\\''")
                try """
                #!/bin/sh
                # Claude Code runs this when it needs a yes or has finished. It asks in Ridgeline's notch, and says nothing at all if Ridgeline doesn't answer.
                umask 077
                folder='\(there)'
                app=$(cat "$folder/app" 2>/dev/null)
                [ -n "$app" ] && kill -0 "$app" 2>/dev/null || exit 0
                ask="$folder/$$"
                trap 'rm -f "$ask.json" "$ask.answer" "$ask.new"' EXIT
                trap 'exit 0' HUP INT TERM
                cat > "$ask.new" && mv "$ask.new" "$ask.json" || exit 0
                [ "$1" = finished ] && { mv "$ask.json" "$folder/$PPID.json"; exit 0; }
                tries=0
                while [ $tries -lt \(wait * 5) ] && [ -e "$ask.json" ] && kill -0 "$app" 2>/dev/null; do
                    if [ -e "$ask.answer" ]; then cat "$ask.answer"; exit 0; fi
                    tries=$((tries + 1)); sleep 0.2
                done
                exit 0

                """.write(to: script, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            }
            all = hooked(all, "PermissionRequest", command, on: on, timeout: wait + 10)
            all = hooked(all, "Stop", command + " finished", on: on, timeout: 10)
            try ClaudeLine.save(all)
            return true
        } catch { return false }
    }

    func match() {
        guard Self.isOn else { return watch == nil ? () : stop() }
        guard watch == nil else { return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for old in (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: old) }
        try? "\(getpid())".write(to: Self.folder.appendingPathComponent("app"), atomically: true, encoding: .utf8)
        watch = .scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }
    func stop() { watch?.invalidate(); watch = nil; asking = nil; try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent("app")) }

    private func look() {
        // Answered in Claude Code's own window, or it gave up waiting.
        if let now = asking, !FileManager.default.fileExists(atPath: now.file.path) || kill(now.pid, 0) != 0 { asking = nil }
        let files = ((try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
        for file in files where file != asking?.file && file != asked {
            guard let data = try? Data(contentsOf: file), let pid = pid_t(file.deletingPathExtension().lastPathComponent) else { continue }
            if let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any], all["hook_event_name"] as? String == "Stop" {
                try? FileManager.default.removeItem(at: file)
                let words = (all["last_assistant_message"] as? String ?? "").split(separator: "\n").first.map(String.init) ?? ""
                finished(words, (all["cwd"] as? String).map { ($0 as NSString).lastPathComponent } ?? "", Self.app(around: pid))
            } else if let ask = ClaudeAsk(data) {
                if asking == nil { asking = Asking(ask: ask, file: file, pid: pid) } // the next one waits its turn
            } else { try? FileManager.default.removeItem(at: file) } // one that Claude Code has to ask itself, so the script stops waiting
        }
    }

    /// The window Claude Code is running in: the first real app among the programs that started it.
    static func app(around pid: pid_t) -> NSRunningApplication? {
        var pid = pid
        for _ in 0..<12 where pid > 1 {
            if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { return app }
            var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
            guard sysctl(&name, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
            pid = info.kp_eproc.e_ppid
        }
        return nil
    }

    /// nil hands the question back to Claude Code's own window.
    func answer(_ allow: Bool?) {
        guard let now = asking else { return }
        let base = now.file.deletingPathExtension()
        if let allow {
            let half = base.appendingPathExtension("new")
            try? ClaudeAsk.answer(allow).write(to: half, atomically: false, encoding: .utf8)
            try? FileManager.default.moveItem(at: half, to: base.appendingPathExtension("answer"))
        } else { try? FileManager.default.removeItem(at: now.file) }
        asked = now.file
        asking = nil
    }
    private var asked: URL?
}

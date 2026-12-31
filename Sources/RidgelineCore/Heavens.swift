import CoreGraphics
import Foundation

/// The real sky: where the stars are over the mountain, for any place and moment.
public struct Heavens {
    public struct Star { public let ra, de, bright, tint: Double }
    public struct Figure { public let name: String, lines: [[(ra: Double, de: Double)]] }
    public let stars: [Star], figures: [Figure]

    public init(_ text: String) {
        let parts = text.components(separatedBy: "\n\n")
        stars = (parts.first ?? "").split(separator: "\n").compactMap { line in
            let n = line.split(separator: " ").compactMap { Double($0) }
            return line.hasPrefix("#") || n.count != 4 ? nil : Star(ra: n[0], de: n[1], bright: n[2], tint: n[3])
        }
        figures = parts.count < 2 ? [] : parts[1].split(separator: "\n").compactMap { line in
            let half = line.split(separator: "|")
            guard half.count == 2 else { return nil }
            return Figure(name: String(half[0]), lines: half[1].split(separator: ";").map { $0.split(separator: " ").compactMap { pair in
                let n = pair.split(separator: ",").compactMap { Double($0) }
                return n.count == 2 ? (n[0], n[1]) : nil
            } })
        }
    }

    /// Which part of the sky is overhead, in degrees.
    public static func sidereal(_ date: Date, longitude: Double) -> Double {
        let days = date.timeIntervalSince1970 / 86400 + 2_440_587.5 - 2_451_545
        let turn = (280.46061837 + 360.98564736629 * days + longitude).truncatingRemainder(dividingBy: 360)
        return turn < 0 ? turn + 360 : turn
    }

    /// Where a star stands on the 1440 by 900 picture, or nil when it's down or behind you. You look south, or north from below the equator, where the sky is busiest.
    public static func place(ra: Double, de: Double, sidereal: Double, latitude: Double) -> CGPoint? {
        let r = Double.pi / 180, turn = (sidereal - ra) * r, d = de * r, here = latitude * r, tilt = 34 * r, south = latitude >= 0
        let up = sin(d) * sin(here) + cos(d) * cos(here) * cos(turn)
        let east = -cos(d) * sin(turn), north = sin(d) * cos(here) - cos(d) * sin(here) * cos(turn)
        let ahead = south ? -north : north, depth = ahead * cos(tilt) + up * sin(tilt)
        guard up > 0, depth > -0.2 else { return nil }
        let reach = 2 / (1 + depth) * 545, across = south ? -east : east
        return CGPoint(x: 720 + across * reach, y: 335 - (up * cos(tilt) - ahead * sin(tilt)) * reach)
    }
}

/// How far the last light has climbed the mountain: 0 an hour before sunset, 1 when it leaves the summit a few minutes after. nil the rest of the day.
public func lastLight(_ now: Date, sunset: Date) -> Double? {
    let part = (now.timeIntervalSince(sunset) + 3600) / 4500
    return (0...1).contains(part) ? part : nil
}

/// A color between the ones in a list, each with where it belongs from 0 to 1.
public func blend(_ stops: [(at: Double, color: [Double])], _ part: Double) -> [Double] {
    guard let next = stops.firstIndex(where: { $0.at >= part }) else { return stops.last?.color ?? [] }
    guard next > 0 else { return stops[0].color }
    let a = stops[next - 1], b = stops[next], k = (part - a.at) / max(b.at - a.at, 1e-9)
    return zip(a.color, b.color).map { $0 + ($1 - $0) * k }
}

/// How hard the wind blows things about, from meters a second: 0 is still, 1 is a gale.
public func gust(_ wind: Double) -> Double { min(max(wind, 0) / 17, 1) }

/// Minutes for how far the notch is pulled down, in steps of 5.
public func pulled(_ points: Double) -> Int { min(max(Int(((points - 14) / 4.4 / 5).rounded()) * 5, 0), 60) }

/// How a menu writes a shortcut. macOS leaves out Command when bit 8 is set, and only names the others.
public func shortcut(_ key: String, modifiers: Int) -> String {
    (modifiers & 16 != 0 ? "fn " : "") + (modifiers & 4 != 0 ? "⌃" : "") + (modifiers & 2 != 0 ? "⌥" : "") + (modifiers & 1 != 0 ? "⇧" : "") + (modifiers & 8 == 0 ? "⌘" : "") + key
}

/// What Claude wants to do, in one line, from what Claude Code hands its hook.
public struct ClaudeAsk: Equatable {
    public let tool: String, detail: String, about: String, project: String
    public init?(_ data: Data) {
        guard let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any], all["hook_event_name"] as? String == "PermissionRequest", let tool = all["tool_name"] as? String,
              !["AskUserQuestion", "ExitPlanMode"].contains(tool) else { return nil } // those need more than a yes
        let input = all["tool_input"] as? [String: Any] ?? [:]
        self.tool = tool
        detail = ["command", "file_path", "url", "notebook_path", "query", "pattern"].lazy.compactMap { input[$0] as? String }.first ?? input.keys.sorted().compactMap { key in (input[key] as? String).map { "\(key): \($0)" } }.joined(separator: ", ")
        about = input["description"] as? String ?? ""
        project = (all["cwd"] as? String).map { ($0 as NSString).lastPathComponent } ?? ""
    }
    public var question: String {
        switch tool {
        case "Bash", "Monitor": "Can Claude run this?"
        case "Edit", "Write", "NotebookEdit", "MultiEdit": "Can Claude change this file?"
        case "Read": "Can Claude read this?"
        case "WebFetch", "WebSearch": "Can Claude open this?"
        default: "Can Claude use \(tool.split(separator: "_").last.map(String.init) ?? tool)?"
        }
    }
    /// The answer Claude Code reads.
    public static func answer(_ allow: Bool) -> String {
        "{\"hookSpecificOutput\":{\"hookEventName\":\"PermissionRequest\",\"decision\":{\"behavior\":\"\(allow ? "allow" : "deny")\"\(allow ? "" : ",\"message\":\"Not allowed, answered in Ridgeline\"")}}}"
    }
}

/// Adds Ridgeline's command to one of Claude Code's hooks, or takes it out, and leaves every other hook alone.
public func hooked(_ settings: [String: Any], _ event: String, _ command: String, on: Bool, timeout: Int) -> [String: Any] {
    var all = settings, hooks = settings["hooks"] as? [String: Any] ?? [:]
    var groups = (hooks[event] as? [[String: Any]] ?? []).compactMap { group -> [String: Any]? in
        var group = group, inside = group["hooks"] as? [[String: Any]] ?? []
        guard inside.contains(where: { $0["command"] as? String == command }) else { return group }
        inside.removeAll { $0["command"] as? String == command }
        group["hooks"] = inside
        return inside.isEmpty ? nil : group
    }
    if on { groups.append(["hooks": [["type": "command", "command": command, "timeout": timeout]]]) }
    hooks[event] = groups.isEmpty ? nil : groups
    all["hooks"] = hooks.isEmpty ? nil : hooks
    return all
}

/// Whether a progress bar that has gone away was worth waiting for and got to the end. `last` is nil for one that never says how far it is.
public func longEnough(_ seconds: Double, last: Double?) -> Bool { seconds >= 20 && (last ?? 1) >= 0.8 }

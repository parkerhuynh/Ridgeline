import Foundation

/// A shortcut: the key, what's held with it the way Carbon counts them, and what's printed on the key.
public struct Keys: Equatable {
    public static let command = 256, shift = 512, option = 2048, control = 4096
    public let code: Int, with: Int, name: String
    public init(_ code: Int, _ with: Int, _ name: String) { (self.code, self.with, self.name) = (code, with, name) }

    public init(_ code: Int, _ name: String) { self.init(code, Self.control | Self.option, name) }

    /// The way it's kept in the settings.
    public init?(text: String) {
        let parts = text.split(separator: ",", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let code = Int(parts[0]), let with = Int(parts[1]), !parts[2].isEmpty else { return nil }
        self.init(code, with, String(parts[2]))
    }
    public var text: String { "\(code),\(with),\(name)" }

    private static let held = [(control, "⌃", "Control"), (option, "⌥", "Option"), (shift, "⇧", "Shift"), (command, "⌘", "Command")]
    public var shown: String { Self.held.filter { with & $0.0 != 0 }.map(\.1).joined() + name }
    public var words: String { (Self.held.filter { with & $0.0 != 0 }.map(\.2) + [name]).joined(separator: " ") }

    /// Shift or nothing at all would take a key away from typing, except for F1 and up.
    public var works: Bool { with & (Self.command | Self.option | Self.control) != 0 || name.count > 1 && name.hasPrefix("F") }
    public func same(_ other: Keys) -> Bool { code == other.code && with == other.with }
}

/// Shortcuts in another app's settings, written the way most Mac apps do: as Carbon numbers, or as a key with AppKit's flags.
public func keysKept(in value: Any) -> [Keys] {
    if let text = value as? String {
        return text.contains("carbonKeyCode") ? (try? JSONSerialization.jsonObject(with: Data(text.utf8))).map { keysKept(in: $0) } ?? [] : []
    }
    if let list = value as? [Any] { return list.flatMap { keysKept(in: $0) } }
    guard let all = value as? [String: Any] else { return [] }
    if let code = all["carbonKeyCode"] as? Int, let with = all["carbonModifiers"] as? Int { return [Keys(code, with, "?")] }
    if let code = all["keyCode"] as? Int, let flags = all["modifierFlags"] as? Int {
        return [Keys(code, [(1 << 17, Keys.shift), (1 << 18, Keys.control), (1 << 19, Keys.option), (1 << 20, Keys.command)].reduce(0) { flags & $1.0 != 0 ? $0 | $1.1 : $0 }, "?")]
    }
    return all.values.flatMap { keysKept(in: $0) }
}

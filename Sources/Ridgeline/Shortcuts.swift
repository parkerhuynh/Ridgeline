import Carbon.HIToolbox
import RidgelineCore
import SwiftUI

/// Every shortcut Ridgeline has, the ones you changed, and the ones something else answers to as well.
@MainActor final class Shortcuts: ObservableObject {
    static let shared = Shortcuts()
    static let all: [(id: String, name: String, keys: Keys)] = [
        ("launcher", "Search everything", Keys(kVK_Space, "Space")), ("notch", "Open the notch", Keys(kVK_ANSI_N, "N")), ("mic", "Microphone off and on", Keys(kVK_ANSI_M, "M")),
        ("talk", "Ask and command", Keys(kVK_ANSI_A, "A")), ("memo", "Hold to write a note", Keys(kVK_ANSI_S, "S")), ("clips", "Clipboard", Keys(kVK_ANSI_V, "V")),
        ("controls", "Control panel", Keys(kVK_ANSI_P, "P")), ("health", "Mac health", Keys(kVK_ANSI_H, "H")), ("board", "Edit widgets", Keys(kVK_ANSI_W, "W")),
        ("notices", "Notifications", Keys(kVK_ANSI_B, "B")), ("translate", "Translate", Keys(kVK_ANSI_L, "L")), ("capture", "Quick capture", Keys(kVK_ANSI_Q, "Q")),
        ("emoji", "Emoji and symbols", Keys(kVK_Space, controlKey | cmdKey, "Space")), ("park", "Park this window", Keys(kVK_ANSI_X, "X")), ("sticky", "Note for this app", Keys(kVK_ANSI_Z, "Z")),
        ("captions", "Live captions", Keys(kVK_ANSI_O, "O")),
    ] + Snap.allCases.map { ($0.rawValue, $0.rawValue, $0.keys) }

    @Published private(set) var chosen: [String: Keys] = (Prefs.store.dictionary(forKey: "shortcuts") as? [String: String] ?? [:]).compactMapValues(Keys.init(text:))
    /// What else answers to a shortcut, in words.
    @Published private(set) var clashes: [String: String] = [:]
    /// While you press a new one, none of them do anything.
    @Published var choosing: String? { didSet { if choosing != oldValue { changed() } } }
    var changed: () -> Void = {}
    private var held: [UInt32: (id: String, keys: Keys)] = [:]

    static func keys(_ id: String) -> Keys { shared.chosen[id] ?? all.first { $0.id == id }!.keys }

    /// Takes a shortcut, lets go of it or moves it, as the settings say. Safe to call often.
    func match(_ number: UInt32, _ id: String, _ on: Bool, released: (() -> Void)? = nil, _ action: @escaping () -> Void) {
        let next = on && choosing == nil ? Self.keys(id) : nil
        guard held[number]?.keys != next else { return }
        held[number] = next.map { (id, $0) }
        guard let next else {
            HotKeys.clear(number)
            if choosing == nil { clashes[id] = nil }
            return
        }
        let took = HotKeys.set(number, next.code, next.with, released: released, action)
        note(number, id, next, took)
    }
    private func note(_ number: UInt32, _ id: String, _ keys: Keys, _ took: Bool = true) {
        let words = !took ? "Another app has taken \(keys.shown), so it does nothing here." : id != "emoji" && Self.apples.contains { $0.same(keys) } ? "macOS uses \(keys.shown) too. Pick another here, or turn off Apple's in System Settings > Keyboard > Keyboard Shortcuts." : others.first { $0.keys.contains { $0.same(keys) } }.map { "\($0.app) uses \(keys.shown) too." } ?? (HotKeys.isShared(number, keys.code, keys.with) ? "Another app uses \(keys.shown) too." : nil)
        guard clashes[id] != words else { return }
        clashes[id] = words
        // Said once for each shortcut, ever. After that it's only in Settings.
        var told = Prefs.store.stringArray(forKey: "clashesTold") ?? []
        guard let words, !told.contains(id + keys.text) else { return }
        told.append(id + keys.text)
        Prefs.store.set(told, forKey: "clashesTold")
        say(words, id)
    }
    var say: (String, String) -> Void = { _, _ in }

    /// Another app may have come along since.
    func lookAgain() {
        let apps = NSWorkspace.shared.runningApplications.compactMap { app in app.processIdentifier == getpid() || app.bundleIdentifier?.hasPrefix("com.apple.") != false ? nil : (app.bundleIdentifier!, app.localizedName ?? "Another app") }
        let home = Files.home
        Task {
            others = await Task.detached {
                apps.compactMap { id, name in
                    let kept = NSDictionary(contentsOf: home.appendingPathComponent("Library/Preferences/\(id).plist")).map { keysKept(in: $0) } ?? []
                    return kept.isEmpty ? nil : (name, kept)
                }
            }.value
            for (number, one) in held { note(number, one.id, one.keys) }
        }
    }
    /// macOS only gives away a shortcut that an app keeps all to itself. For the rest, this is what the open apps wrote down in their own settings.
    // shortcut: knows the two usual ways to write one down, add an app's own way when someone runs into it
    private var others: [(app: String, keys: [Keys])] = []

    /// nil when it's free now, or the name of what has it.
    func set(_ id: String, _ keys: Keys) -> String? {
        if let other = Self.all.first(where: { $0.id != id && Self.keys($0.id).same(keys) }) { return "\(keys.shown) is already \(other.name)" }
        chosen[id] = Self.all.first { $0.id == id }?.keys == keys ? nil : keys
        save()
        return nil
    }
    func reset(_ id: String) -> String? { set(id, Self.all.first { $0.id == id }!.keys) }
    /// Where in Settings it's found.
    static func page(_ id: String) -> SettingsPage {
        switch id {
        case "notch": .notch
        case "talk", "memo", "captions": .voice
        case "mic", "sticky": .tools
        default: Snap(rawValue: id) != nil || id == "park" ? .windows : .panels
        }
    }
    private func save() { Prefs.store.set(chosen.mapValues(\.text), forKey: "shortcuts"); changed() }

    /// The ones that are on in System Settings, read again after a few seconds.
    private static var apples: [Keys] {
        if Date().timeIntervalSince(read) < 5 { return lastRead }
        read = Date()
        var found: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&found) == noErr, let all = found?.takeRetainedValue() as? [[String: Any]] else { lastRead = []; return [] }
        let which = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as Any, kTISPropertyInputSourceIsSelectCapable as String: true] as CFDictionary
        let layouts = TISCreateInputSourceList(which, false).map { CFArrayGetCount($0.takeRetainedValue()) } ?? 1
        lastRead = all.compactMap { one in
            guard one[kHISymbolicHotKeyEnabled] as? Bool == true, let code = one[kHISymbolicHotKeyCode] as? Int, let with = one[kHISymbolicHotKeyModifiers] as? Int else { return nil }
            // Control Space and Control Option Space switch the keyboard's language, which does nothing with only one.
            return code == kVK_Space && layouts < 2 && with & (controlKey | cmdKey) == controlKey ? nil : Keys(code, with, "?")
        }
        return lastRead
    }
    private static var read = Date.distantPast, lastRead: [Keys] = []
}

/// A shortcut you can press to change. Escape keeps the old one, and Delete goes back to the first one.
struct KeyField: View {
    let id: String
    @ObservedObject private var all = Shortcuts.shared
    @State private var problem: String?
    var body: some View {
        let choosing = all.choosing == id
        VStack(alignment: .trailing, spacing: 2) {
            Button { problem = nil; all.choosing = choosing ? nil : id } label: {
                Text(choosing ? "Press the new keys" : Shortcuts.keys(id).shown).monospacedDigit().foregroundStyle(choosing ? warm : problem != nil || all.clashes[id] != nil ? Color.orange : .secondary)
                    .padding(.horizontal, 9).frame(height: 24).background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(choosing ? 0.14 : 0.07))).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Click, then press the new shortcut. Delete brings back the first one.")
            .accessibilityLabel("Shortcut for \(Shortcuts.all.first { $0.id == id }?.name ?? id)").accessibilityValue(Shortcuts.keys(id).words)
            .background { if choosing { KeyEar { hear($0) } } }
            if let problem { Text(problem).font(.system(size: 11)).foregroundStyle(.orange) }
        }
    }
    private func hear(_ event: NSEvent?) {
        defer { if all.choosing == id { all.choosing = nil } }
        guard let event, event.keyCode != kVK_Escape else { return }
        if [kVK_Delete, kVK_ForwardDelete].contains(Int(event.keyCode)), event.modifierFlags.intersection([.control, .option, .command, .shift]).isEmpty { return problem = all.reset(id) }
        let keys = Keys(event)
        problem = keys.works ? all.set(id, keys) : "Hold Control, Option or Command with it"
    }
}

private extension Keys {
    init(_ event: NSEvent) {
        let flags = event.modifierFlags, code = Int(event.keyCode)
        let named = [kVK_Space: "Space", kVK_Return: "↩", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Tab: "⇥", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
                     kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15"]
        let held: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        let with = held.reduce(0) { flags.contains($1.0) ? $0 | $1.1 : $0 }
        self.init(code, with, named[code] ?? event.characters(byApplyingModifiers: [])?.uppercased() ?? "\(code)")
    }
}

/// Hears the next key, whatever it is, and nil when you go somewhere else instead.
private struct KeyEar: NSViewRepresentable {
    let heard: (NSEvent?) -> Void
    final class Ear: NSView {
        var heard: ((NSEvent?) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() {
            guard let window else { return tell(nil) }
            DispatchQueue.main.async { [weak self] in window.makeKey(); window.makeFirstResponder(self) }
        }
        override func keyDown(with event: NSEvent) { tell(event) }
        override func performKeyEquivalent(with event: NSEvent) -> Bool { guard event.type == .keyDown, heard != nil else { return false }; tell(event); return true }
        override func resignFirstResponder() -> Bool { tell(nil); return true }
        private func tell(_ event: NSEvent?) { let last = heard; heard = nil; if let last { DispatchQueue.main.async { last(event) } } }
    }
    func makeNSView(context: Context) -> Ear { let ear = Ear(); ear.heard = heard; return ear }
    func updateNSView(_ ear: Ear, context: Context) {}
}

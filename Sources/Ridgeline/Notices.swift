import RidgelineCore
import SwiftUI

/// Notifications from every app: one line under the notch when they come in, and a list of them all.
@MainActor final class Notices: ObservableObject {
    @Published private(set) var all: [Library.Notice] = []
    @Published private(set) var allowed = true
    var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }, reply: (Library.Message) -> Void = { _ in }
    private var saved: Date?, last: Int?, reading = false

    /// Cheap: nothing is read until macOS writes a new one.
    func tick() {
        guard Prefs.on("notices"), !reading else { return }
        let next = ["", "-wal"].compactMap { (try? FileManager.default.attributesOfItem(atPath: Library.notices.path + $0))?[.modificationDate] as? Date }.max()
        guard next != saved || last == nil else { return }
        (saved, reading) = (next, true)
        let after = last ?? 0
        Task {
            let (found, focused) = await Task.detached { (Library.readNotices(after: after), Library.focused) }.value
            reading = false
            allowed = next != nil && (!found.isEmpty || Library.allowed)
            let first = last == nil
            last = max(found.first?.id ?? 0, after)
            let kept = found.filter { $0.date > Date(timeIntervalSinceReferenceDate: Prefs.number("noticesCleared")) && $0.app != Bundle.main.bundleIdentifier?.lowercased() }
            guard !kept.isEmpty else { return }
            all = Array((kept + all).prefix(80))
            if !first, !focused, Prefs.on("noticeLine"), Prefs.number("quietUntil") < Date().timeIntervalSinceReferenceDate, let new = kept.first {
                let words = [new.title, new.words].filter { !$0.isEmpty }.joined(separator: "  ")
                if new.app.lowercased() == "com.apple.mobilesms", let text = await Task.detached(operation: { Library.readMessages(limit: 8).first { !$0.mine && !$0.guid.isEmpty && new.words.contains($0.words.prefix(24)) } }).value { say(words, "Reply") { [weak self] in self?.reply(text) } }
                else { say(words, "Open") { openID(new.app) } }
            }
        }
    }
    /// What was cleared since the list opened, to bring back.
    private var gone: [(items: [Library.Notice], before: Double)] = []
    var canUndo: Bool { !gone.isEmpty }
    func forget() { if canUndo { gone = []; objectWillChange.send() } }
    func clear(_ some: [Library.Notice]) {
        gone.append((some, Prefs.number("noticesCleared")))
        all.removeAll { some.contains($0) }
        if all.isEmpty { Prefs.store.set(Date().timeIntervalSinceReferenceDate, forKey: "noticesCleared") }
    }
    func undo() {
        guard let last = gone.popLast() else { return }
        Prefs.store.set(last.before, forKey: "noticesCleared")
        all = (all + last.items).sorted { $0.date > $1.date }
    }
    func from(_ app: String) -> [Library.Notice] { all.filter { $0.app.caseInsensitiveCompare(app) == .orderedSame } }
}

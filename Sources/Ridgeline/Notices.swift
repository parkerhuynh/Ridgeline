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
            if !first, !focused, Prefs.on("noticeLine"), let new = kept.first {
                let words = [new.title, new.words].filter { !$0.isEmpty }.joined(separator: "  ")
                if new.app.lowercased() == "com.apple.mobilesms", let text = await Task.detached(operation: { Library.readMessages(limit: 8).first { !$0.mine && !$0.guid.isEmpty && new.words.contains($0.words.prefix(24)) } }).value { say(words, "Reply") { [weak self] in self?.reply(text) } }
                else { say(words, "Open") { openID(new.app) } }
            }
        }
    }
    func clear(_ one: Library.Notice? = nil) {
        all.removeAll { one == nil || $0 == one }
        if one == nil { Prefs.store.set(Date().timeIntervalSinceReferenceDate, forKey: "noticesCleared") }
    }
    func from(_ app: String) -> [Library.Notice] { all.filter { $0.app.caseInsensitiveCompare(app) == .orderedSame } }
}

struct NoticesView: View {
    @ObservedObject var notices: Notices
    @ObservedObject var model: Model
    let close: () -> Void
    private var groups: [(name: String, items: [Library.Notice])] {
        let recent = notices.all.filter { $0.date > Date().addingTimeInterval(-900) }, today = notices.all.filter { !recent.contains($0) && Calendar.current.isDateInToday($0.date) }
        return [("Now", recent), ("Earlier today", today), ("Before", notices.all.filter { !recent.contains($0) && !today.contains($0) })].filter { !$0.items.isEmpty }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date().formatted(.dateTime.weekday(.wide))).font(.system(size: 44, weight: .ultraLight))
                    Text("\(Date().formatted(.dateTime.month(.wide).day())), \(notices.all.isEmpty ? "nothing" : "\(notices.all.count)") to see").foregroundStyle(quiet)
                }
                Spacer()
                if !notices.all.isEmpty { Button("Clear all") { withAnimation { notices.clear() } }.foregroundStyle(warm) }
            }
            if !notices.allowed || !Prefs.on("notices") {
                VStack(alignment: .leading, spacing: 12) {
                    Text(Prefs.on("notices") ? "macOS keeps notifications private until you turn on Full Disk Access for Ridgeline. They never leave this Mac." : "Notifications are off in Ridgeline's settings.").foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true)
                    if Prefs.on("notices") { Button("Open System Settings") { Library.askForIt(); close() }.buttonStyle(Pill(fill: warm, ink: Color(nsColor: NSColor(hex: "#14181f")))) }
                }
            }
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(groups, id: \.name) { group in
                        Text(group.name).foregroundStyle(quiet)
                        ForEach(group.items) { item in
                            Button { close(); openID(item.app); notices.clear(item) } label: {
                                HStack(alignment: .top, spacing: 14) {
                                    if let icon = appIcon(item.app) { Image(nsImage: icon).resizable().frame(width: 28, height: 28) } else { Image(systemName: "bell").frame(width: 28, height: 28) }
                                    VStack(alignment: .leading, spacing: 2) { Text(item.title.isEmpty ? item.words : item.title).fontWeight(.semibold).lineLimit(1); if !item.title.isEmpty { Text(item.words).foregroundStyle(quiet).lineLimit(2).multilineTextAlignment(.leading) } }
                                    Spacer(minLength: 8)
                                    Text(item.date.formatted(date: Calendar.current.isDateInToday(item.date) ? .omitted : .abbreviated, time: Calendar.current.isDateInToday(item.date) ? .shortened : .omitted)).foregroundStyle(quiet).monospacedDigit()
                                }
                                .contentShape(Rectangle())
                            }
                            .contextMenu { Button("Clear") { notices.clear(item) } }
                        }
                    }
                    DayView(model: model).padding(.top, groups.isEmpty ? 0 : 14)
                }
            }
        }
        .frame(width: 400).frame(maxHeight: .infinity, alignment: .top).padding(EdgeInsets(top: 34, leading: 20, bottom: 40, trailing: 34))
    }
}

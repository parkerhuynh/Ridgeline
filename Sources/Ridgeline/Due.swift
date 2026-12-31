import EventKit
import RidgelineCore
import SwiftUI

/// What's due, from your calendar and your Gmail, with reminders that drop down from the notch.
@MainActor final class Due: ObservableObject {
    static let shared = Due()
    /// Set just before the settings open, so they go straight to the Gmail line.
    static var connecting = false
    @Published private(set) var items: [DueItem] = []
    @Published private(set) var address = Prefs.text("dueAddress")
    @Published private(set) var status: String?
    @Published private(set) var busy = false
    @Published private(set) var lastDone: DueItem?
    // Here because the command line tools cannot build @State.
    @Published var typedAddress = ""
    @Published var typedPassword = ""
    var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }, open: () -> Void = {}, connect: () -> Void = {}

    /// Kept between launches: how far the mail has been read, what it held, and what was checked off or already said.
    private struct Kept: Codable { var era = 0, uid = 0, mail: [DueItem] = [], done: [String: Date] = [:], told: [String: Date] = [:] }
    private var kept: Kept { didSet { Prefs.store.set(try? JSONEncoder().encode(kept), forKey: "dueKept") } }
    private var gathered = Date.distantPast, mailed = Date.distantPast, refused = false
    private static let test = CommandLine.arguments.firstIndex(of: "--mail").flatMap { UInt16(CommandLine.arguments[$0 + 1]) }

    private init() {
        kept = Prefs.store.data(forKey: "dueKept").flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
        if Self.test != nil { address = "someone@gmail.com" }
    }

    /// Cheap: the calendar is looked at once a minute and the mail four times an hour.
    func tick() {
        guard Prefs.on("due"), Date().timeIntervalSince(gathered) > 60 else { return }
        gather()
        if !address.isEmpty, !refused, Date().timeIntervalSince(mailed) > 900 { Task { await readMail() } }
        remind()
    }

    // MARK: Gathering

    /// Calendars you said hold nothing but deadlines, such as a class's.
    static var calendars: [EKCalendar] { EKEventStore.authorizationStatus(for: .event) == .fullAccess ? Model.calendar.calendars(for: .event) : [] }

    func gather() {
        gathered = Date()
        var found: [DueItem] = []
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            let whole = AppList.ids("dueCalendars"), start = Calendar.current.startOfDay(for: Date())
            for event in Model.calendar.events(matching: Model.calendar.predicateForEvents(withStart: start, end: start.addingTimeInterval(30 * 86400), calendars: nil)) {
                guard let title = event.title, let date = event.startDate, date >= start, let from = event.calendar, whole.contains(from.calendarIdentifier) || isDue(title) else { continue }
                found.append(DueItem(id: "\(title)|\(Int(date.timeIntervalSinceReferenceDate))", title: title, date: date, timed: !event.isAllDay, from: from.title, link: event.url.flatMap { ["https", "http"].contains($0.scheme) ? $0 : nil })) // an invite can carry any kind of link
            }
        }
        let now = Date(), next = merged(found, kept.mail).filter { kept.done[$0.id] == nil && $0.ends() > now && $0.date < now.addingTimeInterval(30 * 86400) }
        if next != items { items = next }
    }

    private func readMail(_ password: String? = nil) async {
        guard !busy, let password = password ?? (Self.test == nil ? Gmail.password() : "test") else { return }
        busy = true
        defer { busy = false }
        mailed = Date()
        do {
            let new = try await Gmail.look(address: address, password: password, after: kept.uid == 0 ? nil : (kept.era, kept.uid), test: Self.test)
            guard !address.isEmpty else { return } // disconnected meanwhile
            let whose = address.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            let found = await Task.detached { new.letters.flatMap { letter in
                deadlines(subject: letter.subject, body: letter.words, sent: letter.sent).map {
                    DueItem(id: "\(letter.id)|\(Int($0.date.timeIntervalSinceReferenceDate))", title: $0.title, date: $0.date, timed: $0.timed, from: letter.from, link: URL(string: "https://mail.google.com/mail/?authuser=\(whose)#all/\(letter.id)"))
                }
            } }.value
            var next = kept
            next.mail = next.mail.filter { one in one.ends() > Date() && !found.contains { $0.id == one.id } } + found.filter { $0.ends() > Date() }
            (next.era, next.uid) = (new.era, new.uid)
            let old = Date().addingTimeInterval(-60 * 86400)
            (next.done, next.told) = (next.done.filter { $0.value > old }, next.told.filter { $0.value > old })
            kept = next
            (status, refused) = (nil, false)
            gather()
            remind()
        } catch {
            let problem = error as? Gmail.Problem ?? .unreachable
            if case .refused = problem { refused = true } // asking again and again could lock the account
            status = problem.words
        }
    }

    // MARK: Connecting

    /// Keeps the app password only once Google has taken it.
    func signIn() async {
        let mail = typedAddress.trimmingCharacters(in: .whitespaces), password = typedPassword.filter { !$0.isWhitespace }
        guard !busy, mail.contains("@"), !password.isEmpty else { return status = "Type your Gmail address and the app password." }
        status = "Checking…"
        address = mail
        await readMail(password)
        guard status == nil else { return address = "" }
        guard Gmail.keep(password) else { address = ""; return status = "macOS did not let Ridgeline save the password." }
        Prefs.store.set(mail, forKey: "dueAddress")
        (typedAddress, typedPassword) = ("", "")
    }
    func signOut() {
        Gmail.keep(nil)
        Prefs.store.removeObject(forKey: "dueAddress")
        (address, status, refused, mailed) = ("", nil, false, .distantPast)
        kept = Kept(done: kept.done, told: kept.told)
        gather()
    }

    // MARK: Checking off

    func finish(_ one: DueItem) { kept.done[one.id] = Date(); lastDone = one; gather() }
    func undo() { if let lastDone { kept.done[lastDone.id] = nil }; lastDone = nil; gather() }

    // MARK: Reminding

    private func remind() {
        let now = Date()
        let ready = items.compactMap { item -> (item: DueItem, key: String)? in
            guard let which = nudge(item, now: now), Prefs.on(which == .before ? "dueBefore" : "dueLast"), kept.told["\(item.id) \(which.rawValue)"] == nil else { return nil }
            return (item, "\(item.id) \(which.rawValue)")
        }
        guard let first = ready.first?.item, Away.idleSeconds < 120 || Self.test != nil, !Library.focused else { return } // it waits until you're there to see it
        for one in ready { kept.told[one.key] = now }
        let title = first.title.count > 34 ? first.title.prefix(33) + "…" : Substring(first.title)
        say(ready.count == 1 ? "\(title), due \(Self.when(first).lowercasedFirst)" : "\(ready.count) things are due soon", "Show") { [weak self] in self?.open() }
    }

    static func when(_ item: DueItem) -> String {
        let calendar = Calendar.current, days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: item.date)).day ?? 0
        let day = days == 0 ? "Today" : days == 1 ? "Tomorrow" : days < 7 ? item.date.formatted(.dateTime.weekday(.wide)) : item.date.formatted(.dateTime.month(.abbreviated).day())
        return item.timed ? "\(day), \(item.date.formatted(date: .omitted, time: .shortened))" : day
    }
}

private extension String {
    var lowercasedFirst: String { hasPrefix("Today") || hasPrefix("Tomorrow") ? prefix(1).lowercased() + dropFirst() : self }
}

struct DuePanel: View {
    @ObservedObject var due: Due
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(due.items.isEmpty ? "Nothing due" : "Due").font(.system(size: 17, weight: .semibold))
                Spacer()
                if due.lastDone != nil { Button("Undo") { withAnimation { due.undo() } }.foregroundStyle(tint) }
                if due.address.isEmpty { Button("Add Gmail") { due.connect() }.foregroundStyle(tint) }
            }
            if let status = due.status, !due.address.isEmpty { Text(status).foregroundStyle(quiet) }
            if due.items.isEmpty { Text("Deadlines from your calendar\(due.address.isEmpty ? "" : " and email") show up here.").foregroundStyle(quiet) }
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(due.items) { item in
                        HStack(spacing: 12) {
                            Button { withAnimation { due.finish(item) } } label: { Image(systemName: "circle").font(.system(size: 17, weight: .light)).foregroundStyle(tint).frame(width: 30, height: 40).contentShape(Rectangle()) }
                                .help("Done").accessibilityLabel("Mark \(item.title) as done")
                            Button { if let link = item.link { NSWorkspace.shared.open(link) } else { openID("com.apple.iCal") } } label: {
                                HStack(spacing: 14) {
                                    VStack(alignment: .leading, spacing: 1) { Text(item.title).fontWeight(.medium).lineLimit(1); Text(item.from).font(.system(size: 11)).foregroundStyle(quiet).lineLimit(1) }
                                    Spacer(minLength: 0)
                                    Text(Due.when(item)).foregroundStyle(Calendar.current.isDateInToday(item.date) ? tint : quiet).monospacedDigit().fixedSize()
                                }
                                .contentShape(Rectangle())
                            }
                        }
                        .frame(height: 44)
                    }
                }
            }
        }
        .onAppear { due.gather() }
    }
}

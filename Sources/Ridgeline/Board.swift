import RidgelineCore
import SwiftUI

/// Your apps at a glance, over whatever you're doing.
struct BoardView: View {
    enum Card: String, CaseIterable { case podium = "Podium", closet = "Closet", spotify = "Spotify", messages = "Messages", outlook = "Outlook", slack = "Slack", notes = "Notes", claude = "Claude", facetime = "FaceTime" }
    @ObservedObject var model: Model
    @ObservedObject var media: Media
    @ObservedObject var notices: Notices
    @ObservedObject var notch: Notch
    let close: () -> Void
    @State private var chats: [Library.Message] = []
    @State private var notes: [Library.Note] = []
    @State private var calls: [Library.Call] = []
    @State private var allowed = true
    private struct Row: Identifiable { let id = UUID(), name: String, words: String, time: String, run: () -> Void }

    var body: some View {
        let cards: [Card] = chosen(Prefs.text("boardCards"))
        let wide = min(350, ((NSScreen.main?.frame.width ?? 1440) - 240) / 3)
        VStack(alignment: .leading, spacing: 34) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(wide), spacing: 72, alignment: .topLeading), count: 3), alignment: .leading, spacing: 58) {
                ForEach(cards, id: \.self) { card in
                    VStack(alignment: .leading, spacing: 14) { head(card); inside(card) }.frame(width: wide, height: 170, alignment: .topLeading)
                }
            }
            if !allowed {
                HStack(spacing: 16) {
                    Text("Messages, Notes and calls stay private until you turn on Full Disk Access for Ridgeline.").foregroundStyle(quiet)
                    Button("Open System Settings") { close(); Library.askForIt() }.buttonStyle(Pill())
                }
            }
        }
        .frame(width: wide * 3 + 144, alignment: .leading)
        .task {
            let found = await Task.detached { (Library.chats(3), Library.readNotes(limit: 1), Library.readCalls(3), Library.allowed) }.value
            (chats, notes, calls, allowed) = found
        }
        .onAppear { media.dress() }
    }

    private static let ids: [Card: String] = [.outlook: "com.microsoft.Outlook", .slack: "com.tinyspeck.slackmacgap", .messages: "com.apple.MobileSMS", .notes: "com.apple.Notes", .facetime: "com.apple.FaceTime", .spotify: "com.spotify.client"]

    private func head(_ card: Card) -> some View {
        Button { close(); if let id = Self.ids[card] { openID(id) } else { openApp(card.rawValue) } } label: {
            HStack(spacing: 10) {
                if let icon = Self.ids[card].flatMap(appIcon) { Image(nsImage: icon).resizable().frame(width: 22, height: 22) } else { AppPicture(name: card.rawValue, size: 22) }
                Text(card.rawValue).fontWeight(.medium)
                Spacer()
                Text(aside(card)).foregroundStyle(quiet)
            }
            .contentShape(Rectangle())
        }
        .accessibilityHint("Opens \(card.rawValue)")
    }
    private func aside(_ card: Card) -> String {
        switch card {
        case .closet: feels ?? ""
        case .messages: { let new = chats.filter(\.unread).count; return new > 0 ? "\(new) new" : "" }()
        case .outlook, .slack: { let new = notices.from(Self.ids[card]!).count; return new > 0 ? "\(new) new" : "" }()
        default: ""
        }
    }
    private var feels: String? {
        guard let low = model.weather?.lows.first, let high = model.weather?.highs.first else { return nil }
        let shown = [low, high].map { Int((model.celsius ? ($0 - 32) / 1.8 : $0).rounded()) }
        return "Feels like \(shown[0])° to \(shown[1])°"
    }

    private func big(_ words: String) -> some View { Text(words).font(.system(size: 25, weight: .light)).lineLimit(2).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder private func inside(_ card: Card) -> some View {
        switch card {
        case .podium:
            if let p = model.podium {
                big(p.tasks.first ?? "Nothing left today")
                HStack(alignment: .bottom, spacing: 26) {
                    let most = max(p.week.max() ?? 1, 1), today = (Calendar.current.component(.weekday, from: Date()) + 5) % 7
                    ForEach(0..<7, id: \.self) { day in
                        VStack(spacing: 7) {
                            Capsule().fill(day == today ? warm : bright.opacity(0.6)).frame(width: 3, height: max(3, 46 * p.week[day] / most))
                            Text(["M", "T", "W", "T", "F", "S", "S"][day]).font(.system(size: 11)).foregroundStyle(quiet)
                        }
                        .frame(height: 70, alignment: .bottom)
                    }
                }
                .accessibilityElement().accessibilityLabel("\(p.hours.formatted(.number.precision(.fractionLength(0...1)))) debate hours this week")
            } else { empty("Open Podium to start") }
        case .closet:
            if let outfit = model.outfit {
                HStack(spacing: 14) {
                    ForEach(outfit.pieces.prefix(4), id: \.photo) { piece in
                        if let image = NSImage(contentsOf: Model.closetPhotos.appendingPathComponent(piece.photo)) { Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 70, maxHeight: 84) }
                    }
                }
                Text(outfit.pieces.map(\.name).joined(separator: ", ")).foregroundStyle(quiet).lineLimit(1)
            } else { empty("Add clothes for an outfit") }
        case .spotify:
            if let track = media.track {
                HStack {
                    VStack(alignment: .leading, spacing: 3) { big(track.title).lineLimit(1); Text(track.artist).foregroundStyle(quiet).lineLimit(1) }
                    Spacer(minLength: 12)
                    Button { media.press(.playPause) } label: { Image(systemName: track.playing ? "pause.fill" : "play.fill").frame(width: 44, height: 44).background(Circle().fill(.white.opacity(0.14))) }.accessibilityLabel(track.playing ? "Pause" : "Play")
                }
                if track.length > 0 {
                    TimelineView(.periodic(from: .now, by: 1)) { time in
                        VStack(spacing: 7) { Fill(part: media.played(time.date) / track.length, tint: warm); HStack { Text(clockText(media.played(time.date))); Spacer(); Text(clockText(track.length)) }.font(.system(size: 12)).monospacedDigit().foregroundStyle(quiet) }
                    }
                }
            } else { empty("Nothing is playing") }
        case .messages: list(chats.map { chat in Row(name: chat.who, words: (chat.mine ? "You: " : "") + chat.words, time: ago(chat.date)) { Library.open(chat) } }, "Nothing new")
        case .outlook, .slack:
            list(notices.from(Self.ids[card]!).prefix(3).map { note in Row(name: note.title, words: note.words, time: ago(note.date)) { openID(note.app) } }, Self.ids[card].flatMap(appIcon) == nil ? "Not on this Mac" : "Nothing new")
        case .notes:
            if let note = notes.first { Button { close(); Library.open(note) } label: { VStack(alignment: .leading, spacing: 8) { big(note.title); if !note.words.isEmpty { Text(note.words).lineLimit(2) }; Text("Edited \(ago(note.date))").foregroundStyle(quiet) }.contentShape(Rectangle()) } }
            else { empty("Your newest note shows up here") }
        case .claude:
            if let limits = notch.limits {
                ForEach([("This session", limits.session), ("This week", limits.week)].filter { $0.1 != nil }, id: \.0) { name, window in
                    VStack(spacing: 7) { HStack { Text(name); Spacer(); Text("\(Int(window!.used(at: Date()).rounded()))% used").foregroundStyle(quiet).monospacedDigit() }; Fill(part: window!.used(at: Date()) / 100, tint: warm) }
                }
            }
            Button("Ask something…") { close(); NSWorkspace.shared.open(URL(string: AppPicture.url("Claude") == nil ? "https://claude.ai/new" : "claude://claude.ai/new")!) }.foregroundStyle(warm)
        case .facetime:
            if let next = model.coming.first(where: { $0.link != nil }) {
                big(next.title)
                Text(next.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(quiet)
                Button("Join") { close(); NSWorkspace.shared.open(next.link!) }.buttonStyle(Pill(fill: warm, ink: Color(nsColor: NSColor(hex: "#14181f"))))
            } else {
                list(calls.map { call in Row(name: call.who, words: call.missed ? "Missed" : "", time: ago(call.date)) { if let link = URL(string: "facetime://" + (call.address.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")) { NSWorkspace.shared.open(link) } } }, "No calls yet")
            }
        }
    }
    private func empty(_ words: String) -> some View { Text(words).foregroundStyle(quiet) }

    @ViewBuilder private func list(_ rows: [Row], _ none: String) -> some View {
        if rows.isEmpty { empty(none) }
        ForEach(rows) { row in
            Button { close(); row.run() } label: {
                HStack(spacing: 10) {
                    Text(row.name).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
                    Text(row.words.replacingOccurrences(of: "\n", with: " ")).foregroundStyle(quiet).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(row.time).foregroundStyle(quiet).fixedSize()
                }
                .contentShape(Rectangle())
            }
        }
    }
}

/// What matters most, along the bottom of the lock screen clock.
struct AwayView: View {
    @ObservedObject var model: Model
    @ObservedObject var media: Media
    @ObservedObject var notices: Notices
    var body: some View {
        let next = Prefs.on("lockNext") && !model.coming.isEmpty, hours = Prefs.on("lockHours") && (model.podium?.goal ?? 0) > 0, weather = Prefs.on("lockWeather") && model.weather?.highs.isEmpty == false
        VStack(spacing: 46) {
            HStack(spacing: 34) {
                if Prefs.on("lockNext"), let next = model.coming.first {
                    TimelineView(.periodic(from: .now, by: 20)) { time in
                        let minutes = max(Int(next.date.timeIntervalSince(time.date) / 60), 0)
                        part(Text(minutes < 100 ? "\(minutes)" : next.date.formatted(date: .omitted, time: .shortened)).font(.system(size: minutes < 100 ? 46 : 26, weight: .ultraLight)), next.title, minutes < 100 ? "min until it starts" + (next.place.map { ", \($0)" } ?? "") : next.place ?? "Your next event")
                    }
                }
                if Prefs.on("lockHours"), let p = model.podium, p.goal > 0 { if next { divider }; part(ring(p.hours / p.goal, p.hours.formatted(.number.precision(.fractionLength(0...1))), warm), "Debate hours", "of \(p.goal.formatted()) this week") }
                if Prefs.on("lockWeather"), let high = model.weather?.highs.first {
                    if next || hours { divider }
                    part(Text("\(Int((model.celsius ? (high - 32) / 1.8 : high).rounded()))°").font(.system(size: 46, weight: .ultraLight)), model.outfit?.pieces.first?.name ?? "Feels like", model.outfit.map { $0.tomorrow ? "Tomorrow's outfit" : "Today's outfit" } ?? "at the warmest today")
                }
                if Prefs.on("lockBattery"), let now = Battery.now {
                    if next || hours || weather { divider }
                    part(ring(Double(now.percent) / 100, "\(now.percent)", Color(nsColor: NSColor(hex: now.percent > 20 ? "#7fd6ae" : "#ff9a62"))), "Battery", now.plugged ? (now.percent >= 100 ? "Full" : "Charging") : Battery.minutesLeft.map { $0 >= 90 ? "About \(Int((Double($0) / 60).rounded())) hours left" : "About \($0) minutes left" } ?? "On battery")
                }
            }
            HStack(spacing: 14) {
                let new = notices.from("com.apple.MobileSMS").count
                if Prefs.on("lockNews"), new > 0 { Label("\(new) \(new == 1 ? "message" : "messages")", systemImage: "message") }
                if Prefs.on("lockNews"), let track = media.track { Label(track.artist.isEmpty ? track.title : "\(track.title), \(track.artist)", systemImage: track.playing ? "waveform" : "pause.circle").lineLimit(1) }
            }
            .foregroundStyle(quiet).frame(height: 20)
        }
        .font(.system(size: 15)).foregroundStyle(bright).shadow(color: .black.opacity(0.7), radius: 6).padding(.bottom, 84).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).environment(\.colorScheme, .dark)
    }
    private var divider: some View { Rectangle().fill(bright.opacity(0.28)).frame(width: 1, height: 52) }
    private func part<V: View>(_ sign: V, _ name: String, _ note: String) -> some View {
        HStack(spacing: 16) { sign; VStack(alignment: .leading, spacing: 3) { Text(name).fontWeight(.semibold); Text(note).foregroundStyle(quiet) }.lineLimit(1) }.frame(maxWidth: 270).fixedSize(horizontal: true, vertical: false)
    }
    private func ring(_ part: Double, _ words: String, _ tint: Color) -> some View {
        Text(words).font(.system(size: 17, weight: .medium)).monospacedDigit().frame(width: 54, height: 54).overlay { Circle().stroke(bright.opacity(0.22), lineWidth: 2.5); Circle().trim(from: 0, to: min(max(part, 0.001), 1)).stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90)) }
    }
}

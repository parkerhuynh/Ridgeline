import RidgelineCore
import SwiftUI

/// One thing you can change about a widget.
struct TileOption {
    enum Field { case toggle, choice([String]), count(ClosedRange<Int>), part(ClosedRange<Double>), line(String), text(String), date, color, app, files, photo, site }
    let key: String, name: String, field: Field, start: String
    var note = "", only: (key: String, value: String)? // only: shown while another option says this
    static func toggle(_ key: String, _ name: String, _ on: Bool = true) -> TileOption { TileOption(key: key, name: name, field: .toggle, start: on ? "on" : "off") }
    static func choice(_ key: String, _ name: String, _ all: [String]) -> TileOption { TileOption(key: key, name: name, field: .choice(all), start: all[0]) }
    static func count(_ key: String, _ name: String, _ range: ClosedRange<Int>, _ start: Int) -> TileOption { TileOption(key: key, name: name, field: .count(range), start: "\(start)") }
}

enum TileKind: String, CaseIterable {
    case time = "Time", date = "Date", month = "Month", next = "Next up", countdown = "Countdown", weather = "Weather"
    case podium = "Podium", closet = "Closet", music = "Music", voice = "Voice", messages = "Messages", news = "An app's news", notes = "Notes", calls = "Calls", claude = "Claude", scores = "Scores"
    case words = "Your words", list = "Checklist", photo = "Photo", apps = "Buttons", site = "Website"
    case battery = "Battery", mac = "This Mac"

    static let groups: [(name: String, kinds: [TileKind])] = [("Your own", [.words, .list, .photo, .apps, .site]), ("Time and weather", [.time, .date, .month, .next, .countdown, .weather]),
                                                              ("Your apps", [.podium, .closet, .music, .voice, .messages, .news, .notes, .calls, .claude, .scores]), ("Your Mac", [.battery, .mac])]
    var icon: String {
        switch self {
        case .time: "clock"; case .date: "calendar.day.timeline.left"; case .month: "calendar"; case .next: "arrow.right.circle"; case .countdown: "hourglass"; case .weather: "cloud.sun"
        case .podium: "chart.bar"; case .closet: "tshirt"; case .music: "music.note"; case .voice: "waveform"; case .messages: "message"; case .news: "app.badge"; case .notes: "note.text"; case .calls: "phone"; case .claude: "sparkle"; case .scores: "sportscourt"
        case .words: "textformat"; case .list: "checklist"; case .photo: "photo"; case .apps: "square.grid.2x2"; case .site: "globe"; case .battery: "battery.75percent"; case .mac: "cpu"
        }
    }
    var width: Double {
        switch self {
        case .time, .date, .weather, .countdown, .battery, .mac: 240
        case .closet, .site: 400
        case .photo: 260
        case .music, .voice, .messages, .news: 320
        default: 300
        }
    }

    var options: [TileOption] {
        switch self {
        case .time: [.init(key: "city", name: "City", field: .line("Here"), start: "", note: "Such as Tokyo. Empty is your own time."), .toggle("full", "24 hours", false), .toggle("seconds", "Seconds", false), .toggle("day", "The day under it")]
        case .date: [.choice("shape", "Shape", ["Weekday first", "Number first", "One line"])]
        case .month: [.toggle("dots", "Dot on days with something on"), .toggle("name", "Month's name")]
        case .next: [.count("count", "How many", 1...8, 3), .toggle("until", "Minutes until the first"), .toggle("place", "Places", false), .toggle("join", "Join button for calls")]
        case .countdown: [.init(key: "title", name: "To", field: .line("Summer break"), start: ""), .init(key: "date", name: "Day", field: .date, start: ""), .choice("unit", "Count in", ["Days", "Weeks", "Hours"])]
        case .weather: [.toggle("words", "In words"), .toggle("range", "Low and high"), .toggle("rain", "Rain on its way"), .toggle("sunset", "Sunset", false)]
        case .podium: [.toggle("tournament", "Days to your tournament"), .toggle("hours", "Debate hours"), .toggle("week", "Each day's hours", false), .toggle("tasks", "Today's tasks"), .count("count", "How many tasks", 1...10, 3)]
        case .closet: [.count("count", "How many pieces", 1...6, 5), .toggle("feels", "How it feels outside"), .toggle("another", "Another outfit button")]
        case .music: [.toggle("art", "Cover", false), .choice("line", "How far in", ["Wave", "Thin line", "Don't show"]), .toggle("keys", "Buttons"), .choice("idle", "When nothing plays", ["Voice wave", "Say so", "Disappear"])]
        case .voice: [.toggle("hint", "How to call it")]
        case .messages: [.count("count", "How many people", 1...10, 3), .toggle("unread", "Only unread", false), .toggle("words", "What they said"), .toggle("head", "Title")]
        case .news: [.init(key: "app", name: "App", field: .app, start: "com.tinyspeck.slackmacgap"), .count("count", "How many", 1...10, 3), .toggle("words", "What it says"), .toggle("head", "Title")]
        case .notes: [.count("count", "How many", 1...10, 1), .toggle("words", "First lines")]
        case .calls: [.count("count", "How many", 1...10, 3), .toggle("missed", "Only missed", false), .toggle("head", "Title")]
        case .claude: [.toggle("session", "This session"), .toggle("week", "This week"), .toggle("ask", "Ask button")]
        case .scores: [.count("count", "How many games", 1...12, 4)]
        case .words: [.init(key: "text", name: "Words", field: .text("Write anything"), start: ""), .choice("size", "Size of the words", ["Large", "Medium", "Small"])]
        case .list: [.init(key: "title", name: "Title", field: .line("None"), start: ""), .init(key: "text", name: "One on each line", field: .text("Things to do"), start: ""), .toggle("hide", "Hide what's done", false), .toggle("add", "Add button")]
        case .photo: [.init(key: "photo", name: "Photo", field: .photo, start: ""), .choice("shape", "Shape", ["Square", "Wide", "Tall", "Circle", "As it is"])]
        case .apps: [.init(key: "files", name: "Apps, folders and files", field: .files, start: ""), .choice("look", "Icons", ["Full color", "See-through"]), .toggle("names", "Names", false), .count("size", "Icon size", 24...96, 44)]
        case .site: [.init(key: "address", name: "Website", field: .line("nytimes.com"), start: ""), .init(key: "part", name: "Part of the page", field: .site, start: ""), .init(key: "tall", name: "Height", field: .part(0.2...2), start: "0.64"), .init(key: "zoom", name: "Zoom", field: .part(0.5...3), start: "1"),
                     .choice("every", "Stays up to date", ["Always", "Every 5 minutes", "Every 30 minutes", "Every hour"]), .toggle("usable", "Use it right on the desktop", false)]
        case .battery: [.choice("shape", "Shape", ["Number", "Ring", "Line"]), .toggle("left", "Time left")]
        case .mac: [.toggle("processor", "Processor"), .toggle("memory", "Memory"), .toggle("disk", "Free space")]
        }
    }
    /// Every widget has these.
    static let looks: [TileOption] = [
        .choice("back", "Behind it", ["Nothing", "Glass", "Dark", "Color"]), .init(key: "backColor", name: "Its color", field: .color, start: "#1d3148", only: ("back", "Color")), .init(key: "corner", name: "Round corners", field: .part(0...60), start: "24"),
        .init(key: "ink", name: "Text", field: .color, start: "#e6eaf0"), .init(key: "accent", name: "Highlights", field: .color, start: "#ffe3b8"),
        .choice("font", "Font", ["Clean", "Rounded", "Serif", "Mono"]), .choice("weight", "Big text", ["Thin", "Light", "Medium", "Bold"]), .choice("align", "Line up", ["Left", "Middle", "Right"]),
        .init(key: "fade", name: "Strength", field: .part(0.2...1), start: "1"), .toggle("focus", "Hide while Podium's timer runs"),
    ]
    static let starts: [TileKind: [String: String]] = Dictionary(uniqueKeysWithValues: allCases.map { kind in
        var all: [String: String] = [:]
        for one in looks + kind.options { all[one.key] = one.start }
        if kind == .closet { all["align"] = "Right" }
        if [.music, .voice, .apps].contains(kind) { all["align"] = "Middle" }
        return (kind, all)
    })
}

/// What a widget is set to, with its size already counted in.
@MainActor extension Tile {
    var sort: TileKind? { TileKind(rawValue: kind) }
    func text(_ key: String) -> String { more[key] ?? sort.flatMap { TileKind.starts[$0]?[key] } ?? "" }
    func on(_ key: String) -> Bool { text(key) == "on" }
    func number(_ key: String) -> Double { Double(text(key)) ?? 0 }
    func count(_ key: String) -> Int { Int(number(key)) }
    var ink: Color { Color(nsColor: NSColor(hex: text("ink"))) }
    var soft: Color { ink.opacity(0.76) }
    var accent: Color { text("accent") == "#ffe3b8" ? warm : Color(nsColor: NSColor(hex: text("accent"))) } // the usual one follows the evening sun
    var side: HorizontalAlignment { ["Middle": .center, "Right": .trailing][text("align")] ?? .leading }
    var lines: TextAlignment { ["Middle": .center, "Right": .trailing][text("align")] ?? .leading }
    func at(_ size: Double) -> CGFloat { size * scale }
    func font(_ size: Double, big: Bool = false) -> Font {
        let design: Font.Design = ["Rounded": .rounded, "Serif": .serif, "Mono": .monospaced][text("font")] ?? .default
        let weight: Font.Weight = big ? ["Light": .light, "Medium": .medium, "Bold": .bold][text("weight")] ?? .ultraLight : .regular
        return .system(size: size * scale, weight: weight, design: design)
    }
}

/// A widget with its background, its menu and, in the editor, its handles.
struct TileView: View {
    @ObservedObject var live: HomeScreen.Live
    let home: HomeScreen
    var body: some View {
        let tile = live.tile, plain = tile.text("back") == "Nothing", id = tile.id
        inside.font(tile.font(13)).foregroundStyle(tile.ink).multilineTextAlignment(tile.lines).tint(tile.accent)
            .frame(width: tile.width * tile.scale, alignment: Alignment(horizontal: tile.side, vertical: .center))
            .padding(plain ? 0 : tile.at(20))
            .background { back }
            .opacity(tile.number("fade"))
            .overlay { if live.editing { handles.padding(-HomeScreen.rim) } }
            .contentShape(Rectangle())
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { area in
                Color.clear.onAppear { say(area.size) }.onChange(of: area.size) { _, next in say(next) }
            })
            .contextMenu {
                Button("Change…") { home.edit(id) }
                Button("Make a Copy") { home.copy(id) }
                Button("Remove") { home.remove(id) }
                Divider()
                Button("Edit Widgets…") { home.edit(nil) }
            }
            .padding(HomeScreen.bleed).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Moving the panel has to wait until SwiftUI is done measuring.
    private func say(_ size: CGSize) { DispatchQueue.main.async { guard live.size != size else { return }; live.size = size; live.resized() } }

    @ViewBuilder private var back: some View {
        let tile = live.tile, shape = RoundedRectangle(cornerRadius: tile.number("corner") * tile.scale, style: .continuous)
        switch tile.text("back") {
        case "Glass": Frost().overlay(Color.black.opacity(0.12)).clipShape(shape)
        case "Dark": shape.fill(Color(nsColor: NSColor(hex: "#04080f")).opacity(0.72))
        case "Color": shape.fill(Color(nsColor: NSColor(hex: tile.text("backColor"))))
        default: Color.black.opacity(0.012) // enough for macOS to give it clicks between the letters
        }
    }

    private var handles: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).strokeBorder(live.picked ? warm : .white.opacity(0.35), style: StrokeStyle(lineWidth: live.picked ? 1.5 : 1, dash: live.picked ? [] : [5, 5]))
            Image(systemName: "minus").font(.system(size: 10, weight: .bold)).foregroundStyle(ink).frame(width: 20, height: 20).background(Circle().fill(.white)).position(x: 0, y: 0)
            GeometryReader { area in
                Capsule().fill(.white).frame(width: 5, height: 24).position(x: area.size.width, y: area.size.height / 2)
                Circle().fill(warm).frame(width: 14, height: 14).position(x: area.size.width, y: area.size.height)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 3).accessibilityHidden(true) // the editor has a control for each of these
    }

    @ViewBuilder private var inside: some View {
        let tile = live.tile, editing = live.editing
        switch tile.sort {
        case .time: TimeTile(tile: tile)
        case .date: DateTile(tile: tile)
        case .month: MonthTile(tile: tile, model: home.model)
        case .next: NextTile(tile: tile, model: home.model)
        case .countdown: CountdownTile(tile: tile)
        case .weather: WeatherTile(tile: tile, model: home.model)
        case .podium: PodiumTile(tile: tile, model: home.model)
        case .closet: ClosetTile(tile: tile, model: home.model)
        case .music: MusicTile(tile: tile, editing: editing, media: home.media, voice: home.voice)
        case .voice: VoiceTile(tile: tile, voice: home.voice)
        case .messages, .notes, .calls: LibraryTile(tile: tile, feed: home.feed)
        case .news: NewsTile(tile: tile, notices: home.notices)
        case .claude: ClaudeTile(tile: tile, notch: home.notch)
        case .scores: ScoresTile(tile: tile, scores: home.notch.scores)
        case .words: WordsTile(tile: tile)
        case .list: ListTile(tile: tile, home: home)
        case .photo: PhotoTile(tile: tile)
        case .apps: ButtonsTile(tile: tile)
        case .site: SiteTile(tile: tile)
        case .battery: BatteryTile(tile: tile, feed: home.feed)
        case .mac: MacTile(tile: tile, feed: home.feed)
        case nil: Text("This widget came from a newer Ridgeline").foregroundStyle(tile.soft)
        }
    }
}

// MARK: Time and weather

private struct TimeTile: View {
    let tile: Tile
    var body: some View {
        let city = tile.text("city"), there = zone(city)
        TimelineView(.periodic(from: Calendar.current.dateInterval(of: .minute, for: Date())?.start ?? .now, by: tile.on("seconds") ? 1 : 60)) { time in
            VStack(alignment: tile.side, spacing: tile.at(2)) {
                Text(words(time.date, there)).font(tile.font(64, big: true)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.3)
                if !city.isEmpty { Text(there == nil ? "No clock for \(city)" : city).foregroundStyle(tile.soft) }
                if tile.on("day") { Text(day(time.date, there)).foregroundStyle(tile.soft) }
            }
        }
    }
    private func words(_ now: Date, _ there: TimeZone?) -> String {
        let clock = DateFormatter()
        clock.timeZone = there ?? .current
        clock.setLocalizedDateFormatFromTemplate((tile.on("full") ? "HHmm" : "hmm") + (tile.on("seconds") ? "ss" : ""))
        return clock.string(from: now).trimmingCharacters(in: .letters.union(.whitespaces))
    }
    private func day(_ now: Date, _ there: TimeZone?) -> String {
        let day = DateFormatter()
        day.timeZone = there ?? .current
        day.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        return day.string(from: now)
    }
}

private struct DateTile: View {
    let tile: Tile
    var body: some View {
        TimelineView(.everyMinute) { time in
            let now = time.date
            Button { openID("com.apple.iCal") } label: {
                switch tile.text("shape") {
                case "Number first":
                    HStack(alignment: .center, spacing: tile.at(12)) {
                        Text(now.formatted(.dateTime.day())).font(tile.font(72, big: true)).monospacedDigit()
                        VStack(alignment: .leading) { Text(now.formatted(.dateTime.weekday(.wide))); Text(now.formatted(.dateTime.month(.wide))).foregroundStyle(tile.soft) }.font(tile.font(16))
                    }
                case "One line": Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(tile.font(20, big: true)).lineLimit(1).minimumScaleFactor(0.4)
                default: VStack(alignment: tile.side, spacing: tile.at(2)) { Text(now.formatted(.dateTime.weekday(.wide))).font(tile.font(44, big: true)).lineLimit(1).minimumScaleFactor(0.4); Text(now.formatted(.dateTime.month(.wide).day())).font(tile.font(16)).foregroundStyle(tile.soft) }
                }
            }
        }
    }
}

private struct MonthTile: View {
    let tile: Tile
    @ObservedObject var model: Model
    @State private var marked: Set<Int> = []
    var body: some View {
        TimelineView(.everyMinute) { time in
            let calendar = Calendar.current, first = calendar.firstWeekday - 1, today = calendar.component(.day, from: time.date)
            VStack(alignment: tile.side, spacing: tile.at(10)) {
                if tile.on("name") { Text(time.date.formatted(.dateTime.month(.wide))).font(tile.font(26, big: true)) }
                Grid(horizontalSpacing: 0, verticalSpacing: tile.at(3)) {
                    GridRow { ForEach(0..<7, id: \.self) { Text(calendar.veryShortWeekdaySymbols[(first + $0) % 7]).foregroundStyle(tile.soft).frame(maxWidth: .infinity) } }
                    ForEach(Array(monthGrid(time.date).enumerated()), id: \.offset) { _, week in
                        GridRow {
                            ForEach(0..<7, id: \.self) { at in
                                let day = at < week.count ? week[at] : nil
                                Text(day.map(String.init) ?? "").monospacedDigit().fontWeight(day == today ? .semibold : .regular).foregroundStyle(day == today ? RidgelineInk.on(tile) : (day ?? 0) < today ? tile.ink.opacity(0.5) : tile.ink)
                                    .frame(maxWidth: .infinity).frame(height: tile.at(27)).background { if day == today { Circle().fill(tile.accent) } }
                                    .overlay(alignment: .bottom) { if tile.on("dots"), day != today, let day, marked.contains(day) { Circle().fill(tile.accent).frame(width: tile.at(3.5), height: tile.at(3.5)) } }
                            }
                        }
                    }
                }
            }
            .task(id: "\(today) \(model.today.count)") { marked = model.days(in: time.date) }
        }
    }
}
/// Dark words on the highlight color, or light ones when it's dark itself.
@MainActor private enum RidgelineInk {
    static func on(_ tile: Tile) -> Color {
        let c = NSColor(hex: tile.text("accent"))
        return 0.3 * c.redComponent + 0.59 * c.greenComponent + 0.11 * c.blueComponent > 0.5 ? ink : .white
    }
}

private struct NextTile: View {
    let tile: Tile
    @ObservedObject var model: Model
    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { time in
            let coming = model.today.filter { $0.date > time.date }.prefix(tile.count("count"))
            VStack(alignment: tile.side, spacing: tile.at(12)) {
                if coming.isEmpty { Text("Nothing else today").foregroundStyle(tile.soft) }
                ForEach(Array(coming.enumerated()), id: \.offset) { at, item in
                    let minutes = Int((item.date.timeIntervalSince(time.date) / 60).rounded(.up))
                    HStack(spacing: tile.at(12)) {
                        if at == 0, tile.on("until"), minutes < 100 { Text("\(minutes)").font(tile.font(44, big: true)).monospacedDigit() }
                        VStack(alignment: tile.side, spacing: tile.at(2)) {
                            Text(item.title).fontWeight(.semibold).lineLimit(1)
                            Text((at == 0 && tile.on("until") && minutes < 100 ? "in minutes, at " : "") + item.date.formatted(date: .omitted, time: .shortened) + (tile.on("place") ? item.place.map { ", \($0)" } ?? "" : "")).foregroundStyle(tile.soft).lineLimit(1)
                        }
                        if tile.on("join"), let link = item.link { Button("Join") { NSWorkspace.shared.open(link) }.buttonStyle(Pill()) }
                    }
                }
            }
        }
    }
}

private struct CountdownTile: View {
    let tile: Tile
    var body: some View {
        TimelineView(.everyMinute) { time in
            if let date = CountdownDay.read(tile.text("date")) {
                let days = daysUntil(date, from: time.date), title = tile.text("title"), hours = Int((date.timeIntervalSince(time.date) / 3600).rounded(.up))
                let (count, unit): (Int, String) = switch tile.text("unit") { case "Weeks": (abs(days) / 7, "week"); case "Hours": (abs(hours), "hour"); default: (abs(days), "day") }
                VStack(alignment: tile.side, spacing: tile.at(2)) {
                    Text(days == 0 ? "Today" : "\(count)").font(tile.font(days == 0 ? 48 : 76, big: true)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
                    Text(days == 0 ? title : "\(count == 1 ? unit : unit + "s") \(days > 0 ? title.isEmpty ? "to go" : "to \(title)" : title.isEmpty ? "ago" : "since \(title)")").foregroundStyle(tile.soft)
                }
            } else { Text("Right-click and choose Change to pick a day").foregroundStyle(tile.soft) }
        }
    }
}

private struct WeatherTile: View {
    let tile: Tile
    @ObservedObject var model: Model
    var body: some View {
        if let weather = model.weather, let low = weather.lows.first, let high = weather.highs.first {
            let code = model.peek?.code ?? weather.code, night = Date() > weather.sunset || Date() < weather.sunrise
            VStack(alignment: tile.side, spacing: tile.at(4)) {
                HStack(spacing: tile.at(12)) {
                    Text(model.degrees(model.peek?.now ?? (low + high) / 2)).font(tile.font(64, big: true)).monospacedDigit()
                    Image(systemName: icon(code, night)).font(tile.font(26)).foregroundStyle(tile.accent).accessibilityHidden(true)
                }
                if tile.on("words") { Text(isSnow(code) ? "Snow" : rain(code).thunder ? "Thunderstorms" : rain(code).falling ? "Rain" : code == 0 ? "Clear" : "Some cloud") }
                if tile.on("range") { Text("Feels like \(model.degrees(low)) to \(model.degrees(high))").foregroundStyle(tile.soft) }
                if tile.on("rain"), let news = model.peek?.news() { Text(news.words).foregroundStyle(tile.accent) }
                if tile.on("sunset") { Text("Sunset \(weather.sunset.formatted(date: .omitted, time: .shortened))").foregroundStyle(tile.soft) }
            }
        } else { Text("Turn on your location, or set a city in Settings > Sky").foregroundStyle(tile.soft) }
    }
    private func icon(_ code: Int, _ night: Bool) -> String { isSnow(code) ? "cloud.snow" : rain(code).thunder ? "cloud.bolt.rain" : rain(code).falling ? "cloud.rain" : code == 0 ? night ? "moon.stars" : "sun.max" : night ? "cloud.moon" : "cloud.sun" }
}

// MARK: Your apps

private struct PodiumTile: View {
    let tile: Tile
    @ObservedObject var model: Model
    var body: some View {
        Button { openApp("Podium") } label: {
            VStack(alignment: tile.side, spacing: tile.at(14)) {
                if let p = model.podium {
                    if tile.on("tournament"), let name = p.tournament {
                        HStack(alignment: .lastTextBaseline, spacing: tile.at(14)) {
                            Text("\(p.daysAway)").font(tile.font(76, big: true)).tracking(-3).monospacedDigit()
                            Text("\(p.daysAway == 1 ? "day" : "days") to\n\(name)").foregroundStyle(tile.soft).lineLimit(3)
                        }
                        .frame(height: tile.at(62))
                    }
                    if tile.on("hours"), p.goal > 0 {
                        VStack(alignment: tile.side, spacing: tile.at(6)) {
                            Fill(part: p.hours / p.goal, tint: Color(nsColor: NSColor(hex: "#3d9dff")))
                            Text("\(p.hours.formatted(.number.precision(.fractionLength(0...1)))) of \(p.goal.formatted()) debate hours this week").foregroundStyle(tile.soft)
                        }
                    }
                    if tile.on("week") {
                        let most = max(p.week.max() ?? 1, 1), today = (Calendar.current.component(.weekday, from: Date()) + 5) % 7
                        HStack(alignment: .bottom, spacing: tile.at(24)) {
                            ForEach(0..<7, id: \.self) { day in
                                VStack(spacing: tile.at(7)) { Capsule().fill(day == today ? tile.accent : tile.ink.opacity(0.6)).frame(width: tile.at(3), height: max(3, tile.at(46) * p.week[day] / most)); Text(["M", "T", "W", "T", "F", "S", "S"][day]).font(tile.font(11)).foregroundStyle(tile.soft) }.frame(height: tile.at(70), alignment: .bottom)
                            }
                        }
                        .accessibilityElement().accessibilityLabel("Debate hours for each day this week")
                    }
                    if tile.on("tasks"), !p.tasks.isEmpty {
                        VStack(alignment: tile.side, spacing: tile.at(10)) {
                            ForEach(Array(p.tasks.prefix(tile.count("count")).enumerated()), id: \.offset) { _, task in HStack(spacing: tile.at(10)) { Circle().strokeBorder(tile.soft, lineWidth: 1).frame(width: tile.at(11), height: tile.at(11)); Text(task).lineLimit(1) } }
                        }
                    }
                } else { Text("Open Podium to start").foregroundStyle(tile.soft) }
            }
            .contentShape(Rectangle())
        }
        .help("Open Podium")
    }
}

private struct ClosetTile: View {
    let tile: Tile
    @ObservedObject var model: Model
    @State private var hovering = false
    var body: some View {
        VStack(alignment: tile.side, spacing: tile.at(12)) {
            Button { openApp("Closet") } label: {
                VStack(alignment: tile.side, spacing: tile.at(12)) {
                    if let outfit = model.outfit {
                        HStack(alignment: .bottom, spacing: tile.at(14)) {
                            ForEach(outfit.pieces.prefix(tile.count("count")), id: \.photo) { piece in
                                if let image = NSImage(contentsOf: Model.closetPhotos.appendingPathComponent(piece.photo)) { Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: tile.at(84), maxHeight: tile.at(120)).accessibilityLabel(piece.name) } else { Text(piece.name).foregroundStyle(tile.soft) }
                            }
                        }
                        VStack(alignment: tile.side, spacing: tile.at(2)) {
                            Text(outfit.tomorrow ? "Tomorrow" : "Today").fontWeight(.semibold)
                            let day = outfit.tomorrow ? 1 : 0
                            if tile.on("feels"), let w = model.weather, w.lows.indices.contains(day), w.highs.indices.contains(day) { Text("Feels like \(model.degrees(w.lows[day])) to \(model.degrees(w.highs[day]))").foregroundStyle(tile.soft) }
                        }
                    } else { Text(model.closetNeeds.isEmpty ? "Add clothes to Closet for an outfit" : "For an outfit, Closet still needs: \(model.closetNeeds.joined(separator: ", "))").foregroundStyle(tile.soft) }
                }
                .contentShape(Rectangle())
            }
            .help("Open Closet")
            if tile.on("another") { Button("Another") { model.anotherOutfit() }.foregroundStyle(tile.soft).opacity(hovering && model.outfit != nil ? 1 : 0) }
        }
        .whileHovered { over in withAnimation(.easeOut(duration: 0.25)) { hovering = over } }
    }
}

private struct VoiceTile: View {
    let tile: Tile
    @ObservedObject var voice: Voice
    var body: some View {
        let size = tile.width * tile.scale / 320
        Button { voice.assistant.wake() } label: {
            VStack(spacing: tile.at(6)) {
                Wave(motion: voice.isActive ? .playing : voice.assistantOn ? .quiet : .still, progress: nil, seed: "Vantage", size: size) { _ in }.frame(width: 260 * size, height: 40 * size).allowsHitTesting(false)
                if tile.sort != .voice || tile.on("hint") { Text(!voice.assistantOn ? "Voice is off" : voice.wakeWord ? "“Hey Vantage”" : "\(Shortcuts.keys("talk").shown) to talk").foregroundStyle(tile.soft) }
            }
            .contentShape(Rectangle())
        }
        .disabled(!voice.assistantOn)
    }
}

private struct MusicTile: View {
    let tile: Tile, editing: Bool
    @ObservedObject var media: Media
    let voice: Voice
    var body: some View {
        if let track = media.track {
            VStack(alignment: tile.side, spacing: tile.at(6)) {
                if tile.on("art"), let art = media.cover { Image(nsImage: art).resizable().scaledToFit().frame(width: tile.at(120), height: tile.at(120)).clipShape(RoundedRectangle(cornerRadius: tile.at(8))).accessibilityHidden(true) }
                if tile.text("line") != "Don't show" {
                    TimelineView(.periodic(from: .now, by: 1)) { time in
                        let part = track.length > 0 ? media.played(time.date) / track.length : 1, size = tile.width * tile.scale / 320
                        if tile.text("line") == "Wave" { Wave(motion: track.playing ? .playing : .still, progress: part, seed: track.title, size: size) { media.seek(to: $0) }.frame(width: 260 * size, height: 40 * size) } else { Fill(part: part, tint: tile.accent).padding(.vertical, tile.at(6)) }
                    }
                }
                if tile.on("keys") {
                    HStack(spacing: tile.at(12)) {
                        control("backward.end.fill", "Previous", 10) { media.press(.previous) }
                        control(track.playing ? "pause.fill" : "play.fill", track.playing ? "Pause" : "Play", 14) { media.press(.playPause) }
                        control("forward.end.fill", "Next", 10) { media.press(.next) }
                    }
                }
                Button { media.open() } label: { Text("\(Text(track.title).fontWeight(.semibold))  \(Text(track.artist).foregroundStyle(tile.soft))").lineLimit(1) }
            }
            .task(id: track.title + tile.text("art")) { if tile.on("art") { media.dress() } }
        } else if tile.text("idle") == "Voice wave" { VoiceTile(tile: tile, voice: voice) }
        else if tile.text("idle") == "Say so" || editing { Text("Nothing is playing").foregroundStyle(tile.soft) }
    }
    private func control(_ icon: String, _ name: String, _ size: Double, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(tile.font(size)).frame(width: tile.at(28), height: tile.at(28)).contentShape(Rectangle()) }.accessibilityLabel(name)
    }
}

private struct TileRow: Identifiable { let id: Int, name: String, words: String, time: Date, run: () -> Void }

/// A title with the app's icon, then a line for each thing in it.
private struct Rows: View {
    let tile: Tile, app: String, title: String, rows: [TileRow], none: String
    var body: some View {
        VStack(alignment: tile.side, spacing: tile.at(11)) {
            if tile.on("head") {
                Button { openID(app) } label: { HStack(spacing: tile.at(9)) { if let icon = appIcon(app) { Image(nsImage: icon).resizable().frame(width: tile.at(22), height: tile.at(22)) }; Text(title).font(tile.font(15)).fontWeight(.semibold) }.contentShape(Rectangle()) }
            }
            if rows.isEmpty { Text(none).foregroundStyle(tile.soft) }
            ForEach(rows) { row in
                Button(action: row.run) {
                    HStack(spacing: tile.at(10)) {
                        Text(row.name).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
                        if !row.words.isEmpty { Text(row.words.replacingOccurrences(of: "\n", with: " ")).foregroundStyle(tile.soft).lineLimit(1) }
                        Spacer(minLength: tile.at(6))
                        Text(ago(row.time)).foregroundStyle(tile.soft).fixedSize()
                    }
                    .contentShape(Rectangle())
                }
            }
        }
    }
}

private struct LibraryTile: View {
    let tile: Tile
    @ObservedObject var feed: Feed
    var body: some View {
        let count = tile.count("count")
        if !feed.allowed {
            Button { Library.askForIt() } label: { VStack(alignment: tile.side, spacing: tile.at(6)) { Text("\(tile.kind) stay private until you turn on Full Disk Access for Ridgeline.").foregroundStyle(tile.soft); Text("Open System Settings").foregroundStyle(tile.accent) }.contentShape(Rectangle()) }
        } else if tile.sort == .messages {
            let chats = feed.chats.filter { $0.unread || !tile.on("unread") }.prefix(count)
            Rows(tile: tile, app: "com.apple.MobileSMS", title: "Messages", rows: chats.enumerated().map { at, chat in TileRow(id: at, name: chat.who, words: tile.on("words") ? (chat.mine ? "You: " : "") + chat.words : "", time: chat.date) { Library.open(chat) } }, none: "Nothing new")
        } else if tile.sort == .calls {
            let calls = feed.calls.filter { $0.missed || !tile.on("missed") }.prefix(count)
            Rows(tile: tile, app: "com.apple.FaceTime", title: "Calls", rows: calls.enumerated().map { at, call in
                TileRow(id: at, name: call.who, words: call.missed ? "Missed" : "", time: call.date) { if let link = URL(string: "facetime://" + (call.address.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")) { NSWorkspace.shared.open(link) } }
            }, none: "No calls yet")
        } else {
            VStack(alignment: tile.side, spacing: tile.at(14)) {
                if feed.notes.isEmpty { Text("Your newest note shows up here").foregroundStyle(tile.soft) }
                ForEach(Array(feed.notes.prefix(count).enumerated()), id: \.offset) { _, note in
                    Button { Library.open(note) } label: {
                        VStack(alignment: tile.side, spacing: tile.at(4)) { Text(note.title).font(tile.font(count == 1 ? 24 : 15, big: count == 1)).lineLimit(2); if tile.on("words"), !note.words.isEmpty { Text(note.words).foregroundStyle(tile.soft).lineLimit(count == 1 ? 4 : 1) } }.contentShape(Rectangle())
                    }
                }
            }
        }
    }
}

private struct NewsTile: View {
    let tile: Tile
    @ObservedObject var notices: Notices
    var body: some View {
        let app = tile.text("app"), name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)?.deletingPathExtension().lastPathComponent
        Rows(tile: tile, app: app, title: name ?? "An app", rows: notices.from(app).prefix(tile.count("count")).map { note in TileRow(id: note.id, name: note.title, words: tile.on("words") ? note.words : "", time: note.date) { openID(note.app) } },
             none: name == nil ? "Right-click and choose Change to pick an app" : notices.allowed ? "Nothing new" : "Needs Full Disk Access, in Settings > Permissions")
    }
}

private struct ClaudeTile: View {
    let tile: Tile
    @ObservedObject var notch: Notch
    var body: some View {
        VStack(alignment: tile.side, spacing: tile.at(14)) {
            if let limits = notch.limits {
                TimelineView(.everyMinute) { time in
                    VStack(spacing: tile.at(14)) {
                        ForEach([("This session", tile.on("session") ? limits.session : nil), ("This week", tile.on("week") ? limits.week : nil)].filter { $0.1 != nil }, id: \.0) { name, window in
                            let used = window!.used(at: time.date)
                            VStack(spacing: tile.at(7)) { HStack { Text(name); Spacer(); Text("\(Int(used.rounded()))% used").foregroundStyle(tile.soft).monospacedDigit() }; Fill(part: used / 100, tint: tile.accent) }
                        }
                    }
                }
            } else if tile.on("session") || tile.on("week") { Text("Your Claude limits show up after Claude Code's next reply").foregroundStyle(tile.soft) }
            if tile.on("ask") { Button("Ask something…") { NSWorkspace.shared.open(URL(string: AppPicture.url("Claude") == nil ? "https://claude.ai/new" : "claude://claude.ai/new")!) }.foregroundStyle(tile.accent) }
        }
    }
}

private struct ScoresTile: View {
    let tile: Tile
    @ObservedObject var scores: Scores
    var body: some View {
        let games = scores.all.flatMap(\.games).prefix(tile.count("count"))
        VStack(alignment: tile.side, spacing: tile.at(12)) {
            if games.isEmpty { Text(scores.problem ? "The scores couldn't be reached" : "No games for your teams right now. Pick teams in Settings > Notch.").foregroundStyle(tile.soft) }
            ForEach(Array(games)) { game in
                HStack(spacing: tile.at(10)) {
                    Text(game.line).fontWeight(.semibold).monospacedDigit().lineLimit(1)
                    Spacer(minLength: tile.at(6))
                    Text(game.state == .later ? game.date.formatted(.dateTime.weekday(.abbreviated).hour().minute()) : game.note).foregroundStyle(game.state == .live ? tile.accent : tile.soft).lineLimit(1)
                }
            }
        }
    }
}

// MARK: Your own

private struct WordsTile: View {
    let tile: Tile
    var body: some View {
        let words = tile.text("text"), size: CGFloat = ["Medium": 24, "Small": 14][tile.text("size")] ?? 44
        Text(words.isEmpty ? "Your words" : words).font(tile.font(size, big: true)).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ListTile: View {
    let tile: Tile, home: HomeScreen
    var body: some View {
        let all = Checked.read(tile.text("text")), title = tile.text("title")
        VStack(alignment: tile.side, spacing: tile.at(10)) {
            if !title.isEmpty { Text(title).font(tile.font(24, big: true)) }
            ForEach(Array(all.enumerated()).filter { !($0.element.done && tile.on("hide")) }, id: \.offset) { at, one in
                Button {
                    var next = all
                    next[at].done.toggle()
                    home.set(tile.id, "text", Checked.write(next))
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: tile.at(10)) {
                        Image(systemName: one.done ? "checkmark.circle.fill" : "circle").foregroundStyle(one.done ? tile.accent : tile.soft)
                        Text(one.words).strikethrough(one.done).foregroundStyle(one.done ? tile.soft : tile.ink)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityValue(one.done ? "Done" : "Not done")
            }
            if tile.on("add") {
                Button { home.notch.ask("Add to \(title.isEmpty ? "the list" : title)", "Add") { line in
                    home.notch.answered()
                    let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !line.isEmpty, let now = home.tiles.first(where: { $0.id == tile.id })?.text("text") { home.set(tile.id, "text", now.isEmpty ? line : now + "\n" + line) }
                } } label: { HStack(spacing: tile.at(10)) { Image(systemName: "plus"); Text("Add") }.foregroundStyle(tile.soft).contentShape(Rectangle()) }
            }
        }
    }
}

/// Photos are copied small into Ridgeline's own folder, so moving the original changes nothing.
enum TilePhotos {
    static let folder = ClaudeLine.folder.appendingPathComponent("Widgets")
    @MainActor private static var made: [String: NSImage] = [:]
    @MainActor static func picture(_ name: String) -> NSImage? {
        guard !name.isEmpty else { return nil }
        if let one = made[name] { return one }
        let one = NSImage(contentsOf: folder.appendingPathComponent(name))
        made[name] = one
        return one
    }
    static func keep(_ file: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary),
              let data = NSBitmapImageRep(cgImage: small).representation(using: .png, properties: [:]) else { return nil }
        let name = UUID().uuidString + ".png"
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try data.write(to: folder.appendingPathComponent(name)) } catch { return nil }
        return name
    }
}

private struct PhotoTile: View {
    let tile: Tile
    var body: some View {
        let shape = tile.text("shape"), wide = tile.width * tile.scale
        if let picture = TilePhotos.picture(tile.text("photo")) {
            let tall = shape == "Wide" ? wide * 0.6 : shape == "Tall" ? wide * 1.4 : shape == "As it is" ? wide * picture.size.height / max(picture.size.width, 1) : wide
            Image(nsImage: picture).resizable().scaledToFill().frame(width: wide, height: tall).clipShape(RoundedRectangle(cornerRadius: shape == "Circle" ? wide / 2 : tile.number("corner") * tile.scale, style: shape == "Circle" ? .circular : .continuous)).accessibilityLabel("Photo")
        } else { VStack(spacing: tile.at(8)) { Image(systemName: "photo").font(tile.font(28)); Text("Right-click and choose Change to pick a photo") }.foregroundStyle(tile.soft).frame(width: wide, height: wide * 0.6) }
    }
}

private struct ButtonsTile: View {
    let tile: Tile
    var body: some View {
        let files = tile.text("files").split(separator: "\n").map { URL(fileURLWithPath: String($0)) }, size = tile.at(tile.number("size")), gap = tile.at(16)
        if files.isEmpty { Text("Right-click and choose Change to add apps, folders and files").foregroundStyle(tile.soft) } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: size + (tile.on("names") ? tile.at(18) : 0)), spacing: gap)], spacing: gap) {
                ForEach(files, id: \.self) { file in
                    let name = file.deletingPathExtension().lastPathComponent
                    Button { if file.pathExtension != "app", Prefs.on("ownFiles"), file.hasDirectoryPath { Files.open(file) } else { NSWorkspace.shared.open(file) } } label: {
                        VStack(spacing: tile.at(5)) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().frame(width: size, height: size).saturation(tile.text("look") == "See-through" ? 0 : 1).opacity(tile.text("look") == "See-through" ? 0.75 : 1)
                            if tile.on("names") { Text(name).font(tile.font(11)).lineLimit(1) }
                        }
                        .contentShape(Rectangle())
                    }
                    .help(name).accessibilityLabel(name)
                }
            }
        }
    }
}

// MARK: Your Mac

private struct BatteryTile: View {
    let tile: Tile
    @ObservedObject var feed: Feed
    var body: some View {
        if let now = feed.battery {
            let part = Double(now.percent) / 100, tint = now.percent <= 20 && !now.plugged ? Color(nsColor: NSColor(hex: "#ff9a62")) : tile.accent
            VStack(alignment: tile.side, spacing: tile.at(8)) {
                switch tile.text("shape") {
                case "Ring": Text("\(now.percent)").font(tile.font(30, big: true)).monospacedDigit().frame(width: tile.at(92), height: tile.at(92)).overlay { Circle().stroke(tile.ink.opacity(0.2), lineWidth: tile.at(4)); Circle().trim(from: 0, to: max(part, 0.001)).stroke(tint, style: StrokeStyle(lineWidth: tile.at(4), lineCap: .round)).rotationEffect(.degrees(-90)) }.padding(tile.at(2))
                case "Line": HStack { Text("Battery"); Spacer(); Text("\(now.percent)%").monospacedDigit() }; Fill(part: part, tint: tint)
                default: HStack(alignment: .firstTextBaseline, spacing: tile.at(2)) { Text("\(now.percent)").font(tile.font(64, big: true)).monospacedDigit(); Text("%").font(tile.font(20)).foregroundStyle(tile.soft) }
                }
                if tile.on("left") { Text(now.plugged ? now.percent >= 100 ? "Full" : "Charging" : Battery.minutesLeft.map { $0 >= 90 ? "About \(Int((Double($0) / 60).rounded())) hours left" : "About \($0) minutes left" } ?? "On battery").foregroundStyle(tile.soft) }
            }
            .accessibilityElement(children: .combine)
        } else { Text("This Mac has no battery").foregroundStyle(tile.soft) }
    }
}

private struct MacTile: View {
    let tile: Tile
    @ObservedObject var feed: Feed
    var body: some View {
        VStack(spacing: tile.at(14)) {
            if tile.on("processor") { row("Processor", "\(Int((feed.processor * 100).rounded()))%", feed.processor) }
            if tile.on("memory") { row("Memory", "\(Int((feed.memory * 100).rounded()))%", feed.memory) }
            if tile.on("disk") { row("Free space", ByteCountFormatter.string(fromByteCount: feed.disk.left, countStyle: .file), 1 - Double(feed.disk.left) / Double(max(feed.disk.all, 1))) }
        }
    }
    private func row(_ name: String, _ words: String, _ part: Double) -> some View { VStack(spacing: tile.at(7)) { HStack { Text(name); Spacer(); Text(words).foregroundStyle(tile.soft).monospacedDigit() }; Fill(part: part, tint: part > 0.9 ? Color(nsColor: NSColor(hex: "#ff9a62")) : tile.accent) } }
}

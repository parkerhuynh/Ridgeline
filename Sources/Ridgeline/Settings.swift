import RidgelineCore
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case sky = "Sky", ridge = "Ridge", clock = "Clock", lock = "Lock Screen", widgets = "Widgets", focus = "Focus", dock = "Dock and Bar", windows = "Windows", updates = "Updates"

    var icon: String {
        switch self {
        case .sky: "moon.stars"
        case .ridge: "mountain.2"
        case .clock: "clock"
        case .lock: "lock"
        case .widgets: "square.grid.2x2"
        case .focus: "timer"
        case .dock: "dock.rectangle"
        case .windows: "macwindow"
        case .updates: "arrow.down.circle"
        }
    }
    var about: String {
        switch self {
        case .sky: "What's behind the mountain"
        case .ridge: "Your day, drawn along the mountain's edge"
        case .clock: "How the time looks on the lock screen, and on the desktop if you like"
        case .lock: "What appears when you step away"
        case .widgets: "What sits on the desktop"
        case .focus: "What happens while Podium's timer runs"
        case .dock: "The bottom and top of the screen"
        case .windows: "Put windows side by side, with the same shortcuts as Rectangle"
        case .updates: "New versions of Ridgeline"
        }
    }
    var hasPicture: Bool { ![.widgets, .dock, .windows, .updates].contains(self) }
}

struct SettingsView: View {
    static let size = NSSize(width: 880, height: 640)
    @State var page: SettingsPage
    let updater: Updater
    let look: (SettingsPage) -> (Scenery, RidgeLine?)
    let restart: () -> Void, choosePhoto: () -> Void, showLock: () -> Void
    @State private var changes = 0

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if page.hasPicture {
                        let (scenery, ridge) = look(page)
                        Preview(scenery: scenery, ridge: ridge, changes: changes).frame(height: 268)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.1)))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(page.rawValue).font(.system(size: 22, weight: .semibold))
                        Text(page.about).foregroundStyle(.secondary)
                    }
                    switch page {
                    case .sky: SkyPage(choosePhoto: choosePhoto)
                    case .ridge: RidgePage()
                    case .clock: ClockPage()
                    case .lock: LockPage(showLock: showLock)
                    case .widgets: WidgetsPage()
                    case .focus: FocusPage()
                    case .dock: DockPage()
                    case .windows: WindowsPage()
                    case .updates: UpdatesPage(updater: updater, restart: restart)
                    }
                }
                .padding(EdgeInsets(top: 28, leading: 28, bottom: 32, trailing: 28))
            }
            .id(page) // each page starts at its top
        }
        .font(.system(size: 13))
        .frame(minWidth: Self.size.width, maxWidth: .infinity, minHeight: Self.size.height, maxHeight: .infinity)
        .background(Color(nsColor: NSColor(hex: "#10151d")))
        .ignoresSafeArea()
        .tint(Color(nsColor: NSColor(hex: "#4c9bff")))
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in changes += 1 }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPage.allCases, id: \.self) { item in
                Button { page = item } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.icon).font(.system(size: 14)).frame(width: 20)
                        Text(item.rawValue)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(page == item ? .white : .white.opacity(0.72))
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(page == item ? 0.12 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(page == item ? .isSelected : [])
            }
            Spacer()
        }
        .padding(EdgeInsets(top: 52, leading: 12, bottom: 16, trailing: 12))
        .frame(width: 196)
        .background(Color(nsColor: NSColor(hex: "#0b0f15")))
    }
}

/// The real wallpaper, small. It changes as you change the settings.
private struct Preview: NSViewRepresentable {
    let scenery: Scenery, ridge: RidgeLine?, changes: Int

    func makeNSView(context: Context) -> Picture { Picture() }
    func updateNSView(_ view: Picture, context: Context) {
        view.stage.show(scenery)
        view.stage.setRidge(ridge)
        let time = DateFormatter(), day = DateFormatter()
        time.setLocalizedDateFormatFromTemplate((Prefs.on("clock24") ? "HHmm" : "hmm") + (Prefs.on("clockSeconds") ? "ss" : ""))
        day.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        view.stage.setClock(time.string(from: Date()).trimmingCharacters(in: .letters.union(.whitespaces)), day.string(from: Date()))
    }

    final class Picture: NSView {
        let stage = Stage()
        override init(frame: NSRect) {
            super.init(frame: frame)
            layer = CALayer()
            wantsLayer = true
            layer?.addSublayer(stage.root)
        }
        required init?(coder: NSCoder) { nil }
        override func layout() {
            super.layout()
            stage.fill(bounds.size, scale: window?.backingScaleFactor ?? 2, fromTop: true)
        }
    }
}

// MARK: Pieces

private struct Card<Content: View>: View {
    var title = ""
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title).fontWeight(.medium).foregroundStyle(.secondary) }
            VStack(spacing: 0) { content }
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.055)))
        }
    }
}

private struct Line<Content: View>: View {
    let name: String
    var note = ""
    @ViewBuilder let content: Content
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if !note.isEmpty { Text(note).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            content
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 40)
    }
}

private struct Switch: View {
    let name: String, note: String
    @AppStorage private var on: Bool
    init(_ name: String, _ key: String, _ note: String = "") { self.name = name; self.note = note; _on = AppStorage(wrappedValue: false, key) }
    var body: some View { Line(name: name, note: note) { Toggle(name, isOn: $on).toggleStyle(.switch).labelsHidden() } }
}

/// A few words side by side, or a menu when there are too many.
private struct Choice: View {
    let name: String, options: [String], menu: Bool
    @AppStorage private var value: String
    init(_ name: String, _ key: String, _ options: [String], menu: Bool = false) {
        self.name = name; self.options = options; self.menu = menu
        _value = AppStorage(wrappedValue: options[0], key)
    }
    var body: some View {
        Line(name: name) {
            let picker = Picker(name, selection: $value) { ForEach(options, id: \.self) { Text($0) } }.labelsHidden().fixedSize()
            if menu { picker } else { picker.pickerStyle(.segmented) }
        }
    }
}

private struct Amount: View {
    let name: String, range: ClosedRange<Double>
    @AppStorage private var value: Double
    init(_ name: String, _ key: String, _ range: ClosedRange<Double>) { self.name = name; self.range = range; _value = AppStorage(wrappedValue: range.lowerBound, key) }
    var body: some View { Line(name: name) { Slider(value: $value, in: range) { Text(name) }.labelsHidden().frame(width: 260) } }
}

private struct Shade: View {
    let name: String, swatches: [String]
    @AppStorage private var hex: String
    init(_ name: String, _ key: String, _ swatches: [String]) { self.name = name; self.swatches = swatches; _hex = AppStorage(wrappedValue: "#ffffff", key) }
    var body: some View {
        Line(name: name) {
            HStack(spacing: 10) {
                ForEach(swatches, id: \.self) { swatch in
                    Button { hex = swatch } label: {
                        Circle().fill(Color(nsColor: NSColor(hex: swatch))).frame(width: 20, height: 20).padding(3)
                            .overlay(Circle().strokeBorder(.white, lineWidth: hex == swatch ? 1.5 : 0))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Color \(swatch)")
                }
                ColorPicker(name, selection: Binding { Color(nsColor: NSColor(hex: hex)) } set: { color in
                    guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
                    hex = String(format: "#%02x%02x%02x", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
                }, supportsOpacity: false).labelsHidden()
            }
        }
    }
}

/// Pick by looking: a row of small pictures.
private struct Tiles: View {
    let options: [String], scene: (String) -> Scenery
    @AppStorage private var value: String
    init(_ key: String, _ options: [String], _ scene: @escaping (String) -> Scenery) { self.options = options; self.scene = scene; _value = AppStorage(wrappedValue: options[0], key) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(options, id: \.self) { option in
                Button { value = option } label: {
                    VStack(spacing: 7) {
                        Color.black.frame(height: 70)
                            .overlay { if let picture = Thumbnails.picture(scene(option)) { Image(decorative: picture, scale: 2).resizable().scaledToFill() } }
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(value == option ? Color.accentColor : .white.opacity(0.12), lineWidth: value == option ? 2.5 : 1))
                        Text(option).foregroundStyle(value == option ? .white : .white.opacity(0.7)).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(value == option ? .isSelected : [])
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}

@MainActor private enum Thumbnails {
    private static var made: [(Scenery, CGImage)] = []
    static func picture(_ scenery: Scenery) -> CGImage? {
        if let done = made.first(where: { $0.0 == scenery }) { return done.1 }
        guard let picture = Stage.still(scenery, size: CGSize(width: 320, height: 200)) else { return nil }
        made.append((scenery, picture))
        return picture
    }
}

// MARK: Pages

private struct SkyPage: View {
    let choosePhoto: () -> Void
    @AppStorage("wall") private var wall = ""
    @AppStorage("snow") private var snow = ""
    @AppStorage("city") private var city = ""
    @State private var typed = ""

    var body: some View {
        Card(title: "Wallpaper") {
            Tiles("wall", Wall.allCases.map(\.rawValue)) { Scenery(wall: Wall(rawValue: $0) ?? .mountain) }
            Line(name: "Your own photo", note: "The skies, ridge and clock behind the peak are made for the mountain.") { Button("Choose…", action: choosePhoto) }
        }
        if wall == Wall.mountain.rawValue {
            Card(title: "Time of day") {
                Tiles("sky", [Prefs.followSun] + Sky.allCases.map(\.rawValue)) { Scenery(sky: Sky(rawValue: $0) ?? .dusk, aurora: false) }
            }
            Card(title: "Details") {
                Choice("Aurora", "aurora", ["On the lock screen at night", "Every night", "Never"], menu: true)
                Switch("Stars", "stars")
                Switch("Moon", "moon")
                Switch("Tonight's real moon", "moonPhase", "Its shape follows the actual phase. Off is always full.")
                Switch("Drifting mist", "mist")
            }
        }
        Card(title: "Weather") {
            Choice("Snow", "snow", ["When it snows", "Always", "Never"])
            if snow != "Never" { Amount("How heavy", "snowAmount", 0.1...1.5) }
            Choice("Rain", "rain", ["When it rains", "Always", "Always, with lightning", "Never"], menu: true)
            Line(name: "City", note: "For the weather and sunset, from Open-Meteo. Press Return to save.") {
                TextField("City", text: $typed, prompt: Text("Same as Closet")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 200)
                    .onAppear { typed = city }.onSubmit { city = typed }
            }
        }
        Card { Switch("Pause motion on battery", "pauseOnBattery", "The picture stays, but stops moving until you plug in.") }
    }
}

private struct RidgePage: View {
    @AppStorage("ridgeStart") private var start = 7
    @AppStorage("ridgeEnd") private var end = 23
    var body: some View {
        Card {
            Switch("Show the day on the ridge", "ridge")
            Switch("Show events", "ridgeEvents", "From the Mac's Calendar app and Podium's timed tasks.")
            Switch("A climber instead of a dot", "climber", "With a headlamp after dark, and a tent where the day ends.")
            Switch("Flag on the summit", "flag", "Goes up when you reach Podium's weekly debate hours.")
            Shade("Color", "ridgeColor", ["#fff1dc", "#cfe3ff", "#ffc9c2", "#b9f0d6"])
        }
        Card(title: "Hours") {
            Line(name: "Starts") { Stepper(hour(start), value: $start, in: 0...(end - 4)).monospacedDigit() }
            Line(name: "Ends") { Stepper(hour(end), value: $end, in: (start + 4)...24).monospacedDigit() }
        }
    }
    private func hour(_ h: Int) -> String { h == 24 ? "Midnight" : Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())!.formatted(date: .omitted, time: .shortened) }
}

private struct ClockPage: View {
    var body: some View {
        Card {
            Switch("Show on the desktop too", "clockDesktop")
            Switch("Behind the peak", "clockBehind")
            Switch("Date", "clockDate")
            Switch("Seconds", "clockSeconds")
            Switch("24-hour time", "clock24")
        }
        Card(title: "Style") {
            Choice("Font", "clockFont", ["Clean", "Rounded", "Serif", "Mono"])
            Choice("Weight", "clockWeight", ["Thin", "Light", "Medium", "Bold"])
            Shade("Color", "clockColor", ["#e9eff7", "#f2d9b8", "#f3b7b4", "#9cc8ff", "#a9e8cf"])
            Amount("Size", "clockSize", 80...360)
            Amount("Height on the screen", "clockHeight", 120...620)
            Amount("Opacity", "clockOpacity", 0.15...1)
        }
        Button("Reset the Clock") { Prefs.start.keys.filter { $0.hasPrefix("clock") }.forEach(Prefs.store.removeObject) }
    }
}

private struct LockPage: View {
    let showLock: () -> Void
    @AppStorage("away") private var away = true
    @AppStorage("awayMinutes") private var minutes = 5.0
    var body: some View {
        Card {
            Switch("Show the clock when I step away", "away", "It doesn't lock the Mac. Any key, click or movement closes it.")
            if away { Line(name: "After") { Stepper("\(Int(minutes)) minutes", value: $minutes, in: 1...60).monospacedDigit() } }
            Line(name: "Try it") { Button("Show It Now", action: showLock) }
        }
        Card { Switch("Match Apple's lock screen", "lockPicture", "Puts this sky behind it. Apple keeps its own clock there. Your old picture comes back when you turn this off or quit.") }
    }
}

private struct WidgetsPage: View {
    var body: some View {
        Card(title: "Ridgeline's") {
            Switch("Podium", "podium", "Days to your next tournament, debate hours and today's tasks")
            Switch("Closet", "closet", "An outfit for the weather")
            Switch("Vantage", "vantage", "Whether it's listening")
            Switch("Now playing", "media", "Takes the place of Vantage's wave while something is on")
        }
        Card(title: "Apple's") {
            Switch("Hide Apple's desktop widgets", "hideWidgets", "They aren't deleted, and come back when you turn this off or quit.")
            Switch("Leave windows alone when I click the wallpaper", "keepWindows", "That click brings Apple's widgets back, even hidden ones. With this on, it does nothing.")
        }
    }
}

private struct FocusPage: View {
    @AppStorage("focusMinutes") private var minutes = 60.0
    var body: some View {
        Card {
            Switch("React to Podium's timer", "focus")
            Switch("Podium's focus colors in the sky", "focusSky")
            Switch("Hide widgets and dock", "focusHides")
            Line(name: "Reach the end of the ridge in") { Stepper("\(Int(minutes)) minutes", value: $minutes, in: 10...240, step: 5).monospacedDigit() }
        }
    }
}

private struct DockPage: View {
    @State private var hidden = AppleDock.hidden
    var body: some View {
        Card(title: "Dock") {
            Switch("Ridgeline's dock", "dock", "Push the pointer to the bottom edge to bring it over your windows.")
            Switch("Hide when the pointer is away", "dockAway", "Touch the bottom edge to bring it back.")
            Switch("Take icons off their tiles", "dockClear", "Works with the dark icon style in System Settings > Appearance. Other icons stay whole.")
            Switch("Grey icons", "dockGrey", "Color comes back when you point at one.")
            Switch("Downloads and Trash", "dockExtras", "Drag files onto the Trash to throw them away.")
            Line(name: "Hide Apple's Dock", note: "Comes back when you turn this off or quit.") {
                Toggle("Hide Apple's Dock", isOn: $hidden).toggleStyle(.switch).labelsHidden()
                    .onChange(of: hidden) { _, hide in hide ? AppleDock.hide() : AppleDock.restore(forget: true) }
            }
        }
        Card(title: "Top bar") {
            Switch("Darken the sky behind the menu bar", "fade")
        }
    }
}

private struct WindowsPage: View {
    @State private var allowed = Snapper.allowed
    @State private var rectangle = Snapper.rectangleIsOpen
    var body: some View {
        Card {
            if rectangle { Line(name: "Rectangle is open", note: "It's moving your windows for now. Quit it and Ridgeline takes over.") { EmptyView() } }
            if !allowed {
                Line(name: "Needs your permission", note: "macOS only lets Ridgeline move windows once it's on in System Settings > Privacy & Security > Accessibility.") {
                    Button("Allow") { Snapper.ask() }
                }
            }
            Switch("Shortcuts", "snapKeys", "Press a half or a corner again for two thirds, then one third.")
            Switch("Drag to the edges", "snapDrag", "Sides for halves, corners for quarters, the top to fill the screen and the bottom for thirds.")
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in allowed = Snapper.allowed; rectangle = Snapper.rectangleIsOpen }
        Card(title: "Shortcuts") {
            ForEach(Snap.allCases, id: \.self) { snap in Line(name: snap.rawValue) { Text(snap.shortcut.shown).foregroundStyle(.secondary) } }
        }
    }
}

private struct UpdatesPage: View {
    @ObservedObject var updater: Updater
    let restart: () -> Void
    @State private var token = ""
    var body: some View {
        Card {
            Line(name: "Ridgeline \(Updater.current)", note: updater.news) {
                if updater.ready != nil { Button("Restart to Update", action: restart) } else { Button("Check Now") { Task { await updater.check() } }.disabled(updater.busy) }
            }
            Switch("Update automatically", "autoUpdate", "Downloads new versions in the background and puts them in when you quit.")
        }
        Card(title: "Private repo") {
            Line(name: "GitHub token", note: "Only needed while Ridgeline's repo is private. Make a fine-grained token for that repo alone, with read-only Contents access. It's kept in your Keychain and only sent to GitHub.") {
                SecureField("Token", text: $token, prompt: Text(Token.read() == nil ? "None" : "Saved")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 170)
                Button("Save") {
                    updater.saved(Token.save(token.trimmingCharacters(in: .whitespacesAndNewlines)))
                    token = ""
                }
            }
        }
    }
}

import RidgelineCore
import SwiftUI
import UniformTypeIdentifiers

enum SettingsPage: String, CaseIterable {
    case sky = "Sky", ridge = "Ridge", clock = "Clock", lock = "Lock Screen", widgets = "Widgets", focus = "Focus", dock = "Dock", bar = "Menu Bar", notch = "Notch", voice = "Voice", windows = "Windows", panels = "Panels and Search", power = "Light and Power", tools = "Tools", permissions = "Permissions", updates = "Updates"

    var icon: String {
        switch self {
        case .sky: "moon.stars"
        case .ridge: "mountain.2"
        case .clock: "clock"
        case .lock: "lock"
        case .widgets: "square.grid.2x2"
        case .focus: "timer"
        case .dock: "dock.rectangle"
        case .notch: "rectangle.topthird.inset.filled"
        case .voice: "waveform"
        case .windows: "macwindow"
        case .bar: "menubar.rectangle"
        case .panels: "square.grid.3x3"
        case .power: "bolt"
        case .tools: "wrench.and.screwdriver"
        case .permissions: "hand.raised"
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
        case .dock: "The bottom of the screen"
        case .bar: "The top of the screen: the time, and which icons show"
        case .panels: "Controls, clipboard and notifications, each one shortcut away"
        case .power: "What the screen does with the charger, the volume keys and the evening"
        case .windows: "Put windows side by side, with the same shortcuts as Rectangle"
        case .voice: "Vantage's voice and assistant without opening Vantage, and live captions"
        case .notch: "What it holds, what it shows and how it looks"
        case .tools: "Small jobs Ridgeline does for you"
        case .permissions: "What macOS lets Ridgeline do"
        case .updates: "New versions of Ridgeline"
        }
    }
    /// Which part of the desktop the picture at the top shows, and how close. Pages about things you can't see have none.
    var picture: (zoom: CGFloat, top: Bool)? {
        switch self {
        case .sky, .ridge, .clock, .lock, .focus, .power: (1, true)
        case .widgets: (1, false)
        case .dock: (1.5, false)
        case .notch, .bar: (1.5, true)
        default: nil
        }
    }
    var group: SettingsGroup { SettingsGroup.allCases.first { $0.pages.contains(self) }! }
}

/// The list on the left. Each has one to three pages.
enum SettingsGroup: String, CaseIterable {
    case wallpaper = "Wallpaper", clock = "Clock and Lock Screen", desktop = "Widgets and Dock", top = "Notch and Menu Bar", focus = "Focus", panels = "Panels and Voice", windows = "Windows and Tools", ridgeline = "Ridgeline"
    var pages: [SettingsPage] {
        switch self {
        case .wallpaper: [.sky, .ridge]
        case .clock: [.clock, .lock]
        case .desktop: [.widgets, .dock]
        case .top: [.notch, .bar]
        case .focus: [.focus]
        case .panels: [.panels, .voice]
        case .windows: [.windows, .tools, .power]
        case .ridgeline: [.updates, .permissions]
        }
    }
    var icon: String { self == .ridgeline ? "gearshape" : pages[0].icon }
}

/// Every setting by name. build.sh reads the names out of this file, so the list is never out of date.
struct FoundSetting: Hashable {
    let page: SettingsPage, name: String, note: String

    /// Pieces that sit on a page under a name of their own.
    private static let parts: [String: SettingsPage] = ["CampCards": .ridge, "CaptionsCard": .voice, "SideFolders": .dock, "SnippetList": .tools, "Leagues": .notch, "LockedApps": .lock, "BarSetups": .bar, "TalkCard": .voice, "DueCard": .notch]
    private static let pages: [String: SettingsPage] = ["Sky": .sky, "Ridge": .ridge, "Clock": .clock, "Lock": .lock, "Widgets": .widgets, "Focus": .focus, "Dock": .dock, "Bar": .bar, "Notch": .notch, "Voice": .voice,
                                                       "Windows": .windows, "Panels": .panels, "Power": .power, "Tools": .tools, "Permissions": .permissions, "Updates": .updates]
    @MainActor static let all: [FoundSetting] = {
        guard let url = Bundle.main.url(forResource: "settings", withExtension: "tsv"), let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var seen = Set<FoundSetting>()
        return (text.split(separator: "\n").compactMap { line -> FoundSetting? in
            let part = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard part.count == 3, let page = parts[part[0]] ?? pages[part[0].replacingOccurrences(of: "Page", with: "")] else { return nil }
            return FoundSetting(page: page, name: part[1], note: part[2])
        } + Permissions.allCases.map { FoundSetting(page: .permissions, name: $0.name, note: $0.why) } + Season.allCases.map { FoundSetting(page: .sky, name: $0.rawValue, note: $0.about) }).filter { seen.insert($0).inserted }
    }()

    /// Every word has to be there. Names count before notes.
    @MainActor static func matching(_ typed: String) -> [FoundSetting] {
        let words = typed.split(separator: " ")
        guard !words.isEmpty else { return [] }
        func has(_ text: String) -> Bool { words.allSatisfy { text.localizedStandardContains($0) } }
        let named = all.filter { has($0.name) }
        return Array((named + all.filter { !named.contains($0) && has("\($0.name) \($0.note) \($0.page.rawValue) \($0.page.group.rawValue)") }).prefix(40))
    }
}

struct SettingsView: View {
    static let size = NSSize(width: 880, height: 640)
    @State var page: SettingsPage
    let updater: Updater, voice: Voice
    let look: (SettingsPage) -> (Scenery, RidgeLine?), pieces: (SettingsPage) -> [DeskPiece]
    let restart: () -> Void, choosePhoto: () -> Void, showLock: () -> Void
    var inNotch = false, picked: (SettingsPage) -> Void = { _ in }
    @State private var changes = 0
    @State private var search = ""
    @State private var found: FoundSetting?
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                if let part = page.picture {
                    let (scenery, ridge) = look(page)
                    Preview(scenery: scenery, ridge: ridge, page: page, part: part, pieces: pieces, changes: changes)
                        .overlay(alignment: .top) { if page == .notch { NotchSketch(scale: 602 * part.zoom / Stage.size.width) } }
                        .overlay { if page == .power { Warmth() } }
                        .frame(height: inNotch ? 176 : 220)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.1)))
                        .padding(.bottom, 16)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(page.group.rawValue).font(.system(size: 22, weight: .semibold))
                        Spacer()
                        if page.group.pages.count > 1 {
                            Picker("Part", selection: Binding { page } set: { go($0) }) { ForEach(page.group.pages, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
                        }
                    }
                    Text(page.about).foregroundStyle(.secondary)
                }
                .padding(.bottom, 12)
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) { content }.padding(.bottom, 28)
                    }
                    .id(page) // each page starts at its top
                    .onChange(of: found, initial: true) { _, next in
                        guard let next else { return }
                        for wait in [0.1, 0.7] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { if found == next { withAnimation(.easeOut(duration: 0.25)) { scroll.scrollTo(next.name, anchor: .center) } } } } // once its page is there, and again once the notch has grown
                    }
                }
            }
            .environment(\.foundSetting, found?.name)
            .padding(EdgeInsets(top: inNotch ? 12 : 28, leading: 28, bottom: 0, trailing: 28))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .font(.system(size: 13))
        .buttonStyle(.automatic)
        .frame(minWidth: Self.size.width, maxWidth: .infinity, minHeight: inNotch ? 300 : Self.size.height, maxHeight: .infinity)
        .background(inNotch ? .black : Color(nsColor: NSColor(hex: "#10151d")))
        .ignoresSafeArea()
        .tint(Color(nsColor: NSColor(hex: "#4c9bff")))
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in changes += 1 }
        .onAppear { if Due.connecting { Due.connecting = false; found = FoundSetting(page: .notch, name: "Deadlines in my Gmail", note: "") } }
        .onAppear { if let at = CommandLine.arguments.firstIndex(of: "--find"), CommandLine.arguments.count > at + 1 { search = CommandLine.arguments[at + 1]; if let first = FoundSetting.matching(search).first { go(first) } } }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .sky: SkyPage(choosePhoto: choosePhoto)
        case .ridge: RidgePage()
        case .clock: ClockPage()
        case .lock: LockPage(showLock: showLock)
        case .widgets: WidgetsPage()
        case .focus: FocusPage()
        case .dock: DockPage()
        case .bar: BarPage()
        case .panels: PanelsPage()
        case .power: PowerPage()
        case .notch: NotchPage()
        case .voice: VoicePage(voice: voice, assistant: voice.assistant, natural: voice.assistant.natural, id: voice.assistant.voiceID)
        case .windows: WindowsPage()
        case .tools: ToolsPage()
        case .permissions: PermissionsPage()
        case .updates: UpdatesPage(updater: updater, restart: restart)
        }
    }

    private func go(_ next: SettingsPage) { found = nil; page = next; picked(next) }
    private func go(_ next: FoundSetting) { go(next.page); found = next }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $search, prompt: Text("Search settings")).textFieldStyle(.plain).focused($searching)
                    .onSubmit { if let first = FoundSetting.matching(search).first { go(first) } }
                    .onExitCommand { search = ""; searching = false }
                if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear the search") }
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.08)))
            .padding(.bottom, 10)
            if search.trimmingCharacters(in: .whitespaces).isEmpty {
                ForEach(SettingsGroup.allCases, id: \.self) { item in
                    row(page.group == item) { go(item.pages[0]) } label: {
                        Image(systemName: item.icon).font(.system(size: 14)).frame(width: 20)
                        Text(item.rawValue).lineLimit(1)
                    }
                    .frame(height: 36)
                }
                Spacer(minLength: 0)
            } else {
                let all = FoundSetting.matching(search)
                if all.isEmpty { Text("No setting has that in it.").foregroundStyle(.secondary).padding(10) }
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(all, id: \.self) { one in
                            row(found == one) { go(one) } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(one.name).lineLimit(2).multilineTextAlignment(.leading)
                                    Text(one.page.rawValue).font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 5)
                            }
                        }
                    }
                }
            }
        }
        .padding(EdgeInsets(top: inNotch ? 12 : 52, leading: 12, bottom: inNotch ? 8 : 16, trailing: 12))
        .frame(width: 222)
        .background(inNotch ? .black : Color(nsColor: NSColor(hex: "#0b0f15")))
    }

    private func row<Content: View>(_ on: Bool, _ action: @escaping () -> Void, @ViewBuilder label: () -> Content) -> some View {
        let inside = label()
        return Button(action: action) {
            HStack(spacing: 10) { inside; Spacer(minLength: 0) }
                .foregroundStyle(on ? .white : .white.opacity(0.72))
                .padding(.horizontal, 10)
                .frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(on ? 0.12 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct FoundKey: EnvironmentKey { static let defaultValue: String? = nil }
private extension EnvironmentValues { var foundSetting: String? { get { self[FoundKey.self] } set { self[FoundKey.self] = newValue } } }

/// Something that sits on the desktop, and where, as parts of the whole screen from its top left.
struct DeskPiece { let picture: CGImage, frame: CGRect }

extension NSView {
    /// How it looks right now, without needing Screen Recording.
    func pictured() -> CGImage? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        // SwiftUI draws itself when asked. The dock is made of layers, which draw another way.
        if subviews.isEmpty || self is NSHostingViewLike {
            guard let sheet = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
            cacheDisplay(in: bounds, to: sheet)
            return sheet.cgImage
        }
        guard let layer, let context = CGContext(data: nil, width: Int(bounds.width * 2), height: Int(bounds.height * 2), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: 2, y: 2)
        layer.render(in: context)
        return context.makeImage()
    }
}
/// Marks the views that hold SwiftUI, whatever is inside them.
@MainActor protocol NSHostingViewLike {}

/// The real wallpaper, small, with what's really on it. It changes as you change the settings.
private struct Preview: NSViewRepresentable {
    let scenery: Scenery, ridge: RidgeLine?, page: SettingsPage, part: (zoom: CGFloat, top: Bool), pieces: (SettingsPage) -> [DeskPiece], changes: Int

    func makeNSView(context: Context) -> Picture { Picture() }
    func updateNSView(_ view: Picture, context: Context) {
        view.part = part
        view.stage.show(scenery)
        view.stage.setRidge(ridge)
        view.setBar([.bar, .notch].contains(page) ? Prefs.text("barLook") : "")
        let time = DateFormatter(), day = DateFormatter()
        time.setLocalizedDateFormatFromTemplate((Prefs.on("clock24") ? "HHmm" : "hmm") + (Prefs.on("clockSeconds") ? "ss" : ""))
        day.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        view.stage.setClock(time.string(from: Date()).trimmingCharacters(in: .letters.union(.whitespaces)), day.string(from: Date()))
        guard [.widgets, .dock].contains(page) else { return view.put([]) }
        // The real ones change a moment after the setting does.
        view.later?.cancel()
        let page = page, work = DispatchWorkItem { [weak view] in view?.put(pieces(page)) }
        view.later = work
        if !view.hasPieces { view.put(pieces(page)) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    final class Picture: NSView {
        let stage = Stage()
        var part: (zoom: CGFloat, top: Bool) = (1, true) { didSet { if part != oldValue { needsLayout = true } } }
        var later: DispatchWorkItem?
        private let desk = CALayer(), things = CALayer(), dark = CAGradientLayer(), solid = CALayer()
        private var pieces: [DeskPiece] = []
        var hasPieces: Bool { !pieces.isEmpty }

        override init(frame: NSRect) {
            super.init(frame: frame)
            layer = CALayer()
            wantsLayer = true
            dark.colors = [cgColor("#010308", 0.82), cgColor("#010308", 0.5), cgColor("#010308", 0)]
            dark.locations = [0, 0.34, 1]
            (dark.startPoint, dark.endPoint) = (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0))
            solid.backgroundColor = .black
            for one in [stage.root, dark, solid, things] { desk.addSublayer(one) }
            layer?.addSublayer(desk)
        }
        required init?(coder: NSCoder) { nil }

        func setBar(_ look: String) { dark.isHidden = look != "Dark"; solid.isHidden = look != "Solid" }
        func put(_ next: [DeskPiece]) {
            guard hasPieces || !next.isEmpty else { return }
            pieces = next
            needsLayout = true
        }

        /// The whole desktop, as wide as the picture or wider, with its top or its bottom showing.
        override func layout() {
            super.layout()
            let screen = NSScreen.screens.first?.frame.size ?? Stage.size, wide = bounds.width * part.zoom, tall = wide * screen.height / max(screen.width, 1), unit = wide / Stage.size.width
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            desk.frame = CGRect(x: (bounds.width - wide) / 2, y: part.top ? bounds.height - tall : 0, width: wide, height: tall)
            stage.fill(desk.bounds.size, scale: window?.backingScaleFactor ?? 2, fromTop: true)
            dark.frame = CGRect(x: 0, y: tall - 96 * unit, width: wide, height: 96 * unit)
            solid.frame = CGRect(x: 0, y: tall - 28 * unit, width: wide, height: 28 * unit)
            things.sublayers?.forEach { $0.removeFromSuperlayer() }
            for piece in pieces {
                let one = CALayer()
                one.contents = piece.picture
                one.frame = CGRect(x: piece.frame.minX * wide, y: (1 - piece.frame.maxY) * tall, width: piece.frame.width * wide, height: piece.frame.height * tall)
                things.addSublayer(one)
            }
            CATransaction.commit()
        }
    }
}

/// The open notch with the corners, color and panels you picked.
private struct NotchSketch: View {
    let scale: CGFloat
    @AppStorage("notch") private var on = true
    @AppStorage("notchCorner") private var corner = 28.0
    @AppStorage("notchColor") private var color = "#ffe3b8"
    @AppStorage("notchPanels") private var panels = ""
    var body: some View {
        if on {
            let picked: [Notch.Panel] = chosen(panels), accent = Color(nsColor: NSColor(hex: color))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 28 * scale) {
                    RoundedRectangle(cornerRadius: 12 * scale).fill(LinearGradient(colors: [Color(nsColor: NSColor(hex: "#16324a")), Color(nsColor: NSColor(hex: "#c4694a")), Color(nsColor: NSColor(hex: "#101c2c"))], startPoint: .top, endPoint: .bottom)).frame(width: 132 * scale, height: 132 * scale)
                    VStack(alignment: .leading, spacing: 10 * scale) {
                        Text("Low Tide").font(.system(size: 32 * scale, weight: .light))
                        Text("Harbor Lights").font(.system(size: 15 * scale)).foregroundStyle(quiet)
                        Capsule().fill(.white.opacity(0.2)).overlay(alignment: .leading) { Capsule().fill(accent).frame(width: 110 * scale) }.frame(height: 3 * scale).padding(.top, 12 * scale)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    ForEach(Array((picked + [.settings]).enumerated()), id: \.element) { at, item in
                        if at > 0 { Spacer(minLength: 0) }
                        Image(systemName: item.icon).foregroundStyle(item == picked.first ? accent : quiet)
                    }
                }
                .font(.system(size: 18 * scale, weight: .light))
            }
            .padding(EdgeInsets(top: 50 * scale, leading: 32 * scale, bottom: 28 * scale, trailing: 32 * scale))
            .frame(width: 560 * scale, height: 266 * scale)
            .background(UnevenRoundedRectangle(bottomLeadingRadius: min(corner, 28) * scale, bottomTrailingRadius: min(corner, 28) * scale, style: .continuous).fill(.black))
            .animation(.easeOut(duration: 0.15), value: corner)
        }
    }
}

/// How warm the evening makes the screen.
private struct Warmth: View {
    @AppStorage("night") private var on = true
    @AppStorage("nightAmount") private var amount = 0.5
    var body: some View { Color(red: 1, green: 0.62, blue: 0.28).opacity(on ? amount * 0.75 : 0).blendMode(.multiply) }
}

// MARK: Pieces

private struct Card<Content: View>: View {
    var title = ""
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title).fontWeight(.medium).foregroundStyle(.secondary).id(title) }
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
    @Environment(\.foundSetting) private var found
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
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(found == name ? 0.28 : 0)).padding(.horizontal, 6)) // the one the search found
        .id(name)
    }
}

private struct Switch: View {
    let name: String, note: String, keys: String?
    @AppStorage private var on: Bool
    init(_ name: String, _ key: String, _ note: String = "", keys: String? = nil) { self.name = name; self.note = note; self.keys = keys; _on = AppStorage(wrappedValue: false, key) }
    var body: some View {
        Line(name: name, note: note) {
            if let keys, on { KeyField(id: keys) }
            Toggle(name, isOn: $on).toggleStyle(.switch).labelsHidden()
        }
        if let keys, on { Clash(id: keys) }
    }
}

/// Says when something else answers to the same shortcut.
private struct Clash: View {
    let id: String
    @ObservedObject private var all = Shortcuts.shared
    var body: some View { if let words = all.clashes[id] { Label(words, systemImage: "exclamationmark.triangle").font(.system(size: 11)).foregroundStyle(.orange).padding(.horizontal, 16).padding(.bottom, 8) } }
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
            Card(title: "Peak") {
                Tiles("peak", Peak.allCases.map(\.rawValue)) { Scenery(peak: Peak(rawValue: $0) ?? .first) }
                Switch("Wildlife", "wildlife", "Now and then an eagle glides past or a goat crosses the ridge.")
            }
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
            Card(title: "The real world outside") {
                Switch("The real stars", "realStars", "Tonight's sky from where you are. Point at a constellation to see its name. Without a location it's a guess from your time zone.")
                Switch("Last light", "lastLight", "In the hour before sunset the sunlight climbs to the summit, and panels take its color.")
                Switch("Real wind", "wind", "The snow, the flag, the flames and the smoke blow as hard as it does outside.")
                Switch("The campfire is your battery", "fireBattery", "It burns low as the battery runs down and flares up when you plug in.")
                Switch("Fly up the mountain when I unlock", "flight")
            }
            Card(title: "Special days") { ForEach(Season.allCases, id: \.self) { Switch($0.rawValue, $0.key, $0.about) } }
        }
        Card(title: "Weather") {
            Choice("Snow", "snow", ["When it snows", "Always", "Never"])
            if snow != "Never" { Amount("How heavy", "snowAmount", 0.1...1.5) }
            Choice("Rain", "rain", ["When it rains", "Always", "Always, with lightning", "Never"], menu: true)
            Switch("Use my location", "findMe", "To about a kilometer. It goes to Open-Meteo for the weather and nowhere else.")
            Line(name: "City", note: "When your location is off. Press Return to save.") {
                TextField("City", text: $typed, prompt: Text("Same as Closet")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 200)
                    .onAppear { typed = city }.onSubmit { city = typed }
            }
        }
        Card { Switch("Pause motion on battery", "pauseOnBattery", "The picture stays, but stops moving until you plug in. Rain and snow keep falling.") }
    }
}

private struct RidgePage: View {
    @AppStorage("climber") private var climber = true
    @AppStorage("ridgeStart") private var start = 7
    @AppStorage("ridgeEnd") private var end = 23
    var body: some View {
        Card {
            Switch("Show the day on the ridge", "ridge")
            Switch("Show events", "ridgeEvents", "From the Mac's Calendar app and Podium's timed tasks.")
            Switch("A climber instead of a dot", "climber", "With a headlamp after dark, and a tent where the day ends. Click the climber for a closer look.")
            if climber { Switch("The climber's trail", "trail", "The line along the edge and the footprints behind.") }
            Choice("Reaches the tent in", "climbPace", Pace.allCases.map(\.rawValue))
            Switch("Drop files on the tent", "tentFiles", "It holds on to them. Click the tent to get them back, or find them in the notch.")
            Switch("Flag on the summit", "flag", "Goes up when you reach Podium's weekly debate hours.")
            Shade("Color", "ridgeColor", ["#fff1dc", "#cfe3ff", "#ffc9c2", "#b9f0d6"])
        }
        if climber { CampCards() }
        Card(title: "Your tasks") {
            Switch("Morning fog", "fog", "For the first 15 minutes after you open your Mac in the morning.")
            Switch("A shooting star when you finish one", "star")
        }
        Card(title: "Hours") {
            Line(name: "Starts") { Stepper(hour(start), value: $start, in: 0...(end - 4)).monospacedDigit() }
            Line(name: "Ends") { Stepper(hour(end), value: $end, in: (start + 4)...24).monospacedDigit() }
        }
    }
    private func hour(_ h: Int) -> String { h == 24 ? "Midnight" : Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())!.formatted(date: .omitted, time: .shortened) }
}

/// Who lives at camp, and what's there. Click the climber on the ridge to see it all up close.
private struct CampCards: View {
    @AppStorage("dog") private var dog = true
    @AppStorage("dogName") private var name = ""
    @AppStorage("dogBreed") private var breed = Dog.breeds[0].name
    @AppStorage("outfitSeason") private var bySeason = true
    var body: some View {
        Card(title: "Your dog") {
            Switch("A dog at camp", "dog", "Click the climber to see it up close. It sleeps by the fire and gets up when someone writes to you. Click it to pet it, or click the snow to throw a stick.")
            if dog {
                Line(name: "Name") { TextField("Name", text: $name).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 200) }
                Choice("Breed", "dogBreed", Dog.breeds.map(\.name), menu: true)
                Choice("Coat", "dogCoat", (Dog.breeds.first { $0.name == breed } ?? Dog.breeds[0]).coats.map(\.name)).id(breed)
            }
        }
        .onChange(of: breed) { Prefs.store.set((Dog.breeds.first { $0.name == breed } ?? Dog.breeds[0]).coats[0].name, forKey: "dogCoat") }
        Card(title: "Camp") {
            Choice("Season", "campSeason", ["The real one"] + Year.allCases.map(\.rawValue), menu: true)
            Switch("String lights", "campLights")
            Switch("Hammock", "campHammock")
            Switch("Telescope", "campTelescope")
            Switch("Radio", "campRadio")
            Switch("Night visitors", "visitors", "A fox, an owl or a deer comes by now and then after dark.")
            Switch("Snowballs", "snowballs", "Click the snow in winter to throw one. You might get one back.")
            Switch("Footprints at camp", "prints", "They stay in the snow until wind or new snow covers them.")
            Switch("Into the tent in a storm", "shelter", "Everyone waits inside, with the lamp on, until it clears.")
        }
        Card(title: "The climber's outfit") {
            Switch("Dress for the season", "outfitSeason")
            if !bySeason {
                Shade("Jacket", "jacket", Wear.jackets)
                Shade("Pack", "pack", Wear.packs)
                Choice("Hat", "hat", Wear.hats)
            }
        }
    }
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
    @AppStorage("lockWidgets") private var widgets = true
    @AppStorage("lockPicture") private var picture = true
    var body: some View {
        Card {
            Switch("Show the clock when I step away", "away", "It doesn't lock the Mac. Any key, click or movement closes it.")
            if away { Line(name: "After") { Stepper("\(Int(minutes)) minutes", value: $minutes, in: 1...60).monospacedDigit() } }
            Line(name: "Try it") { Button("Show It Now", action: showLock) }
        }
        Card(title: "Along the bottom") {
            Switch("Show widgets", "lockWidgets")
            if widgets {
                Switch("Next event", "lockNext")
                Switch("Debate hours", "lockHours")
                Switch("Weather and outfit", "lockWeather")
                Switch("Battery", "lockBattery")
                Switch("Messages and music", "lockNews", "Only how many messages, never what they say.")
            }
        }
        LockedApps()
        Card { Switch("Match Apple's lock screen", "lockPicture", "Puts this sky behind it. Your old picture comes back when you turn this off or quit.")
            if picture { Switch("My clock on Apple's lock screen", "lockClock", "The clock you picked covers Apple's while the Mac is locked. The password box stays Apple's.") }
        }
    }
}

private struct WidgetsPage: View {
    var body: some View {
        Card(title: "Ridgeline's") {
            Line(name: "Add, move and change widgets", note: "Or right-click one on the desktop. Each has its own size, colors, font and contents.") { Button("Edit Widgets") { NSApp.sendAction(Selector(("editWidgets")), to: nil, from: nil) } }
            Switch("Edit widgets with a shortcut", "widgetsKey", keys: "board")
            Switch("Drag widgets any time", "tilesMove", "Off, they only move while you're editing.")
        }
        Card(title: "Apple's") {
            Switch("Hide Apple's desktop widgets", "hideWidgets", "They aren't deleted, and come back when you turn this off or quit.")
            Switch("Leave windows alone when I click the wallpaper", "keepWindows", "That click brings Apple's widgets back, even hidden ones. With this on, it does nothing.")
        }
    }
}

private struct FocusPage: View {
    @AppStorage("focusMinutes") private var minutes = 60.0
    @AppStorage("blockSites") private var sites = ""
    @AppStorage("focusSky") private var sky = true
    @State private var typed = ""
    var body: some View {
        Card {
            Switch("React to Podium's timer", "focus")
            Switch("Change the sky", "focusSky")
            if sky { Choice("To", "focusLook", ["Northern lights", "Podium's colors"]) }
            Switch("Hide widgets", "focusHides", "The dock stays.")
            Line(name: "Reach the end of the ridge in") { Stepper("\(Int(minutes)) minutes", value: $minutes, in: 10...240, step: 5).monospacedDigit() }
        }
        Card(title: "Blocker") {
            Switch("Close distractions while the timer runs", "block", "They open again the moment it stops.")
            Line(name: "Sites", note: "Works in Safari, Chrome, Arc, Brave and Edge. macOS asks once for each browser. Firefox doesn't allow it. Press Return to save.") {
                TextField("Sites", text: $typed, prompt: Text("youtube.com, reddit.com")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 230).onAppear { typed = sites }.onSubmit { sites = typed }
            }
            AppChooser(name: "Apps", key: "blockApps")
        }
    }
}

private struct DockPage: View {
    @State private var hidden = AppleDock.hidden
    var body: some View {
        Card(title: "Dock") {
            Switch("Ridgeline's dock", "dock", "Push the pointer to the bottom edge to bring it over your windows. Drag icons to rearrange them.")
            Switch("Hide when the pointer is away", "dockAway", "Touch the bottom edge to bring it back.")
            Choice("Icons", "dockIcons", ["See-through", "Full color"])
            Switch("Trash", "dockExtras", "Drag files onto it to throw them away.")
            Switch("Click the app you're in to hide it", "dockHides")
            Switch("Show an app's windows", "dockPeek", "Rest the pointer on an icon. Pictures need Screen Recording permission.")
            Line(name: "Hide Apple's Dock", note: "Comes back when you turn this off or quit.") {
                Toggle("Hide Apple's Dock", isOn: $hidden).toggleStyle(.switch).labelsHidden()
                    .onChange(of: hidden) { _, hide in if hide { AppleDock.hide() } else { AppleDock.restore(forget: true) } }
            }
        }
        Card(title: "Files") { Switch("Ridgeline's file windows", "ownFiles", "Opens your folders in place of Finder's windows, whichever app asks for them. macOS asks once if Ridgeline may control Finder. Apple's Finder is still in the ••• menu.") }
        Card(title: "Folders at the edge") {
            Switch("Slide in from the left edge", "side", "Rest the pointer at the middle of the left edge. Drag files out, or drop them on a folder to move them there.")
            SideFolders()
        }
        Card(title: "Folders") { Switch("Lamp lit folders", "lamps", "On your desktop and in the dock. The lamp is on while something from the last day is inside. Folders with their own picture keep it, and yours go back when you turn this off.") }
    }
}

private struct BarPage: View {
    @AppStorage("tidy") private var tidy = false
    @AppStorage("tidyArranged") private var arranged = true
    @AppStorage("tidySpace") private var space = ""
    @StateObject private var bar = BarIcons()
    var body: some View {
        Card(title: "Your icons") { BarRow(bar: bar).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8) }
        Card(title: "Show or hide") {
            Line(name: "Hide an app's icon", note: "Switch it off and it's gone from the bar, while the app keeps running. The pointer moves by itself for a moment. An app you open for the first time can start out hidden. Everything comes back when Ridgeline quits.") { EmptyView() }
            ForEach(bar.all.filter { $0.bundle != Bundle.main.bundleIdentifier }) { icon in
                HStack(spacing: 10) {
                    BarRow.picture(icon).frame(width: 26, height: 26).padding(.leading, 16)
                    Line(name: icon.name) { Toggle(icon.name, isOn: Binding { !BarIcons.isHidden(icon) } set: { bar.hide(icon.id, !$0) }).toggleStyle(.switch).labelsHidden() }.padding(.leading, -16)
                }
            }
            .disabled(bar.moving)
        }
        Card(title: "The far right") {
            Switch("The time opens Ridgeline's notifications", "plainTime", "With the month and the rest of today. Apple's stay a two finger swipe from the right edge. The day and date are under Clock Options in System Settings > Menu Bar.")
            Switch("The switches open Ridgeline's controls", "ownControls", "The icon next to the time. Turn this off for Apple's Control Center.")
        }
        Card { Choice("Behind the bar", "barLook", ["Clear", "Dark", "Solid"]) }
        Card(title: "Icons") {
            Switch("Ridgeline's mountain", "menuIcon", "With it off, right-click the notch for the same menu. It stays while the notch is off, so there's always a way in.")
            Switch("Tuck icons away", "tidy", "Click the dot to see them. Hold Option as you click to see the never ones too.")
            if tidy {
                Line(name: arranged ? "Choose which ones" : "Hold Command and drag your icons", note: arranged ? "Shows everything while you sort them." : "Right of | always shows. Between ⦙ and | is tucked away. Left of ⦙ never shows.") {
                    Button(arranged ? "Arrange" : "Done") { NSApp.sendAction(Selector((arranged ? "arrangeBar" : "arrangedBar")), to: nil, from: nil) }
                }
                Choice("Show them", "tidyShows", ["When I click the dot", "When I point at the bar"])
                Choice("Tuck them away again", "tidyHides", ["After 2 seconds", "After 10 seconds", "When I click"])
                Choice("The dot", "tidyMark", ["Dot", "Arrow", "Line"])
            }
            Choice("Room between icons", "tidySpace", ["Apple's", "Snug", "Tight"]).onChange(of: space) { _, next in Tidy.space(next) }
            Line(name: "", note: "Changing the room takes effect after you log out and back in.") { EmptyView() }
        }
        BarSetups()
    }
}

/// Everything about the menu bar under a name, to switch between.
private struct BarSetups: View {
    private static let keys = ["barLook", "plainTime", "tidy", "tidyShows", "tidyHides", "tidyMark", "tidySpace"]
    @State private var all = Prefs.store.dictionary(forKey: "barSetups") as? [String: [String: String]] ?? [:]
    @State private var name = ""
    var body: some View {
        Card(title: "Saved setups") {
            ForEach(all.keys.sorted(), id: \.self) { one in
                Line(name: one) {
                    Button("Use") {
                        guard let setup = all[one] else { return }
                        for key in Self.keys { if let value = setup[key] { Prefs.store.set(["plainTime", "tidy"].contains(key) ? value == "1" : value, forKey: key) } }
                    }
                    Button("Delete") { all[one] = nil; Prefs.store.set(all, forKey: "barSetups") }
                }
            }
            Line(name: "Save the bar as it is now", note: "Such as one for school and one for home. Where your icons sit stays the same in each.") {
                TextField("Name", text: $name, prompt: Text("Name")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 130).onSubmit(save)
                Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
    private func save() {
        let title = name.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        all[title] = Dictionary(uniqueKeysWithValues: Self.keys.map { ($0, Prefs.text($0)) })
        Prefs.store.set(all, forKey: "barSetups")
        name = ""
    }
}

private struct SideFolders: View {
    @State private var all = Side.folders
    var body: some View {
        ForEach(all, id: \.self) { folder in Line(name: folder.lastPathComponent) { Button("Remove") { save(all.filter { $0 != folder }) } } }
        Line(name: "Add a folder") {
            Button("Choose…") {
                let open = NSOpenPanel()
                open.canChooseDirectories = true
                open.canChooseFiles = false
                open.allowsMultipleSelection = true
                if open.runModal() == .OK { save(all + open.urls.filter { !all.contains($0) }) }
            }
        }
    }
    private func save(_ next: [URL]) { all = next; Side.set(next) }
}

private struct SnippetList: View {
    @State private var all = Snippets.all
    var body: some View {
        ForEach($all) { $one in
            Line(name: "") {
                TextField("Short", text: $one.short, prompt: Text(";mail")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 90)
                TextField("Becomes", text: $one.long, prompt: Text("What it becomes"), axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder).labelsHidden()
                Button { all.removeAll { $0.id == one.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).accessibilityLabel("Delete this snippet")
            }
        }
        Line(name: "Add a snippet", note: "{date} and {time} fill themselves in.") { Button("Add") { all.append(.init(short: "", long: "")) } }
            .onChange(of: all) { _, next in Snippets.all = next }
    }
}

private struct Leagues: View {
    @AppStorage("scoreLeagues") private var picked = ""
    @AppStorage("scoreTeams") private var teams = ""
    @State private var typed = ""
    var body: some View {
        Card(title: "Scores") {
            Line(name: "Only these teams", note: "Names or short names with commas between, such as Warriors, SF. Empty shows every game. Press Return to save.") {
                TextField("Teams", text: $typed, prompt: Text("Every team")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 220).onAppear { typed = teams }.onSubmit { teams = typed }
            }
            ForEach(Scores.leagues, id: \.name) { league in
                let all = picked.split(separator: ",").map(String.init)
                Line(name: league.name) { Toggle(league.name, isOn: Binding { all.contains(league.name) } set: { on in picked = (on ? all + [league.name] : all.filter { $0 != league.name }).joined(separator: ",") }).toggleStyle(.switch).labelsHidden() }
            }
        }
    }
}

private struct TalkCard: View {
    @AppStorage("talk") private var on = false
    var body: some View {
        Card(title: "Voice typing") {
            Switch("Hold a key and talk to type", "talk", "In any app. Hold the key, talk, let go, and the words land where your cursor is. It all happens on this Mac.")
            if on {
                NeedsAccess()
                Choice("Key to hold", "talkKey", Talk.keys)
                Switch("Clean up what I say", "talkPolish", "Keeps only the correction when you say “Tuesday, no, Wednesday”. Needs Apple Intelligence. Ums and repeated words go either way.")
            }
        }
    }
}

private struct DueCard: View {
    @ObservedObject private var due = Due.shared
    @AppStorage("due") private var on = false
    @AppStorage("dueCalendars") private var picked = ""
    var body: some View {
        Card(title: "Due dates") {
            Switch("Keep a list of what's due", "due", "Calendar events that say due, deadline, homework, essay, test and the like.")
            if on {
                Switch("Remind me the day before", "dueBefore", "At 5 PM, or when you're next at your Mac.")
                Switch("Remind me on the day", "dueLast", "An hour before, or at 8 AM when there's no time.")
                if due.address.isEmpty {
                    Line(name: "Deadlines in my Gmail", note: due.status ?? "Make an app password on Google's page, which needs 2-Step Verification, and paste it here. School and work accounts usually don't allow them.") {
                        VStack(alignment: .trailing, spacing: 6) {
                            TextField("Gmail address", text: $due.typedAddress, prompt: Text("Gmail address")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 210)
                            SecureField("App password", text: $due.typedPassword, prompt: Text("App password")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 210).onSubmit { Task { await due.signIn() } }
                            HStack {
                                Button("Make One…") { NSWorkspace.shared.open(URL(string: "https://myaccount.google.com/apppasswords")!) }
                                Button("Connect") { Task { await due.signIn() } }.disabled(due.busy)
                            }
                        }
                    }
                } else {
                    Line(name: "Deadlines in my Gmail", note: due.status ?? "Reads \(due.address) every 15 minutes and changes nothing. The password is in your keychain.") { Button("Disconnect") { due.signOut() } }
                }
                ForEach(Due.calendars, id: \.calendarIdentifier) { one in
                    let all = picked.split(separator: ",").map(String.init), id = one.calendarIdentifier
                    Line(name: "Everything in \(one.title)") {
                        Toggle("Everything in \(one.title)", isOn: Binding { all.contains(id) } set: { on in picked = (on ? all + [id] : all.filter { $0 != id }).joined(separator: ","); due.gather() }).toggleStyle(.switch).labelsHidden()
                    }
                }
            }
        }
    }
}

/// Apps picked from the ones on this Mac.
private struct AppChooser: View {
    let name: String, key: String
    var note = "", mayRemove: () async -> Bool = { true }
    @State private var ids: [String] = []
    var body: some View {
        Line(name: name, note: note) {
            HStack(spacing: 6) {
                ForEach(ids, id: \.self) { id in
                    Button { Task { if await mayRemove() { save(ids.filter { $0 != id }) } } } label: { if let icon = appIcon(id) { Image(nsImage: icon).resizable().frame(width: 26, height: 26) } else { Text(id) } }
                        .buttonStyle(.plain).help("Click to remove").accessibilityLabel("Remove \(id)")
                }
                Button("Add…", action: add)
            }
        }
        .onAppear { ids = AppList.ids(key) }
    }
    private func save(_ next: [String]) { ids = next; AppList.set(key, next) }
    private func add() {
        let open = NSOpenPanel()
        open.directoryURL = URL(fileURLWithPath: "/Applications")
        open.allowedContentTypes = [.application]
        open.allowsMultipleSelection = true
        guard open.runModal() == .OK else { return }
        save(ids + open.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.filter { !ids.contains($0) && $0 != "com.apple.finder" && $0 != Bundle.main.bundleIdentifier })
    }
}

private struct LockedApps: View {
    @AppStorage("lockApps") private var on = false
    @AppStorage("lockAfter") private var minutes = 5.0
    private func confirm() async -> Bool { on ? await AppLock.confirm("change which apps are locked") : true }
    var body: some View {
        Card(title: "Locked apps") {
            Line(name: "Ask for my fingerprint or password", note: "The apps you pick stay hidden until it's you. They lock again when you quit them, when the Mac sleeps, or after a while away from them.") {
                Toggle("Lock apps", isOn: Binding { on } set: { next in if next { on = true } else { Task { if await confirm() { on = false } } } }).toggleStyle(.switch).labelsHidden()
            }
            if on {
                AppChooser(name: "Apps", key: "lockedApps", mayRemove: confirm)
                Line(name: "Lock again after") { Stepper("\(Int(minutes)) \(minutes == 1 ? "minute" : "minutes")", value: $minutes, in: 1...60).monospacedDigit() }
            }
        }
    }
}

private struct PanelsPage: View {
    @AppStorage("wheel") private var wheel = true
    @AppStorage("wheelActs") private var acts = ""
    @AppStorage("leave") private var leave = true
    @AppStorage("searchAll") private var searchAll = true
    @AppStorage("plainFind") private var plain = true
    @State private var full = Library.allowed
    var body: some View {
        if !full {
            Card { Line(name: "Full Disk Access", note: "Notifications, Messages, Notes and calls are private, so macOS wants you to turn this on yourself. Ridgeline only reads them, and nothing leaves this Mac.") { Button("Open System Settings") { Library.askForIt() } } }
        }
        Card(title: "Shortcuts") {
            Line(name: "Open search", note: "Click any shortcut to change it.") { KeyField(id: "launcher") }
            Clash(id: "launcher")
            Switch("Control panel", "controlsKey", "Wi-Fi, Bluetooth, sound for each app and batteries.", keys: "controls")
            Switch("Mac health", "healthKey", "What's slowing it down and what's safe to clear.", keys: "health")
            Switch("Notifications", "noticesKey", "Everything that came in.", keys: "notices")
            Switch("Quick capture", "captureKey", "Type a line. With a time it goes on your calendar, without one into your notes.", keys: "capture")
            Switch("Emoji and symbols", "emojiKey", "In place of Apple's.", keys: "emoji")
            Switch("Translate", "translateKey", "With something selected or typed.", keys: "translate")
            Switch("Clipboard", "clips", "Then 1 to 5. Hold Shift for just the words. Passwords are never kept, and it's all forgotten when Ridgeline quits.", keys: "clips")
        }
        Card(title: "How they open") { Switch("Slide into place", "slidePanels", "Off, they only fade. Reduce Motion turns this off too.") }
        Card(title: "Control panel") { Switch("See-through", "clearControls", "Off, it's the dark fade it had before.") }
        Card(title: "Tool wheel") {
            Switch("Hold Control and Option", "wheel", "Point at something and let go. Needs Accessibility permission.")
            if wheel {
                let picked: [Act] = chosen(acts)
                ForEach(0..<8, id: \.self) { at in
                    Line(name: ["Up", "Up and right", "Right", "Down and right", "Down", "Down and left", "Left", "Up and left"][at]) {
                        Picker("Choice", selection: Binding { picked.indices.contains(at) ? picked[at] : Act.first[at] } set: { next in
                            var all = picked.count == 8 ? picked : Act.first
                            if let other = all.firstIndex(of: next) { all[other] = all[at] } // two can't hold the same thing, so they swap
                            all[at] = next
                            acts = all.map(\.rawValue).joined(separator: ",")
                        }) { ForEach(Act.allCases, id: \.self) { Label($0.rawValue, systemImage: $0.icon).tag($0) } }.labelsHidden().fixedSize()
                    }
                }
            }
        }
        Card(title: "Notifications") {
            Switch("Read them from macOS", "notices")
            Switch("Show new ones under the notch", "noticeLine", "One line each, and none during a Focus. To see only these, turn off banners for an app in System Settings > Notifications.")
        }
        Card(title: "The notch speaks up when") {
            Switch("Headphones connect", "sayPods", "With how much battery each side has.")
            Switch("Something is about to start", "saySoon", "Five minutes before, with a Join button when the invite has a call link.")
            Switch("A download is coming in", "sayLoads")
            Switch("Rain or snow is close", "sayRain", "Up to 45 minutes before.")
            Switch("Your apps have updates", "appUpdates", "Looks once a day. Each app's maker, the App Store or Homebrew is asked, and nobody else.")
        }
        Card(title: "When to leave") {
            Switch("Say when to leave", "leave", "For calendar events with an address. Half an hour before, it shows beside the notch, and it opens with 15 minutes left. Apple Maps gets where you are and where you're going.")
            if leave {
                Choice("How you go", "leaveBy", ["Drive", "Walk", "Transit"])
                ForEach([Permissions.calendar, .location].filter { $0.state != .on }, id: \.self) { one in Line(name: "\(one.name) is off", note: "It can't tell without that.") { Button("Allow") { Permissions.ask(one) } } }
            }
        }
        Card(title: "Search") {
            Switch("Search everything", "searchAll", "Apps, files, notes, messages, your calendar and Ridgeline's own tools. Off, it only finds apps and tools.")
            if searchAll {
                Switch("Find things in plain words", "plainFind", "Opens search from the notch, and understands lines such as the pdf Maya sent last week. Your pictures are looked at on this Mac.")
                if plain, Permissions.photos.state != .on { Line(name: "Photos is off", note: "Without it, only pictures in your folders are found.") { Button("Allow") { Permissions.ask(.photos) } } }
            }
        }
            .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in full = Library.allowed }
    }
}

private struct PowerPage: View {
    @AppStorage("night") private var night = true
    @AppStorage("nightCheck") private var check = true
    @AppStorage("bedtime") private var bedtime = 1380.0
    var body: some View {
        Card(title: "Before it sleeps") {
            Switch("Night check", "nightCheck", "Unsaved work, low batteries and downloads, once at bedtime and when you press Sleep in the control panel or the menu bar. It stays away when there's nothing to look at.")
            if check {
                Line(name: "Bedtime") {
                    DatePicker("Bedtime", selection: Binding { Calendar.current.startOfDay(for: Date()).addingTimeInterval(bedtime * 60) } set: { let time = Calendar.current.dateComponents([.hour, .minute], from: $0); bedtime = Double(time.hour! * 60 + time.minute!) }, displayedComponents: .hourAndMinute).labelsHidden()
                }
                NeedsAccess()
            }
        }
        Card(title: "Battery") {
            Switch("Glow when the charger goes in", "glowCharge")
            Switch("Glow when the battery is low", "glowLow", "At 10 percent, and again at 5.")
        }
        Card(title: "Volume and brightness") { NeedsAccess(); Switch("Show the level in the notch", "levels", "In place of Apple's boxes, and only while you press the keys.") }
        Card(title: "Games and videos") { Switch("Pause for games and videos", "gameMode", "While one fills the screen, everything Ridgeline draws and looks up waits. Your timer, leave times and shortcuts still work.") }
        Card(title: "Night warmth") {
            Switch("Warm the screen after sunset", "night")
            if night {
                Amount("How warm", "nightAmount", 0.1...1)
                Switch("Warm now", "nightNow", "Whatever the time is.")
            }
        }
    }
}

private struct VoicePage: View {
    @ObservedObject var voice: Voice
    @ObservedObject var assistant: Assistant
    @ObservedObject var natural: NaturalVoice
    @ObservedObject var id: VoiceID
    @ObservedObject private var online = Online.shared
    @AppStorage("voice") private var on = true
    @AppStorage("voiceName") private var byName = false

    var body: some View {
        Card {
            if Voice.vantageIsOpen { Line(name: "Vantage is open too", note: "Quit it, so only one of them answers. Ridgeline waits for “Hey Vantage” once it's closed.") { EmptyView() } }
            Switch("Ask and command", "voice", "Press it, then talk. The answer shows in the notch.", keys: "talk")
            if on {
                Switch("“Hey Vantage”", "voiceName", "Keeps the microphone on to hear its name. Nothing is kept, and it never leaves this Mac.")
                Switch("Let me interrupt answers", "voiceInterrupt")
                Switch("Keep listening after an answer", "voiceGoOn")
                Line(name: "Try it") { Button(assistant.state == .listening ? "Listening" : "Talk") { assistant.wake() } }
            }
            Switch("Hold a key to write a note", "voiceMemo", "Hold it, talk, let go. The words land in the notch's notes.", keys: "memo")
        }
        TalkCard()
        if on {
            Card(title: "Its voice") {
                Line(name: "George", note: natural.problem ?? (natural.installed ? "A natural British voice" : "A natural British voice. Downloads once, 112 MB, then works offline.")) {
                    if natural.installed { Toggle("George", isOn: Binding { Prefs.on("voiceGeorge") } set: { Prefs.store.set($0, forKey: "voiceGeorge"); voice.objectWillChange.send() }).toggleStyle(.switch).labelsHidden() }
                    else if let part = natural.progress { ProgressView(value: part).frame(width: 120) } else { Button("Download") { Task { await natural.install() } } }
                }
            }
            Card(title: "Your voice") {
                if let at = id.reading {
                    Line(name: "Read this aloud", note: VoiceID.sentences[at]) { Button(id.checking ? "Checking" : "Done Reading") { id.next() }.disabled(id.checking); Button("Cancel") { id.cancel() } }
                } else {
                    Line(name: "Only listen to me", note: id.problem ?? (voice.voicePrint == nil ? "Read three sentences so it ignores other people and the TV. Downloads \(VoiceID.installed ? "nothing" : VoiceID.size)." : "It knows your voice. A similar voice can still get through.")) {
                        if let part = id.progress { ProgressView(value: part).frame(width: 120) } else {
                            Button(voice.voicePrint == nil ? "Teach It" : "Teach Again") { Task { await id.learn() } }
                            if voice.voicePrint != nil { Button("Forget") { voice.voicePrint = nil } }
                        }
                    }
                }
                Switch("Answer nobody else", "voiceOnly", voice.voicePrint == nil ? "Until you teach it, “Hey Vantage” stays off, so nobody else can call it. \(Shortcuts.keys("talk").words) still works." : "")
            }
            Card(title: "Thinking") {
                Switch("Apple's model on this Mac", "voiceSmart", "For anything beyond simple commands. Needs macOS 26 and Apple Intelligence.")
                Line(name: "Bigger model for hard questions", note: online.status ?? "Your own OpenRouter key. Only hard questions and the talk around them are sent.") {
                    if online.ready() {
                        Toggle("Bigger model", isOn: $online.on).toggleStyle(.switch).labelsHidden()
                        Button("Remove Key") { online.remove() }
                    } else {
                        SecureField("Key", text: $online.typed, prompt: Text("Key")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 150)
                        Button("Save") { Task { await online.save() } }
                    }
                }
            }
            Card(title: "Songs and email") {
                Choice("Play songs in", "voicePlayer", ["Spotify", "Music"])
                Switch("Open Gmail for email", "voiceGmail", "Off, it opens your Mac's mail app.")
            }
            Card(title: "What it remembers") {
                Line(name: voice.notebook.isEmpty ? "Nothing yet" : voice.notebook.facts.suffix(6).joined(separator: "\n"), note: "Say “remember that…”, or “when I say movie time, open Netflix and volume 40”.") {
                    if !voice.notebook.isEmpty { Button("Forget Everything") { _ = voice.notebook.forget("everything") } }
                }
            }
        }
        CaptionsCard()
    }
}

private struct CaptionsCard: View {
    @AppStorage("captionTo") private var to = ""
    @AppStorage("captionPlace") private var place = ""
    @AppStorage("captionLines") private var lines = 2.0
    var body: some View {
        Card(title: "Live captions") {
            Switch("Live captions with a shortcut", "captionKey", "For any video, class or call. The words are worked out on this Mac and never kept.", keys: "captions")
            Line(name: "Languages", note: "What's spoken, and what you read. A new language downloads once.") { CaptionLanguages() }
            if !to.isEmpty { Switch("Show the spoken words too", "captionBoth", "Small, above the translation.") }
            Choice("Listen to", "captionHears", ["The Mac", "The room"])
            Amount("Caption size", "captionSize", 16...48)
            Line(name: "Caption lines") { Stepper("\(Int(lines))", value: $lines, in: 1...5).monospacedDigit() }
            Choice("Behind the words", "captionBack", ["Soft shade", "Dark", "Nothing"])
            if !place.isEmpty { Line(name: "Moved from the bottom of the screen") { Button("Put Back") { place = "" } } }
        }
    }
}

private struct PermissionsPage: View {
    @State private var on = Permissions.allCases.filter { $0.state == .on }
    var body: some View {
        Card {
            ForEach(Permissions.allCases, id: \.self) { one in
                Line(name: one.name, note: one.why) {
                    if on.contains(one) { Text("On").foregroundStyle(.secondary) } else { Button("Allow") { Permissions.ask(one) } }
                }
            }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in on = Permissions.allCases.filter { $0.state == .on } }
    }
}

/// Shown until Ridgeline has the Accessibility permission.
private struct NeedsAccess: View {
    @State private var allowed = Snapper.allowed
    var body: some View {
        Group {
            if !allowed {
                Line(name: "Needs your permission", note: "macOS only lets Ridgeline answer keys and move windows once it's on under \(Permissions.accessibility.name). Allow takes you there.") {
                    Button("Allow") { Snapper.ask() }
                }
            }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in allowed = Snapper.allowed }
    }
}

private struct WindowsPage: View {
    @State private var pictures = Windows.canPicture
    @State private var rival = Snapper.rival
    var body: some View {
        Card {
            if let rival { Line(name: "\(rival.localizedName ?? "Another app") is open", note: "It's moving your windows for now. Quit it and Ridgeline takes over.") { Button("Quit It") { rival.terminate() } } }
            NeedsAccess()
            if !pictures {
                Line(name: "Pictures of windows", note: "For Command Tab and the dock. Allow takes you to the page.") {
                    Button("Allow") { Permissions.ask(.screen) }
                }
            }
            Switch("Shortcuts", "snapKeys", "Press a half or a corner again for two thirds, then one third.")
            Switch("Command Tab with window pictures", "switcher", "Hold Command and press Tab. Pictures need Screen Recording permission. Apple's comes back when you turn this off or quit.")
            Switch("Drag to the edges", "snapDrag", "Sides for halves, corners for quarters, the top to fill the screen and the bottom for thirds.")
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in pictures = Windows.canPicture; rival = Snapper.rival }
        Card(title: "Parked and dimmed") {
            Switch("Park windows at the right edge", "park", "Drag a window to the right edge and hold it there a moment. It waits as a sliver until you click it.")
            Switch("Park with a shortcut", "parkKey", "For the window you're in.", keys: "park")
            Switch("Dim the rest", "dim", "Darkens everything behind the window you're in. Also in the notch, next to the gear.")
            Amount("How dark", "dimAmount", 0.2...0.85)
        }
        Card(title: "Shortcuts") {
            ForEach(Snap.allCases, id: \.self) { snap in Line(name: snap.rawValue) { KeyField(id: snap.rawValue) }; Clash(id: snap.rawValue) }
        }
    }
}

private struct NotchPage: View {
    @AppStorage("notch") private var on = true
    @AppStorage("notchPanels") private var panels = ""
    @State private var claude = ClaudeLine.isOn
    @State private var asks = ClaudeHooks.isOn
    var body: some View {
        Card {
            Switch("Notch", "notch", "On a screen without a camera notch, Ridgeline draws one.")
            Choice("Opens", "notchOpens", ["When I click it", "When I point at it"])
            Line(name: "Closes", note: "When the pointer leaves it. While you type, it waits.") { EmptyView() }
            Switch("Open with a shortcut", "notchKey", "From any app.", keys: "notch")
            Switch("Drag it down for a timer", "pullTimer", "Five minutes at a time, up to an hour. Let go to start.")
            Switch("Say when a long job is done", "sayDone", "An export, a download or a copy that took a while.")
        }
        if on {
            Card(title: "Panels, in order") {
                let picked: [Notch.Panel] = chosen(panels)
                ForEach(picked + Notch.Panel.picks.filter { !picked.contains($0) }, id: \.self) { panel in
                    let at = picked.firstIndex(of: panel)
                    Line(name: panel.name, note: about(panel)) {
                        Button { move(picked, at!, -1) } label: { Image(systemName: "chevron.up") }.disabled(at == nil || at == 0).accessibilityLabel("Move \(panel.name) earlier")
                        Button { move(picked, at!, 1) } label: { Image(systemName: "chevron.down") }.disabled(at == nil || at == picked.count - 1).accessibilityLabel("Move \(panel.name) later")
                        Toggle(panel.name, isOn: Binding { at != nil } set: { on in
                            let next = on ? picked + [panel] : picked.filter { $0 != panel }
                            if !next.isEmpty { panels = next.map(\.rawValue).joined(separator: ",") }
                        }).toggleStyle(.switch).labelsHidden()
                    }
                }
            }
            Card(title: "While it's closed") {
                Choice("Left of the camera", "notchLeft", Notch.Side.allCases.map(\.rawValue), menu: true)
                Choice("Right of the camera", "notchRight", Notch.Side.allCases.map(\.rawValue), menu: true)
                Switch("Say when a new song starts", "notchSongs")
                Switch("Names of videos in your browser", "notchPages", "Shows the video's name and the site's icon, such as YouTube's. macOS asks once whether Ridgeline may control your browser. Private windows in Chrome stay out of it.")
                Switch("Lyrics", "notchLyrics", "One line at a time under the open song. Ridgeline looks them up on lrclib.net by song and artist.")
            }
            Card(title: "Look") {
                Shade("Accent", "notchColor", ["#ffe3b8", "#9cc8ff", "#a9e8cf", "#f3b7b4"])
                Amount("Roundness", "notchCorner", 8...28)
            }
            Card(title: "Dragging a file") { Switch("Offer AirDrop too", "dropSend", "Drop on the left half to keep or convert it, or the right half to send it.") }
            DueCard()
            Card(title: "Your iPhone") {
                Switch("Send things here with a finger", "phoneSync", "Pick photos or paste a link on Ridgeline's page on your phone, then drag them onto this Mac. It works while both are on the same Wi-Fi, and what you send isn't scrambled on the way, so use it on Wi-Fi you trust.")
                Line(name: "Connect a phone", note: "Opens the notch with a code for its camera.") { Button("Show the Code") { NSApp.sendAction(Selector(("showPhone")), to: nil, from: nil) } }
                Line(name: "Forget connected phones", note: "They need to scan a new code.") { Button("Forget") { NSApp.sendAction(Selector(("forgetPhones")), to: nil, from: nil) } }
            }
            Leagues()
            Card(title: "Claude Code") {
                Line(name: "Answer its questions here", note: "Adds a few lines to Claude Code's settings, and takes them out when you turn this off. Nothing is ever allowed without you. If Ridgeline is closed or you don't answer, Claude asks in its own window as usual.") {
                    Toggle("Answer its questions here", isOn: $asks).toggleStyle(.switch).labelsHidden().onChange(of: asks) { _, on in if !ClaudeHooks.set(on) { asks = ClaudeHooks.isOn }; Prefs.store.set(on, forKey: "claudeAsks") } // the change is what starts or stops listening
                }
            }
            Card(title: "Claude limits") {
                Line(name: "Read them from Claude Code", note: "Adds one line to Claude Code's settings, and takes it out when you turn this off. A status line you already have keeps working. Limits refresh after each reply in Terminal.") {
                    Toggle("Read them from Claude Code", isOn: $claude).toggleStyle(.switch).labelsHidden().onChange(of: claude) { _, on in if !ClaudeLine.set(on) { claude = ClaudeLine.isOn } }
                }
            }
        }
        Button("Reset the Notch") { Prefs.start.keys.filter { $0.hasPrefix("notch") }.forEach(Prefs.store.removeObject) }
    }
    private func move(_ picked: [Notch.Panel], _ at: Int, _ by: Int) {
        var next = picked
        next.swapAt(at, at + by)
        panels = next.map(\.rawValue).joined(separator: ",")
    }
    private func about(_ panel: Notch.Panel) -> String {
        switch panel {
        case .now: "What's playing, with its cover, place and lyrics"
        case .todo: "Podium's list. What you add or check here changes in Podium too"
        case .claude: "How much of your plan is used"
        case .mirror: "Your camera, only while it's open"
        case .notes: "A scratchpad that saves as you type"
        case .apps: "Podium, Closet, Vantage and Claude"
        case .files: "Drop files on the notch to hold on to them"
        case .timer: "A countdown for speeches"
        case .day: "What's left on your calendar today"
        case .updates: "New versions of your other apps"
        case .translate: "Between languages, on this Mac"
        case .scores: "Your teams' games"
        case .wifi: "Finds what's wrong with your connection"
        case .phone: "Sends things to your phone, and has the code to send them back"
        case .due: "What's due, from your calendar and Gmail"
        case .settings, .find, .leave: "" // never in the list
        }
    }
}

private struct ToolsPage: View {
    @AppStorage("installImages") private var installs = true
    var body: some View {
        Card(title: "Hold Command") {
            Switch("Show the app's shortcuts", "holdKeys", "For as long as you hold it. Needs Accessibility permission.")
            Amount("Seconds before it shows", "holdSeconds", 0.4...1.5)
        }
        Card(title: "Notes that stay with an app") {
            Switch("Notes for apps", "stickies", "A note that shows only while you're in that app.")
            Switch("Open with a shortcut", "stickyKey", keys: "sticky")
        }
        Card(title: "Downloads") {
            Switch("Install apps from DMGs", "installImages", "Opens a downloaded DMG, copies its app to Applications and ejects it. Apps macOS doesn't trust, and installers with extra steps, open normally instead.")
            if installs { Switch("Then put the DMG in the Trash", "installBins") }
        }
        Card(title: "Microphone") {
            Switch("Turn it off and on in any call", "micKey", "A red light in the notch means nobody can hear you.", keys: "mic")
            Switch("Show when an app is listening", "micLight")
        }
        Card(title: "Keyboard and clipboard") {
            Switch("Hold ⌘Q to quit", "safeQuit", "So a slip next to ⌘W doesn't close an app.")
            Switch("Take trackers off links I copy", "cleanLinks", "Such as utm_source, and the part that says who shared it.")
            Switch("Empty the clipboard after 5 minutes", "clipClears")
            Switch("Turn the mouse wheel the other way", "wheelFlip", "Only a mouse with a wheel. Your trackpad stays as it is.")
        }
        Card(title: "Snippets") {
            Switch("Type a short word for a long one", "snippets", "Needs Accessibility permission. Never works in password boxes, and nothing you type is kept.")
            SnippetList()
        }
        Card(title: "Apps you aren't using") {
            Switch("Smart sleep", "drowse", "After 30 minutes in the background, an app gets only the processor time nobody else wants. It keeps running, so unsaved work is safe. Apps playing sound, calling or downloading are left alone.")
            Switch("Offer to quit big ones", "drowseOffer", "When memory runs low and one hasn't been used for hours. You press Quit, and it still asks about unsaved work.")
            AppChooser(name: "Never slow these", key: "drowseNever")
            Switch("Quit an app when its last window closes", "quitEmpty")
            AppChooser(name: "Except these", key: "quitNever")
            Line(name: "What opens with your Mac") { Button("Open") { NSApp.sendAction(Selector(("openStartup")), to: nil, from: nil) } }
            Line(name: "Uninstall an app", note: "And what it left behind.") { Button("Open") { NSApp.sendAction(Selector(("openRemover")), to: nil, from: nil) } }
        }
        Card(title: "Cleaning mode") {
            Line(name: "Turn off the keyboard to wipe it", note: "Needs Accessibility permission. Your trackpad and the power key keep working.") { Button("Start") { NSApp.sendAction(Selector(("cleanKeys")), to: nil, from: nil) } }
            MinutesLine()
        }
    }
    private struct MinutesLine: View {
        @AppStorage("cleanMinutes") private var minutes = 2.0
        var body: some View { Line(name: "Turn back on by itself after") { Stepper("\(Int(minutes)) \(minutes == 1 ? "minute" : "minutes")", value: $minutes, in: 1...10).monospacedDigit() } }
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
            Line(name: "Quit Ridgeline", note: "Puts Apple's Dock, widgets and picture back.") { Button("Quit") { NSApp.terminate(nil) } }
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

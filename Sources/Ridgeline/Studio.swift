import RidgelineCore
import SwiftUI
import UniformTypeIdentifiers

/// The editor: what you can add, or everything about the widget you picked.
struct Studio: View {
    @ObservedObject var home: HomeScreen
    var body: some View {
        let tile = home.tiles.first { $0.id == home.picked }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if tile != nil { Button { home.picked = nil } label: { Image(systemName: "chevron.left").font(.system(size: 15, weight: .medium)).frame(width: 28, height: 34).contentShape(Rectangle()) }.accessibilityLabel("All widgets") }
                Text(tile?.kind ?? "Widgets").font(.system(size: 26, weight: .light))
                Spacer()
                if home.canUndo { Button { home.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 34, height: 34).contentShape(Rectangle()) }.accessibilityLabel("Undo").help("Undo") }
                Button("Done") { home.finish() }.buttonStyle(Pill(fill: warm, ink: ink))
            }
            .padding(EdgeInsets(top: 22, leading: 24, bottom: 14, trailing: 20))
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) { if let tile { Changes(home: home, tile: tile) } else { gallery } }
                    .padding(EdgeInsets(top: 6, leading: 24, bottom: 26, trailing: 24)).frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(home.picked) // each widget starts at its top
        }
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.black))
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var gallery: some View {
        Group {
            Text("Click one to add it. Drag a widget to move it, and click it to change it.").foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true)
            ForEach(TileKind.groups, id: \.name) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.name).foregroundStyle(quiet)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], alignment: .leading, spacing: 2) {
                        ForEach(group.kinds, id: \.self) { kind in
                            Button { home.add(kind) } label: { HStack(spacing: 11) { Image(systemName: kind.icon).font(.system(size: 16)).frame(width: 24); Text(kind.rawValue).lineLimit(1); Spacer(minLength: 0) }.frame(height: 38).contentShape(Rectangle()) }
                                .accessibilityHint("Adds it to the desktop")
                        }
                    }
                }
            }
            Button("Start over with the first widgets") { home.startOver() }.foregroundStyle(quiet)
        }
    }
}

private struct Changes: View {
    let home: HomeScreen, tile: Tile
    var body: some View {
        section("What it shows", tile.sort?.options ?? [])
        VStack(alignment: .leading, spacing: 12) {
            Text("Size").foregroundStyle(quiet)
            row("Size") { slide(0.5...4, tile.scale) { value in home.change(tile.id, "scale") { $0.scale = value } } }
            row("Width") { slide(90...1200, tile.width) { value in home.change(tile.id, "width") { $0.width = value } } }
        }
        section("How it looks", TileKind.looks.filter { [.photo, .site].contains(tile.sort) ? !["ink", "accent", "font", "weight", "align"].contains($0.key) : true })
        Button("Use this look on every widget") { home.dressAll(like: tile.id) }.foregroundStyle(warm)
        HStack(spacing: 10) {
            Button("Make a Copy") { home.copy(tile.id) }.buttonStyle(Pill())
            Button("Remove") { home.remove(tile.id) }.buttonStyle(Pill())
        }
    }

    @ViewBuilder private func section(_ name: String, _ options: [TileOption]) -> some View {
        if !options.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(name).foregroundStyle(quiet)
                ForEach(options.filter { one in one.only.map { tile.text($0.key) == $0.value } ?? true }, id: \.key) { one in
                    VStack(alignment: .leading, spacing: 4) { control(one); if !one.note.isEmpty { Text(one.note).font(.system(size: 11)).foregroundStyle(quiet) } }
                }
            }
        }
    }
    private func row<V: View>(_ name: String, @ViewBuilder _ control: () -> V) -> some View { HStack(spacing: 12) { Text(name).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 6); control() }.frame(minHeight: 28) }
    private func slide(_ range: ClosedRange<Double>, _ value: Double, _ set: @escaping (Double) -> Void) -> some View { Slider(value: Binding { min(max(value, range.lowerBound), range.upperBound) } set: { set($0) }, in: range) { EmptyView() }.labelsHidden().controlSize(.small).frame(width: 170) }
    private func save(_ key: String, _ value: String) { home.set(tile.id, key, value) }

    @ViewBuilder private func control(_ one: TileOption) -> some View {
        let now = tile.text(one.key)
        switch one.field {
        case .toggle: row(one.name) { Toggle(one.name, isOn: Binding { now == "on" } set: { save(one.key, $0 ? "on" : "off") }).toggleStyle(.switch).controlSize(.small).labelsHidden() }
        case .choice(let all): row(one.name) { Picker(one.name, selection: Binding { all.contains(now) ? now : all[0] } set: { save(one.key, $0) }) { ForEach(all, id: \.self) { Text($0) } }.labelsHidden().fixedSize() }
        case .count(let range): row(one.name) { Stepper(value: Binding { min(max(Int(now) ?? range.lowerBound, range.lowerBound), range.upperBound) } set: { save(one.key, "\($0)") }, in: range) { Text(now).monospacedDigit() } }
        case .part(let range): row(one.name) { slide(range, Double(now) ?? range.lowerBound) { save(one.key, "\($0)") } }
        case .line(let hint): row(one.name) { Typed(words: now, hint: hint) { save(one.key, $0) }.id(tile.id + one.key).frame(width: 190) }
        case .text(let hint):
            VStack(alignment: .leading, spacing: 6) {
                Text(one.name)
                TextField(one.name, text: Binding { now } set: { save(one.key, $0) }, prompt: Text(hint), axis: .vertical).lineLimit(3...12).textFieldStyle(.plain).labelsHidden().padding(10).background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.1)))
            }
        case .date: row(one.name) { DatePicker(one.name, selection: Binding { CountdownDay.read(now) ?? Date() } set: { save(one.key, CountdownDay.write($0)) }, displayedComponents: .date).labelsHidden().onAppear { if now.isEmpty { save(one.key, CountdownDay.write(Date())) } } }
        case .color: row(one.name) { colors(one, now) }
        case .app: row(one.name) { Button { pick([.application], many: false) { if let id = $0.first.flatMap({ Bundle(url: $0)?.bundleIdentifier }) { save(one.key, id) } } } label: { HStack { if let icon = appIcon(now) { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }; Text("Choose…") } }.buttonStyle(Pill()) }
        case .files: files(one, now)
        case .photo: row(one.name) { Button("Choose…") { pick([.image], many: false) { if let name = $0.first.flatMap(TilePhotos.keep) { save(one.key, name) } } }.buttonStyle(Pill()) }
        case .site:
            let url = siteAddress(tile.text("address"))
            row(one.name) { Button(now.isEmpty ? "Choose…" : "Change…") { if let url { SitePicker.shared.open(url) { save(one.key, $0) } } }.buttonStyle(Pill()).disabled(url == nil).opacity(url == nil ? 0.4 : 1) }
        }
    }

    private func colors(_ one: TileOption, _ now: String) -> some View {
        HStack(spacing: 7) {
            ForEach(one.key == "backColor" ? ["#1d3148", "#2d2440", "#3b2a22", "#e9e4da"] : one.key == "ink" ? ["#e6eaf0", "#ffffff", "#ffe3b8", "#14181f"] : ["#ffe3b8", "#ffb454", "#7fd6ae", "#8fc1ff"], id: \.self) { hex in
                Button { save(one.key, hex) } label: { Circle().fill(Color(nsColor: NSColor(hex: hex))).frame(width: 18, height: 18).padding(3).overlay(Circle().strokeBorder(.white, lineWidth: now == hex ? 1.5 : 0)) }.accessibilityLabel("Color \(hex)")
            }
            ColorPicker(one.name, selection: Binding { Color(nsColor: NSColor(hex: now)) } set: { color in
                guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
                save(one.key, String(format: "#%02x%02x%02x", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded())))
            }, supportsOpacity: false).labelsHidden()
        }
    }

    private func files(_ one: TileOption, _ now: String) -> some View {
        let all = now.split(separator: "\n").map(String.init)
        return VStack(alignment: .leading, spacing: 8) {
            Text(one.name)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 34))], alignment: .leading, spacing: 8) {
                ForEach(all, id: \.self) { path in
                    Button { save(one.key, all.filter { $0 != path }.joined(separator: "\n")) } label: { Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 30, height: 30) }.help("Click to take it out").accessibilityLabel("Take out \((path as NSString).lastPathComponent)")
                }
            }
            Button("Add…") { pick([], many: true) { found in save(one.key, (all + found.map(\.path).filter { !all.contains($0) }).joined(separator: "\n")) } }.buttonStyle(Pill())
        }
    }

    private func pick(_ types: [UTType], many: Bool, _ then: ([URL]) -> Void) {
        let open = NSOpenPanel()
        open.level = .modalPanel
        open.allowedContentTypes = types
        open.allowsMultipleSelection = many
        open.canChooseDirectories = types.isEmpty
        if types != [.image] { open.directoryURL = URL(fileURLWithPath: "/Applications") }
        NSApp.activate(ignoringOtherApps: true)
        if open.runModal() == .OK { then(open.urls) }
    }
}

/// A short line, saved when you press Return or leave it, so a half-typed website isn't loaded.
private struct Typed: View {
    @State var words: String
    let hint: String, save: (String) -> Void
    @FocusState private var here: Bool
    var body: some View {
        TextField(hint, text: $words, prompt: Text(hint)).textFieldStyle(.plain).labelsHidden().focused($here).padding(.horizontal, 10).frame(height: 30).background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.1)))
            .onSubmit { save(words) }.onChange(of: here) { _, on in if !on { save(words) } }.onDisappear { save(words) }
    }
}

enum CountdownDay {
    private static let day: DateFormatter = { let one = DateFormatter(); one.locale = Locale(identifier: "en_US_POSIX"); one.dateFormat = "yyyy-MM-dd"; return one }()
    static func read(_ text: String) -> Date? { day.date(from: text) }
    static func write(_ date: Date) -> String { day.string(from: date) }
}

import RidgelineCore
import SwiftUI

/// A panel that grows out of the top right corner, for notifications and for controls.
@MainActor final class Corner: ObservableObject {
    /// Black covers the bar and shows the time again. The other two start behind the bar, so its icons stay where they are.
    enum Look { case black, clear, fade }
    @Published fileprivate(set) var isOpen = false
    private let look: () -> Look, content: (Corner) -> AnyView
    private var panel: KeyPanel?, monitor: Any?, leaving: DispatchWorkItem?
    static let width: CGFloat = 464
    static let still = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private final class CenterPanel: KeyPanel {
        var leave: () -> Void = {}
        override func cancelOperation(_ sender: Any?) { leave() }
        override func constrainFrameRect(_ frame: NSRect, to _: NSScreen?) -> NSRect { frame }
    }

    init(look: @escaping () -> Look, content: @escaping (Corner) -> AnyView) { (self.look, self.content) = (look, content) }

    func toggle() { isOpen ? close() : open() }

    private func open() {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.screens.first else { return }
        leaving?.cancel()
        panel?.orderOut(nil)
        let look = look(), side: CGFloat = look == .fade ? 760 : Self.width + 40
        let most = min(880, screen.frame.height - 40), tall = look == .fade ? screen.frame.height : most, next = CenterPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        next.isReleasedWhenClosed = false
        next.level = look == .black ? .popUpMenu : NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        next.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        next.backgroundColor = .clear
        next.isOpaque = false
        next.hasShadow = false
        next.hidesOnDeactivate = false
        next.leave = { [weak self] in self?.close() }
        next.contentView = ClickThroughHost(rootView: CornerView(corner: self, look: look, content: content(self), bar: max(screen.frame.maxY - screen.visibleFrame.maxY, 24), most: most - 22)
            .font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain).environment(\.colorScheme, .dark).tint(warm))
        next.setFrame(NSRect(x: screen.frame.maxX - side, y: screen.frame.maxY - tall, width: side, height: tall), display: true)
        next.makeKeyAndOrderFront(nil)
        panel = next
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
        DispatchQueue.main.async { [weak self] in self?.isOpen = true } // the window is drawn before anything in it moves
    }

    func close() {
        guard isOpen, let last = panel else { return }
        isOpen = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        let work = DispatchWorkItem { [weak self] in last.orderOut(nil); last.contentView = nil; if self?.panel === last { self?.panel = nil } }
        leaving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (Self.still() ? 0 : 0.6), execute: work)
    }
}

/// Everything from one person, or from one app.
private struct Sender: Identifiable, Equatable {
    let id: String, name: String, app: String, isPerson: Bool, items: [Library.Notice] // newest first

    static func all(_ notices: [Library.Notice]) -> [Sender] {
        var found: [String: [Library.Notice]] = [:], order: [String] = []
        for one in notices {
            let person = one.app.caseInsensitiveCompare("com.apple.MobileSMS") == .orderedSame && !one.title.isEmpty, id = person ? "person \(one.title)" : one.app.lowercased()
            if found[id] == nil { order.append(id) }
            found[id, default: []].append(one)
        }
        let rows = order.map { id -> Sender in
            let items = found[id]!, person = id.hasPrefix("person ")
            return Sender(id: id, name: person ? items[0].title : appName(items[0].app), app: items[0].app, isPerson: person, items: items)
        }
        return rows.filter(\.isPerson) + rows.filter { !$0.isPerson }
    }
    private static var names: [String: String] = [:]
    private static func appName(_ id: String) -> String {
        if let name = names[id] { return name }
        let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? "macOS"
        names[id] = name
        return name
    }
    /// The same color for the same person every time.
    var tint: Color { Color(nsColor: NSColor(hex: ["#7d5a4b", "#4d6b57", "#4c5f86", "#7a5270", "#6b6540", "#3f6a72"][name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 6])) }
    func line(_ one: Library.Notice) -> String { isPerson || one.title.isEmpty ? one.words : one.words.isEmpty ? one.title : "\(one.title): \(one.words)" }
}

/// Solid black from the corner, with a round corner at the bottom left and small curves where it meets the edges of the screen.
private struct CornerShape: Shape {
    var wide: CGFloat, tall: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(wide, tall) } set { (wide, tall) = (newValue.first, newValue.second) } }
    func path(in rect: CGRect) -> Path {
        let h = max(tall, 0), r = min(28, h / 2), f = min(9, h / 4), left = rect.maxX - wide, right = rect.maxX
        guard h >= 1 else { return Path() }
        return Path { p in
            p.move(to: CGPoint(x: left - f, y: 0))
            p.addQuadCurve(to: CGPoint(x: left, y: f), control: CGPoint(x: left, y: 0))
            p.addLine(to: CGPoint(x: left, y: h - r))
            p.addQuadCurve(to: CGPoint(x: left + r, y: h), control: CGPoint(x: left, y: h))
            p.addLine(to: CGPoint(x: right - f, y: h))
            p.addQuadCurve(to: CGPoint(x: right, y: h + f), control: CGPoint(x: right, y: h))
            p.addLine(to: CGPoint(x: right, y: 0))
            p.closeSubpath()
        }
    }
}

private struct TallKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct CornerView: View {
    @ObservedObject var corner: Corner
    let look: Corner.Look, content: AnyView, bar: CGFloat, most: CGFloat
    @State private var wide: CGFloat = 130
    @State private var tall: CGFloat = 0
    @State private var high: CGFloat = 200

    var body: some View {
        let shape = CornerShape(wide: wide, tall: tall)
        ZStack(alignment: .topTrailing) {
            Group {
                switch look {
                case .black: shape.fill(.black)
                case .clear: ZStack { Frost(tint: 0.5); LinearGradient(colors: [Color(nsColor: NSColor(hex: "#141e30")).opacity(0.22), Color(nsColor: NSColor(hex: "#0c1422")).opacity(0.34)], startPoint: .top, endPoint: .bottom) }.mask { shape }
                case .fade:
                    let dark = Color(nsColor: NSColor(hex: "#04080f"))
                    LinearGradient(stops: [.init(color: dark.opacity(0), location: 0), .init(color: dark.opacity(0.9), location: 0.34), .init(color: dark.opacity(0.96), location: 1)], startPoint: .leading, endPoint: .trailing)
                        .opacity(corner.isOpen ? 1 : 0).animation(.easeOut(duration: 0.3), value: corner.isOpen)
                }
            }
            .accessibilityHidden(true)
            ScrollView(showsIndicators: false) {
                content.background(GeometryReader { Color.clear.preference(key: TallKey.self, value: $0.size.height) })
            }
            .scrollDisabled(high + 58 <= most)
            .frame(width: 400, height: max(min(high, most - 58), 0))
            .padding(EdgeInsets(top: max(44, bar + 12), leading: 0, bottom: 0, trailing: 32))
            .mask(alignment: .topTrailing) { shape }
            if look == .black { // the bar's own time is under the shape, so it's drawn again here
                Text(Date().formatted(.dateTime.weekday(.abbreviated).day()) + "  " + Date().formatted(date: .omitted, time: .shortened)).fontWeight(.medium).monospacedDigit()
                    .frame(height: bar).padding(.trailing, 18).contentShape(Rectangle()).onTapGesture { corner.close() }
                    .opacity(corner.isOpen ? 1 : 0).animation(.easeOut(duration: corner.isOpen ? 0.2 : 0.1), value: corner.isOpen)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .onPreferenceChange(TallKey.self) { next in MainActor.assumeIsolated { high = next; if corner.isOpen { fit() } } }
        .onChange(of: corner.isOpen) { _, _ in fit() }
        .accessibilityAction(.escape) { corner.close() }
    }

    private func fit() {
        let open = corner.isOpen, to: (CGFloat, CGFloat) = open ? (Corner.width, min(high + 58, most)) : (130, 0)
        guard !Corner.still() else { (wide, tall) = to; return }
        withAnimation(.interpolatingSpring(stiffness: open ? 230 : 300, damping: open ? 24 : 34)) { wide = to.0 }
        withAnimation(.interpolatingSpring(stiffness: open ? 170 : 260, damping: open ? 21 : 32)) { tall = to.1 }
    }

}

extension View {
    /// Each part of a corner panel drops into place a moment after the one above it.
    @MainActor func drops(_ at: Int, _ open: Bool) -> some View {
        let still = Corner.still()
        return opacity(open ? 1 : 0).offset(y: open || still ? 0 : -22)
            .animation(still ? nil : open ? .timingCurve(0.2, 0.9, 0.3, 1, duration: 0.5).delay(0.09 + 0.04 * Double(min(at, 11))) : .easeOut(duration: 0.12), value: open)
    }
}

/// Everything that came in, by who it's from.
struct CenterView: View {
    @ObservedObject var center: Corner
    @ObservedObject var notices: Notices
    @ObservedObject var model: Model
    @State private var opened: String?
    @State private var month = false
    @AppStorage("quietUntil") private var quiet = 0.0

    private func drop<V: View>(_ at: Int, _ view: V) -> some View { view.drops(at, center.isOpen) }

    var body: some View {
        let rows = Sender.all(notices.all), hushed = quiet > Date().timeIntervalSinceReferenceDate
        return VStack(alignment: .leading, spacing: 0) {
            drop(0, HStack(alignment: .lastTextBaseline) {
                Text(Date().formatted(.dateTime.weekday(.wide))).font(.system(size: 44, weight: .ultraLight)).tracking(-1.3)
                Spacer()
                Button(Date().formatted(.dateTime.month(.wide).day())) { withAnimation(.easeOut(duration: 0.3)) { month.toggle() } }.font(.system(size: 15)).foregroundStyle(month ? warm : quietInk).help("Show the month")
            })
            Group {
                if !notices.allowed || !Prefs.on("notices") {
                    drop(1, VStack(alignment: .leading, spacing: 12) {
                        Text(Prefs.on("notices") ? "macOS keeps notifications private until you turn on Full Disk Access for Ridgeline. They never leave this Mac." : "Notifications are off in Ridgeline's settings.").foregroundStyle(quietInk).fixedSize(horizontal: false, vertical: true)
                        if Prefs.on("notices") { Button("Open System Settings") { Library.askForIt(); center.close() }.fontWeight(.semibold).foregroundStyle(warm).frame(height: 32) }
                    }.padding(.vertical, 8))
                } else if rows.isEmpty {
                    drop(1, Text("Nothing is waiting for you").font(.system(size: 20, weight: .light)).padding(.vertical, 14))
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { at, row in
                    drop(at + 1, SenderRow(row: row, isOpen: opened == row.id, notices: notices, close: center.close) {
                        withAnimation(.timingCurve(0.3, 0.8, 0.3, 1, duration: 0.38)) { opened = opened == row.id ? nil : row.id }
                    })
                    .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity)))
                }
            }
            .padding(.top, 0)
            let coming = model.coming.prefix(2)
            if month {
                DayView(model: model).frame(width: 400, alignment: .leading).padding(.top, 20)
            } else if !coming.isEmpty {
                drop(rows.count + 2, VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(coming.enumerated()), id: \.offset) { at, item in
                        HStack(spacing: 14) {
                            Text(item.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(at == 0 ? warm : quietInk).monospacedDigit().frame(width: 70, alignment: .leading)
                            Text(item.title).lineLimit(1)
                            Spacer(minLength: 0)
                            if let link = item.link { Button("Join") { NSWorkspace.shared.open(link); center.close() }.fontWeight(.semibold).foregroundStyle(warm) }
                        }
                        .font(.system(size: 15)).padding(.vertical, 7).padding(.horizontal, 2)
                    }
                }.padding(.top, 18))
            }
            drop(rows.count + 3, HStack {
                Button { quiet = hushed ? 0 : Date().addingTimeInterval(3600).timeIntervalSinceReferenceDate } label: {
                    Label(hushed ? "Quiet until \(Date(timeIntervalSinceReferenceDate: quiet).formatted(date: .omitted, time: .shortened))" : "Quiet for an hour", systemImage: hushed ? "moon.fill" : "moon").frame(height: 44).contentShape(Rectangle())
                }
                .foregroundStyle(hushed ? warm : bright).help("Ridgeline stops showing new ones under the notch. Your Mac's own Focus doesn't change.")
                Spacer()
                if notices.canUndo || !rows.isEmpty {
                    Button(notices.canUndo ? "Undo" : "Clear all") { withAnimation(.easeOut(duration: 0.3)) { notices.canUndo ? notices.undo() : notices.clear(rows.flatMap(\.items)) } }.fontWeight(.medium).frame(height: 44)
                }
            }.padding(.top, 8))
        }
        .onChange(of: center.isOpen) { _, open in if open { opened = nil; month = false; notices.forget() } }
    }
}
let quietInk = Color(nsColor: NSColor(hex: "#c3ccd8"))

private struct SenderRow: View {
    let row: Sender, isOpen: Bool, notices: Notices, close: () -> Void, press: () -> Void
    @State private var over = false
    @State private var slide: CGFloat = 0
    @State private var draft = ""
    @State private var sent = ""
    @State private var trouble = ""
    @State private var sending = false
    private static let words = Color(nsColor: NSColor(hex: "#dbe2ec"))

    var body: some View {
        let newest = row.items[0], today = Calendar.current.isDateInToday(newest.date)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if row.isPerson { Text(row.name.prefix(1).uppercased()).font(.system(size: 16, weight: .medium)).frame(width: 40, height: 40).background(Circle().fill(row.tint)) }
                    else if let icon = appIcon(row.app) { Image(nsImage: icon).resizable().frame(width: 34, height: 34) } else { Image(systemName: "bell").font(.system(size: 17)).frame(width: 34, height: 34) }
                }
                .frame(width: 40).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        if row.items.count > 1, !isOpen { Text("\(row.items.count)").fontWeight(.medium).foregroundStyle(warm) }
                    }
                    Text(row.line(newest)).font(.system(size: 15)).foregroundStyle(Self.words).lineLimit(isOpen ? nil : 1).fixedSize(horizontal: false, vertical: isOpen).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                ZStack(alignment: .topTrailing) {
                    Text(newest.date.formatted(date: today ? .omitted : .abbreviated, time: today ? .shortened : .omitted)).foregroundStyle(quietInk).monospacedDigit().opacity(over ? 0 : 1)
                    Button(action: clear) { Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).frame(width: 32, height: 24).contentShape(Rectangle()) }.opacity(over ? 1 : 0).accessibilityLabel("Clear \(row.name)")
                }
                .animation(.easeOut(duration: 0.15), value: over)
            }
            .padding(.vertical, 9).padding(.horizontal, 2)
            .frame(minHeight: row.isPerson ? 60 : 54, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture(perform: press)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
            if isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(row.items.dropFirst().prefix(12)) { Text(row.line($0)).foregroundStyle(Self.words).fixedSize(horizontal: false, vertical: true) }
                    if !sent.isEmpty { Text("You: \(sent)").foregroundStyle(warm).fixedSize(horizontal: false, vertical: true) }
                    if row.isPerson {
                        HStack {
                            TextField("Reply to \(row.name)", text: $draft, prompt: Text("Reply to \(row.name)").foregroundStyle(quietInk)).textFieldStyle(.plain).onSubmit(send)
                            Button("Send", action: send).fontWeight(.semibold).foregroundStyle(warm).disabled(sending || draft.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        .frame(height: 40).overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.35)).frame(height: 1) }
                        if !trouble.isEmpty { Text(trouble).font(.system(size: 13)).foregroundStyle(quietInk) }
                    } else {
                        Button("Open \(row.name)") { openID(row.app); clear(); close() }.fontWeight(.semibold).foregroundStyle(warm).frame(height: 36)
                    }
                }
                .font(.system(size: 15)).padding(EdgeInsets(top: 0, leading: 56, bottom: 12, trailing: 40))
                .transition(.opacity)
            }
        }
        .onHover { over = $0 }
        .offset(x: slide).opacity(1 - slide / 320)
        .gesture(DragGesture(minimumDistance: 6).onChanged { slide = max(0, $0.translation.width) }.onEnded { _ in if slide > 110 { clear() } else { withAnimation(.easeOut(duration: 0.3)) { slide = 0 } } })
        .accessibilityAction(named: "Clear", clear)
    }

    private func clear() { withAnimation(.easeOut(duration: 0.3)) { notices.clear(row.items) } }

    private func send() {
        let words = draft.trimmingCharacters(in: .whitespacesAndNewlines), newest = row.items[0].words, name = row.name
        guard !words.isEmpty, !sending else { return }
        sending = true
        Task {
            // The notice says who wrote, and Messages itself says which conversation that was. It only goes there when the words match.
            let texts = await Task.detached { Library.readMessages(limit: 60) }.value.filter { !$0.mine && !$0.guid.isEmpty }
            let to = texts.first { newest.contains($0.words.prefix(24)) && !$0.words.isEmpty && ($0.who == name || $0.chat == name || $0.address == name) }
            let ok: Bool = if let to { await Library.reply(words, to: to.guid) } else { false }
            sending = false
            if ok { (sent, draft, trouble) = (words, "", "") } else { trouble = "Messages didn't take it. Try it there instead." }
        }
    }
}

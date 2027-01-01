import AVFoundation
import RidgelineCore
import SwiftUI

struct NotchView: View {
    @ObservedObject var notch: Notch
    @ObservedObject var model: Model
    @ObservedObject var media: Media
    @ObservedObject var mic: Mic
    @ObservedObject var voice: Voice
    @ObservedObject var todos: Todos
    @AppStorage("notchColor") private var color = "#ffe3b8"
    @AppStorage("notchCorner") private var corner = 28.0
    @AppStorage("dim") private var dim = false
    @Environment(\.accessibilityReduceMotion) private var still
    // The shape on its way to its size, each side on its own spring.
    @State private var wide: CGFloat = 185
    @State private var tall: CGFloat = 32
    @State private var cover = Spot()
    @State private var coverShown = 0.0

    private var tint: Color { Outside.accent(color) }
    private struct Spot: Equatable { var x: CGFloat = 14, y: CGFloat = 6, side: CGFloat = 20 }

    var body: some View {
        let size = notch.size, shape = NotchShape(base: notch.cutout.height, corner: corner), spot = self.spot
        Color.black.frame(width: wide).frame(height: tall)
            .overlay(alignment: .top) { inside.frame(width: size.width, height: size.height, alignment: .top) } // at full size from the start, so the growing shape uncovers it
            .overlay(alignment: .topLeading) { picture }
            .overlay(alignment: .bottomLeading) { progress }
            .clipShape(shape)
            .background(shape.fill(.black)) // the same as the camera's own notch, with nothing around it, so the two are one shape
            .contentShape(Rectangle())
            .onTapGesture { if notch.open == nil, notch.question == nil, !voice.isActive { notch.toggle() } }
            .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .global).onChanged { notch.pull($0.translation.height) }.onEnded { _ in notch.letGo() })
            .onDrop(of: [.fileURL], delegate: NotchDrop(notch: notch))
            .whileHovered { over in notch.hovering = over; notch.hovered(over) }
            .onExitCommand { notch.close() }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .tint(tint)
            .accessibilityElement(children: .contain).accessibilityLabel("Notch").accessibilityAction { notch.toggle() }
            .onChange(of: size, initial: true) { old, new in
                guard old != new else { (wide, tall) = (new.width, new.height); return }
                let quick = notch.pull != nil, less = new.width < wide
                withAnimation(still ? .easeOut(duration: 0.15) : quick ? .interactiveSpring(response: 0.18, dampingFraction: 0.8) : .interpolatingSpring(stiffness: less ? 300 : 230, damping: less ? 34 : 24)) { wide = new.width }
                withAnimation(still ? .easeOut(duration: 0.15) : quick ? .interactiveSpring(response: 0.18, dampingFraction: 0.8) : .interpolatingSpring(stiffness: less ? 260 : 170, damping: less ? 32 : 21)) { tall = new.height }
            }
            .onChange(of: spot, initial: true) { _, next in
                if let next, coverShown < 0.05 { cover = next } else if let next { withAnimation(still ? .easeOut(duration: 0.15) : .interpolatingSpring(stiffness: 230, damping: 25)) { cover = next } }
                withAnimation(.easeOut(duration: 0.18)) { coverShown = next == nil ? 0 : 1 }
            }
    }

    // MARK: The song's cover, which is one picture that moves between the closed notch and the open one

    private var spot: Spot? {
        guard media.track != nil else { return nil }
        if notch.open == .now { return Spot(x: 32, y: notch.cutout.height + 66, side: 132) }
        if notch.open == nil, notch.notice?.icon == "cover", notch.level == nil, !voice.isActive { return Spot(x: 22, y: notch.cutout.height + 4, side: 44) }
        return notch.isIdle && notch.ear == nil && notch.kind("notchLeft") == .song && !notch.sides[0].isEmpty ? Spot(x: 14, y: (notch.cutout.height - 20) / 2, side: 20) : nil
    }

    private var picture: some View {
        Group {
            if let track = media.track {
                if let art = media.cover { if track.page == nil { Image(nsImage: art).resizable().scaledToFill() } else { Image(nsImage: art).resizable().scaledToFit() } }
                else if let icon = (track.player.flatMap(AppPicture.url) ?? track.app).map({ NSWorkspace.shared.icon(forFile: $0.path) }) { Image(nsImage: icon).resizable().scaledToFit() }
                else { Color.white.opacity(0.1).overlay { Image(systemName: "music.note") } }
            }
        }
        .frame(width: cover.side, height: cover.side).clipShape(RoundedRectangle(cornerRadius: cover.side < 30 ? 5 : cover.side < 60 ? 8 : 12))
        .contentShape(Rectangle()).onTapGesture { notch.open == .now ? media.open() : notch.toggle() }
        .opacity(coverShown).allowsHitTesting(coverShown > 0.5).offset(x: cover.x, y: cover.y)
        .accessibilityLabel("Open the player").accessibilityHidden(notch.open != .now)
    }

    /// A line along the bottom edge that runs out with the timer, or fills with a download.
    @ViewBuilder private var progress: some View {
        let inset: CGFloat = notch.open == nil ? 14 : 32
        if let load = notch.load, notch.isIdle, notch.ear?.words != "Leave" { line(load.part, inset) }
        else if let ends = notch.ends, notch.isIdle || notch.open == .timer {
            TimelineView(.periodic(from: .now, by: 1)) { time in line(ends.timeIntervalSince(time.date) / max(notch.whole, 1), inset).animation(.linear(duration: 1), value: time.date) }
        }
    }
    private func line(_ part: Double, _ inset: CGFloat) -> some View {
        Capsule().fill(tint).frame(width: max(wide - inset * 2, 0) * min(max(part, 0), 1), height: 3).padding(.leading, inset).accessibilityHidden(true)
    }

    // MARK: Inside

    @ViewBuilder private var inside: some View {
        let away = AnyTransition.asymmetric(insertion: .identity, removal: .opacity), top = notch.cutout.height
        ZStack(alignment: .top) {
            if let open = notch.open, open == .find || open == .leave {
                panel(open).environment(\.plainPills, true).padding(EdgeInsets(top: 10, leading: 28, bottom: 0, trailing: 28)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.top, top + (notch.byHand && open == .leave ? 48 : 0)).id(open).transition(away)
                if open == .leave, notch.byHand { row(open).padding(.top, top).transition(away) }
            } else if let open = notch.open {
                panel(open).padding(open == .settings ? EdgeInsets() : EdgeInsets(top: 10, leading: 32, bottom: 0, trailing: 32))
                    .environment(\.plainPills, open != .settings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.bottom, open == .settings ? 9 : 14).padding(.top, top + (open == .settings ? 54 : 48)).id(open).transition(away)
                Group { if let level = notch.level { LevelBar(level: level, tint: tint).padding(.horizontal, 32).frame(width: 560, height: 48).transition(away) } else { row(open).transition(away) } }
                    .padding(.top, top)
            } else if let pull = notch.pull {
                VStack(spacing: 0) {
                    Text("\(pulled(pull))").font(.system(size: 58, weight: .ultraLight)).monospacedDigit().contentTransition(.numericText())
                    Text("minutes").foregroundStyle(quiet)
                }
                .opacity(min(max((pull - 50) / 40, 0), 1)).fixedSize().padding(.bottom, 16).frame(maxHeight: .infinity, alignment: .bottom).transition(away)
            } else if let asking = notch.claude.asking {
                ClaudeQuestion(ask: asking.ask, tint: tint, answer: notch.claude.answer) { notch.claude.answer(nil); ClaudeHooks.app(around: asking.pid)?.activate() }.fall(1).padding(.top, top).transition(away)
            } else if let half = notch.dragging {
                DropHalves(air: half == .air, tint: tint).fall(1).padding(.top, top).transition(away)
            } else if let question = notch.question {
                AskLine(question: question, tint: tint, done: notch.answered).environment(\.plainPills, true).id(question.id).frame(maxHeight: .infinity).fall(1).padding(.top, top).transition(away)
            } else if let level = notch.level {
                LevelBar(level: level, tint: tint).padding(.horizontal, 24).frame(height: 40).fall(0).padding(.top, top).transition(away)
            } else if voice.isActive {
                HStack(spacing: 14) {
                    Beat(color: voice.isHearing ? tint : quiet, bars: 5, height: 24).id(voice.isHearing).frame(width: 44).accessibilityLabel(voice.isHearing ? "Listening" : "Answering")
                    Text(voice.words).font(.system(size: 15, weight: .medium)).lineSpacing(2).lineLimit(4).truncationMode(.head).frame(maxWidth: .infinity, alignment: .leading)
                    Button { voice.stop() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(quiet).frame(width: 30, height: 30).contentShape(Rectangle()) }.accessibilityLabel("Stop")
                }
                .padding(.horizontal, 20).padding(.bottom, 10).frame(maxHeight: .infinity).fall(1).padding(.top, top).transition(away)
            } else if let notice = notch.notice {
                HStack(spacing: 14) {
                    if notice.icon == "cover" { Color.clear.frame(width: 44) } else if notice.icon == "Claude" { AppPicture(name: "Claude", size: 34).frame(width: 44) } else if !notice.icon.isEmpty { Image(systemName: notice.icon).font(.system(size: 28, weight: .light)).frame(width: 44) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(notice.words).fontWeight(.semibold).lineLimit(notice.note.isEmpty ? 2 : 1)
                        if !notice.note.isEmpty { Text(notice.note).foregroundStyle(quiet).lineLimit(1) }
                    }
                    .font(.system(size: 15)).frame(maxWidth: .infinity, alignment: .leading)
                    if notice.icon == "cover" { Beat(color: tint) }
                    if let button = notice.button { Button(button) { notice.action?(); notch.hush() }.buttonStyle(Plain(tint: tint, strong: true)) }
                }
                .padding(.horizontal, 22).frame(height: 52).fall(1).padding(.top, top).id(notice.id).transition(away)
            } else { ears.frame(height: top).transition(away) }
        }
    }

    /// Every panel you turned on, in one row under the camera.
    private func row(_ open: Notch.Panel) -> some View {
        let all = notch.panels + [.settings]
        return HStack(spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.element) { at, item in
                if at > 0 { Spacer(minLength: 0) }
                nav(item.icon, item.name, lit: item == open) { notch.show(item) }
            }
        }
        .padding(.horizontal, 20).frame(width: 560)
        .overlay(alignment: .trailing) {
            if open == .settings { HStack(spacing: 0) { nav("circle.lefthalf.filled", "Dim the rest", lit: dim) { dim.toggle() }; nav("ladybug", "Report a bug", lit: false) { notch.report() } }.offset(x: 136) }
        }
        .fall(0)
    }
    private func nav(_ icon: String, _ name: String, lit: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 18, weight: .light)).frame(width: min(52, 520 / CGFloat(notch.panels.count + 1)), height: 48).contentShape(Rectangle()) }
            .buttonStyle(Lit(tint: tint, on: lit)).help(name).accessibilityLabel(name).accessibilityAddTraits(lit ? .isSelected : [])
    }

    // MARK: Beside the camera

    private var ears: some View {
        HStack {
            if let ear = notch.ear {
                HStack(spacing: 6) { if ear.icon.isEmpty { Text(ear.words).foregroundStyle(tint) } else { Image(systemName: ear.icon).foregroundStyle(tint); Text(ear.words).lineLimit(1) } }.frame(maxWidth: 110, alignment: .leading)
                Spacer()
                Text(ear.value)
            } else {
                let sides = notch.sides
                side("notchLeft", sides[0])
                Spacer()
                if notch.micSays {
                    Button { notch.flipMic() } label: {
                        Image(systemName: mic.muted ? "mic.slash.fill" : "mic.fill").foregroundStyle(Color(nsColor: NSColor(hex: mic.muted ? "#ff6e5c" : "#5bd98a"))).frame(width: 30, height: 24).contentShape(Rectangle())
                    }
                    .accessibilityLabel(mic.muted ? "Microphone off. Turn it on" : "Microphone on. Turn it off")
                } else if sides[1].isEmpty, !sides[0].isEmpty, notch.kind("notchLeft") == .song { Beat(color: tint) } else { side("notchRight", sides[1]) }
            }
        }
        .font(.system(size: 13, weight: .medium)).monospacedDigit().padding(.horizontal, 14)
    }

    @ViewBuilder private func side(_ key: String, _ words: String) -> some View {
        if !words.isEmpty {
            HStack(spacing: 5) {
                switch notch.kind(key) {
                case .song: if key == "notchLeft" { Color.clear.frame(width: 20, height: 20) } else { Beat(color: tint) }
                case .session, .week: AppPicture(name: "Claude", size: 15); Text(words)
                case .timer: Text(words).foregroundStyle(tint)
                case .weather: Image(systemName: WeatherCard.icon(model.peek?.code ?? 0)).foregroundStyle(tint); Text(words)
                case .processor: Image(systemName: "cpu").foregroundStyle(quiet); Text(words)
                case .memory: Image(systemName: "memorychip").foregroundStyle(quiet); Text(words)
                case .network: Image(systemName: "arrow.down").foregroundStyle(quiet); Text(words)
                default: Text(words)
                }
            }
            .fixedSize()
        }
    }

    // MARK: Panels

    @ViewBuilder private func panel(_ open: Notch.Panel) -> some View {
        switch open {
        case .now: MusicPanel(media: media, tint: tint)
        case .day: DayPanel(model: model, tint: tint)
        case .todo: TodoPanel(todos: todos, model: model, tint: tint)
        case .due: DuePanel(due: .shared, tint: tint)
        case .timer: TimerPanel(notch: notch, tint: tint)
        case .notes: NotesPanel(tint: tint, add: todos.add)
        case .files: FilesPanel(notch: notch, tint: tint)
        case .claude: ClaudePanel(limits: notch.limits, tint: tint)
        case .mirror: Mirror(tint: tint) { notch.objectWillChange.send() }
        case .apps: titled(open) { AppsPanel(notch: notch, model: model, tint: tint) }
        case .updates: titled(open) { UpdatesPanel(updates: notch.updates, tint: tint) }
        case .translate: titled(open) { TranslatePanel(start: notch.toTranslate, tint: tint).id(notch.toTranslate) }
        case .scores: titled(open) { ScoresPanel(scores: notch.scores, tint: tint) }
        case .wifi: titled(open) { WifiPanel(doctor: notch.doctor, tint: tint) }
        case .phone: titled(open) { PhonePanel(notch: notch, tint: tint) }
        case .settings: notch.settings().id(notch.page)
        case .find: if let launcher = notch.launcher { FindPanel(launcher: launcher, tint: tint) }
        case .leave: LeavePanel(trip: notch.trip, tint: tint) { notch.close() }
        }
    }
    private func titled<Content: View>(_ open: Notch.Panel, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { Heading(open.name).fall(1); content().fall(2) }
    }
}

/// Drops in from the camera when it first shows, each a little after the one above it.
private struct Fall: ViewModifier {
    let at: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.offset(y: shown || still ? 0 : -14).opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.5).delay(0.03 + 0.04 * Double(at))) { shown = true } }
    }
}
extension View { func fall(_ at: Int) -> some View { modifier(Fall(at: at)) } }

/// The big light words at the top of a panel.
struct Heading: View {
    let words: String
    init(_ words: String) { self.words = words }
    var body: some View { Text(words).font(.system(size: 44, weight: .thin)).tracking(-1.3).lineLimit(1).frame(height: 50).accessibilityAddTraits(.isHeader) }
}

/// Round at the bottom, more so as it grows, and curving out into the screen's edge at the top like the real one.
private struct NotchShape: Shape {
    let base: CGFloat, corner: CGFloat
    func path(in r: CGRect) -> Path {
        let grown = max(r.height - base, 0), round = min(grown < 8 ? 10 : min(28, 10 + (grown - 8) * 0.5), max(corner, 4)), flare = 7 + min(2, grown / 60)
        return Path { p in
            p.move(to: CGPoint(x: r.minX - flare, y: r.minY))
            p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: flare)
            p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.midX, y: r.maxY), radius: round)
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: round)
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX + flare, y: r.minY), radius: flare)
            p.closeSubpath()
        }
    }
}

/// Claude Code wants to do something. Nothing happens until you press a button.
private struct ClaudeQuestion: View {
    let ask: ClaudeAsk, tint: Color, answer: (Bool?) -> Void, open: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AppPicture(name: "Claude", size: 22)
                Text(ask.question).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 8)
                Text(ask.project).foregroundStyle(quiet).lineLimit(1)
            }
            Text(ask.detail).font(.system(size: 14, design: .monospaced)).lineLimit(2).truncationMode(.middle).help(ask.detail).padding(.top, 10)
            if !ask.about.isEmpty { Text(ask.about).foregroundStyle(quiet).lineLimit(1).padding(.top, 3) }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                Button("Allow") { answer(true) }.buttonStyle(Pill(fill: .white, ink: .black))
                Button("Don't Allow") { answer(false) }.buttonStyle(Pill())
                Spacer()
                Button("Open Claude", action: open).foregroundStyle(quiet).frame(height: 34)
            }
        }
        .padding(EdgeInsets(top: 10, leading: 26, bottom: 16, trailing: 26))
    }
}

private struct PlainPills: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var plainPills: Bool { get { self[PlainPills.self] } set { self[PlainPills.self] = newValue } } }

/// A rounded button. In the notch's panels it's only its words, in the accent color when it's the main one.
struct Pill: ButtonStyle {
    var fill = Color.white.opacity(0.12), ink = bright
    func makeBody(configuration: Configuration) -> some View { Look(fill: fill, ink: ink, label: configuration.label, pressed: configuration.isPressed) }
    private struct Look: View {
        let fill: Color, ink: Color, label: Configuration.Label, pressed: Bool
        @Environment(\.plainPills) private var plain
        var body: some View {
            if plain {
                let main = ink == Ridgeline.ink
                label.font(.system(size: 15, weight: main ? .semibold : .regular)).foregroundStyle(main ? fill : ink).lineLimit(1).frame(height: 34).padding(.trailing, 14).opacity(pressed ? 0.6 : 1).contentShape(Rectangle())
            } else {
                label.fontWeight(.medium).foregroundStyle(ink).lineLimit(1).padding(.horizontal, 15).frame(height: 34).background(Capsule().fill(fill)).opacity(pressed ? 0.7 : 1).contentShape(Capsule())
            }
        }
    }
}

/// Only its words.
struct Plain: ButtonStyle {
    let tint: Color
    var strong = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 15, weight: strong ? .semibold : .regular)).foregroundStyle(tint).lineLimit(1).fixedSize().frame(minHeight: 30).opacity(configuration.isPressed ? 0.6 : 1).contentShape(Rectangle())
    }
}

/// An icon that's gray until you point at it or it's the one that's open.
private struct Lit: ButtonStyle {
    let tint: Color, on: Bool
    @State private var over = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(on ? tint : over ? .white : Color(nsColor: NSColor(hex: "#b4bdc9"))).opacity(configuration.isPressed ? 0.6 : 1).onHover { over = $0 }.animation(.easeOut(duration: 0.15), value: over)
    }
}

let ink = Color(nsColor: NSColor(hex: "#14181f"))

/// An installed app's own icon.
struct AppPicture: View {
    let name: String, size: CGFloat
    @MainActor private static var found: [String: NSImage] = [:]
    static func url(_ name: String) -> URL? {
        ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications"].map { URL(fileURLWithPath: "\($0)/\(name).app") }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
    var body: some View {
        if let icon = Self.found[name] ?? Self.url(name).map({ NSWorkspace.shared.icon(forFile: $0.path) }) {
            Image(nsImage: icon).resizable().frame(width: size, height: size).accessibilityHidden(true).onAppear { Self.found[name] = icon }
        }
    }
}

/// Small bars that move with a song, or with a voice.
private struct Beat: View {
    let color: Color
    var bars = 4, height: CGFloat = 13
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var up = false
    var body: some View {
        HStack(spacing: height / 6) {
            ForEach(0..<bars, id: \.self) { i in
                Capsule().fill(color).frame(width: height / 5, height: height).scaleEffect(y: up ? 1 : 0.3)
                    .animation(still ? nil : .easeInOut(duration: 0.38 + 0.11 * Double((i * 3) % 5)).repeatForever(autoreverses: true), value: up)
            }
        }
        .onAppear { up = true }.accessibilityLabel("Playing")
    }
}

private struct Bar: View {
    let part: Double, tint: Color
    var body: some View {
        GeometryReader { area in
            Capsule().fill(.white.opacity(0.2)).overlay(alignment: .leading) { Capsule().fill(tint).frame(width: area.size.width * min(max(part, 0), 1)) }
        }
        .frame(height: 3)
    }
}

/// The cover is drawn by the notch itself, because it slides here from the closed notch.
private struct MusicPanel: View {
    @ObservedObject var media: Media
    let tint: Color
    var body: some View {
        if let track = media.track {
            TimelineView(.periodic(from: .now, by: 1)) { time in
                let at = media.played(time.date), line = media.lyrics.last { $0.at <= at + 0.3 }?.words ?? ""
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track.title).font(.system(size: 32, weight: .light)).tracking(-0.6).lineLimit(1).minimumScaleFactor(0.7).frame(height: 40)
                        Text(line.isEmpty ? track.artist : line).font(.system(size: 15)).foregroundStyle(line.isEmpty ? quiet : tint).lineLimit(1)
                    }
                    .fall(1)
                    if track.length > 0 {
                        HStack(spacing: 12) {
                            Text(clockText(at.rounded(.down)))
                            GeometryReader { area in Bar(part: at / track.length, tint: tint).frame(maxHeight: .infinity).contentShape(Rectangle()).onTapGesture { media.seek(to: $0.x / area.size.width) } }.frame(height: 24)
                            Text(clockText(track.length))
                        }
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(quiet).padding(.top, 8).fall(2)
                    }
                    HStack(spacing: 20) {
                        key("backward.end.fill", "Previous", 18) { media.press(.previous) }
                        key(track.playing ? "pause.fill" : "play.fill", track.playing ? "Pause" : "Play", 26) { media.press(.playPause) }
                        key("forward.end.fill", "Next", 18) { media.press(.next) }
                    }
                    .frame(maxWidth: .infinity).padding(.top, 10).fall(3)
                }
            }
            .padding(.top, 4).padding(.leading, 160)
            .onAppear(perform: dress).onChange(of: track.title) { dress() }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Heading("Nothing playing").fall(1)
                HStack(spacing: 26) { ForEach(["Spotify", "Music"].filter { AppPicture.url($0) != nil }, id: \.self) { name in Button("Open \(name)") { openApp(name) }.buttonStyle(Plain(tint: tint, strong: true)) } }.frame(height: 44).fall(2)
            }
        }
    }
    private func dress() { media.dress(); media.findLyrics() }
    private func key(_ icon: String, _ name: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: size)).frame(width: 52, height: 44).contentShape(Rectangle()) }.accessibilityLabel(name)
    }
}

private struct ClaudePanel: View {
    let limits: ClaudeLimits?, tint: Color
    @State private var on = ClaudeLine.isOn
    @State private var failed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let limits, let first = limits.session ?? limits.week {
                HStack(alignment: .bottom, spacing: 14) {
                    Text("\(Int(first.used(at: Date()).rounded()))%").font(.system(size: 72, weight: .thin)).tracking(-2.9).monospacedDigit().frame(height: 76)
                    VStack(alignment: .leading, spacing: 2) { Text(limits.session == nil ? "of this week" : "of this session"); Text(ends(first)).foregroundStyle(quiet) }.padding(.bottom, 11)
                    Spacer()
                    Button("Open Claude") { openApp("Claude") }.buttonStyle(Plain(tint: tint, strong: true)).padding(.bottom, 8)
                }
                .fall(1)
                Bar(part: first.used(at: Date()) / 100, tint: tint).padding(.top, 14).fall(2)
                if limits.session != nil, let week = limits.week { HStack { Text("\(Int(week.used(at: Date()).rounded()))% of this week"); Spacer(); Text(ends(week)).foregroundStyle(quiet) }.padding(.top, 16).fall(3) }
            } else {
                Heading("Claude").fall(1)
                Text(on ? "Your limits show up after Claude Code's next reply in Terminal." : failed ? "Claude Code's settings file couldn't be read, so nothing was changed." : "See how much of your plan is used, straight from Claude Code.").foregroundStyle(quiet).padding(.top, 6).fall(2)
                HStack(spacing: 26) {
                    if !on { Button("Connect Claude Code") { failed = !ClaudeLine.set(true); on = ClaudeLine.isOn }.buttonStyle(Plain(tint: tint, strong: true)) }
                    Button("Open Claude") { openApp("Claude") }.buttonStyle(Plain(tint: on ? tint : quiet, strong: on))
                }
                .frame(height: 44).padding(.top, 6).fall(3)
            }
        }
        .font(.system(size: 15))
    }
    private func ends(_ window: ClaudeLimits.Window) -> String {
        window.resets <= Date() ? "started over" : "starts over " + (Calendar.current.isDateInToday(window.resets) ? "at " + window.resets.formatted(date: .omitted, time: .shortened) : window.resets.formatted(.dateTime.weekday(.wide)))
    }
}

private struct DayPanel: View {
    @ObservedObject var model: Model
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline) {
                Heading(Date().formatted(.dateTime.weekday(.wide)))
                Spacer()
                if let peek = model.peek { Text("\(model.degrees(peek.now)) and \(WeatherCard.words(peek.code).lowercased())").font(.system(size: 15)).foregroundStyle(quiet) }
            }
            .fall(1)
            VStack(alignment: .leading, spacing: 0) {
                if model.coming.isEmpty { Text("Nothing else today").foregroundStyle(quiet).frame(height: 34).fall(2) }
                ForEach(Array(model.coming.prefix(3).enumerated()), id: \.offset) { at, item in
                    HStack(spacing: 0) {
                        Text(item.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(at == 0 ? tint : quiet).monospacedDigit().frame(width: 92, alignment: .leading)
                        Text(item.title).lineLimit(1)
                        Spacer(minLength: 12)
                        if let link = item.link { Button("Join") { NSWorkspace.shared.open(link) }.buttonStyle(Plain(tint: tint, strong: true)) }
                    }
                    .frame(height: 34).fall(at + 2)
                }
            }
            .font(.system(size: 15)).padding(.top, 12)
        }
    }
}

private struct TimerPanel: View {
    @ObservedObject var notch: Notch
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in Text(clockText(notch.left)).font(.system(size: 92, weight: .thin)).tracking(-3.6).monospacedDigit() }.frame(height: 104)
                Spacer()
                Button(notch.ends == nil ? "Start" : "Pause") { notch.runTimer() }.buttonStyle(Pill(fill: tint, ink: ink)).environment(\.plainPills, false)
            }
            .padding(.top, -4).fall(1)
            HStack(spacing: 8) {
                ForEach([3, 5, 8, 10], id: \.self) { m in
                    let on = Int(notch.whole) == m * 60
                    Button { notch.setTimer(Double(m) * 60) } label: { Text("\(m)").font(.system(size: 17, weight: on ? .semibold : .regular)).foregroundStyle(on ? tint : bright).frame(width: 48, height: 44).contentShape(Rectangle()) }.accessibilityLabel("\(m) minutes").accessibilityAddTraits(on ? .isSelected : [])
                }
                Text("minutes").font(.system(size: 15)).foregroundStyle(quiet)
                Spacer()
                Button("One more minute") { notch.setTimer(max(notch.left, 0) + 60) }.buttonStyle(Plain(tint: quiet))
            }
            .padding(.leading, -14).fall(2)
        }
    }
}

/// How loud or bright it is, filling up from left to right.
private struct LevelBar: View {
    let level: Notch.Level, tint: Color
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: level.bright ? "sun.max" : level.off ? "speaker.slash" : level.part < 0.34 ? "speaker.wave.1" : level.part < 0.67 ? "speaker.wave.2" : "speaker.wave.3").font(.system(size: 17, weight: .light)).frame(width: 24, alignment: .leading)
            GeometryReader { area in
                Capsule().fill(.white.opacity(0.2)).overlay(alignment: .leading) { Capsule().fill(tint).frame(width: level.off ? 0 : max(area.size.width * level.part, 5)) }
            }
            .frame(height: 5)
            Text("\(level.off ? 0 : Int((level.part * 100).rounded()))").font(.system(size: 17, weight: .light)).monospacedDigit().contentTransition(.numericText()).frame(width: 32, alignment: .trailing)
        }
        .accessibilityHidden(true)
    }
}

/// You, the way a mirror shows you. The camera is only on while this can be seen.
struct Mirror: View {
    let tint: Color, changed: () -> Void
    @State private var allowed = AVCaptureDevice.authorizationStatus(for: .video)
    static var allowed: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized }
    var body: some View {
        if allowed == .authorized {
            Camera().accessibilityLabel("You, in the mirror").clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(alignment: .bottomTrailing) { Button("Open FaceTime") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/FaceTime.app")) }.buttonStyle(Pill(fill: .black.opacity(0.5))).environment(\.plainPills, false).padding(12) }
                .padding(.bottom, 12).fall(1)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Heading("Mirror").fall(1)
                Text(allowed == .notDetermined ? "Check how you look before a call." : "Ridgeline needs the camera for this.").font(.system(size: 15)).foregroundStyle(quiet).padding(.top, 6).fall(2)
                Button("Turn on the camera") {
                    if allowed == .notDetermined { AVCaptureDevice.requestAccess(for: .video) { _ in DispatchQueue.main.async { allowed = AVCaptureDevice.authorizationStatus(for: .video); changed() } } }
                    else { Permissions.ask(.camera) }
                }
                .buttonStyle(Plain(tint: tint, strong: true)).padding(.top, 14).fall(3)
            }
        }
    }

    private struct Camera: NSViewRepresentable {
        func makeNSView(context: Context) -> Glass { Glass() }
        func updateNSView(_ view: Glass, context: Context) {}
        static func dismantleNSView(_ view: Glass, coordinator: ()) { view.stop() }
    }
    private final class Glass: NSView {
        private let session = AVCaptureSession(), line = DispatchQueue(label: "mirror")
        init() {
            super.init(frame: .zero)
            guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
            session.addInput(input)
            let picture = AVCaptureVideoPreviewLayer(session: session)
            picture.videoGravity = .resizeAspectFill
            if let connection = picture.connection, connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
            layer = picture
            wantsLayer = true
            line.async { [session] in session.startRunning() }
        }
        required init?(coder: NSCoder) { nil }
        func stop() { line.async { [session] in session.stopRunning() } }
    }
}

/// Saved as you type.
enum Notes {
    static let file = Model.support.appendingPathComponent("Ridgeline/notes.json")
    struct Page: Codable, Equatable { var name: String, text: String }
    /// The page that's open in the notch.
    static var current: String { let all = read(); return all.isEmpty ? "" : all[min(max(Prefs.store.integer(forKey: "notePage"), 0), all.count - 1)].text }
    static func read() -> [Page] { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Page].self, from: $0) } ?? [Page(name: "Notes", text: ""), Page(name: "Ideas", text: "")] }
    static func save(_ pages: [Page]) -> Bool {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? JSONEncoder().encode(pages).write(to: file, options: .atomic)) != nil
    }
    static let written = Notification.Name("RidgelineNoteWritten")
    private static func change(_ edit: (inout String) -> Void) {
        var pages = read()
        guard !pages.isEmpty else { return }
        edit(&pages[0].text)
        if save(pages) { NotificationCenter.default.post(name: written, object: nil) }
    }
    /// Adds to the end of the first page.
    static func add(_ words: String) { change { $0 += words } }
    static func takeBack() { change { if !$0.isEmpty { $0.removeLast() } } }
    /// Starts a spoken note on a line of its own.
    static var opener: String? { read().first.flatMap { $0.text.isEmpty || $0.text.hasSuffix("\n") ? nil : "\n" } }
}

private struct NotesPanel: View {
    let tint: Color, add: (String) -> Void
    @State private var pages = Notes.read()
    @State private var said = "" // only when there's something to say
    @State private var naming = false
    @AppStorage("notePage") private var page = 0
    @FocusState private var typing: Bool

    private var at: Int { min(max(page, 0), pages.count - 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 22) {
                ScrollView(.horizontal) {
                    HStack(spacing: 22) {
                        ForEach(Array(pages.enumerated()), id: \.offset) { index, item in
                            Group {
                                if naming, index == at {
                                    TextField("Name", text: Binding { pages[at].name } set: { pages[at].name = $0; save() }).textFieldStyle(.plain).frame(width: 150).onSubmit { naming = false }
                                } else {
                                    Button(item.name.isEmpty ? "Untitled" : item.name) { if index == at { naming = true } else { page = index; naming = false } }.foregroundStyle(index == at ? bright : Color(nsColor: NSColor(hex: "#99a4b2"))).help(index == at ? "Click again to rename" : "")
                                }
                            }
                            .font(.system(size: 26, weight: .light)).tracking(-0.5).lineLimit(1).frame(height: 44)
                        }
                    }
                }
                .scrollIndicators(.never)
                Button { pages.append(.init(name: "New note", text: "")); page = pages.count - 1; save() } label: { Image(systemName: "plus").font(.system(size: 17, weight: .light)).frame(width: 30, height: 44).contentShape(Rectangle()) }.accessibilityLabel("New note").foregroundStyle(quiet)
                Menu { more } label: { Image(systemName: "ellipsis").font(.system(size: 17, weight: .light)).frame(width: 30, height: 44).contentShape(Rectangle()) }.menuStyle(.button).menuIndicator(.hidden).fixedSize().foregroundStyle(quiet).accessibilityLabel("More")
            }
            .fall(1)
            TextEditor(text: Binding { pages[at].text } set: { pages[at].text = $0; save() }).font(.system(size: 15)).lineSpacing(5).scrollContentBackground(.hidden).scrollIndicators(.never).padding(.leading, -5).focused($typing)
                .overlay(alignment: .topLeading) { if pages[at].text.isEmpty { Text("Type anything").font(.system(size: 15)).foregroundStyle(quiet).allowsHitTesting(false) } }
                .overlay(alignment: .bottomTrailing) { if !said.isEmpty { Text(said).foregroundStyle(quiet).padding(.vertical, 2).padding(.leading, 8).background(.black) } }.fall(2)
        }
        .onAppear { typing = true }
        .onReceive(NotificationCenter.default.publisher(for: Notes.written)) { _ in pages = Notes.read() }
    }

    @ViewBuilder private var more: some View {
        Button("Copy") { copy(pages[at].text); said = "Copied" }
        Button("Send the whole note to Claude") { ask(pages[at].text) }
        Menu("Send one line") {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Menu(line.count > 48 ? line.prefix(47) + "…" : line) {
                    Button("Ask Claude") { ask(line) }
                    Button("Add to Podium's to-dos") { add(line) }
                }
            }
        }
        Button("Rename") { naming = true }
        if pages.count > 1 { Button("Delete") { remove() } }
    }

    private var lines: [String] { pages[at].text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.suffix(20) }
    private func save() { said = Notes.save(pages) ? "" : "Couldn't save" }

    private func remove() {
        copy(pages[at].text) // so a slip can be pasted back
        pages.remove(at: at)
        page = 0
        save()
        said = "Deleted. The words are on your clipboard"
    }
    private func copy(_ words: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(words, forType: .string)
    }
    /// Opens a new chat with the note typed in. Nothing is sent until you press Return there.
    private func ask(_ words: String) {
        var url = URLComponents(string: AppPicture.url("Claude") == nil ? "https://claude.ai/new" : "claude://claude.ai/new")!
        url.queryItems = [URLQueryItem(name: "q", value: words)]
        if let url = url.url { NSWorkspace.shared.open(url) }
    }
}

private struct AppsPanel: View {
    @ObservedObject var notch: Notch
    @ObservedObject var model: Model
    let tint: Color
    var body: some View {
        VStack(spacing: 0) {
            row("Podium", model.podium?.focusStart != nil ? "Focusing on \(model.podium?.focusLabel ?? "")" : model.podium?.tasks.first ?? "Nothing left today") {
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in Text(clockText(notch.left)).monospacedDigit().font(.system(size: 17, weight: .medium)) }
                Button(notch.ends == nil ? "Speech Timer" : "Pause") { notch.runTimer() }.buttonStyle(Pill(fill: tint, ink: ink))
            }
            row("Closet", model.outfit?.pieces.map(\.name).joined(separator: ", ") ?? "Add clothes for an outfit") {
                if model.outfit != nil { Button("Another") { model.anotherOutfit() }.buttonStyle(Pill()) }
            }
            row("Vantage", notch.voice.wakeWord ? "Say “Hey Vantage”, or press \(Shortcuts.keys("talk").shown)" : "Press \(Shortcuts.keys("talk").shown) and ask") { Button("Talk") { notch.voice.assistant.wake() }.buttonStyle(Pill()) }
            row("Claude", notch.limits?.session.map { "\(Int($0.used(at: Date()).rounded()))% of this session used" } ?? "Ask about anything") { EmptyView() }
        }
    }
    private func row<Buttons: View>(_ name: String, _ words: String, @ViewBuilder _ buttons: () -> Buttons) -> some View {
        HStack(spacing: 14) {
            Button { openApp(name) } label: {
                HStack(spacing: 14) {
                    AppPicture(name: name, size: 30).frame(width: 30)
                    VStack(alignment: .leading, spacing: 1) { Text(name).fontWeight(.semibold); Text(words).foregroundStyle(quiet).lineLimit(1) }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .help("Open \(name)")
            buttons()
        }
        .frame(height: 48)
    }
}

private struct FilesPanel: View {
    @ObservedObject var notch: Notch
    let tint: Color
    @State private var picked: Set<URL> = []
    /// The ones you picked, or all of them.
    private var chosenFiles: [URL] { picked.isDisjoint(with: notch.files) ? notch.files : notch.files.filter(picked.contains) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if notch.files.isEmpty {
                Text("Drop files here to hold on to them").font(.system(size: 20, weight: .light)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).fall(1)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 22) {
                        ForEach(notch.files, id: \.self) { file in
                            VStack(spacing: 9) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().frame(width: 84, height: 84)
                                Text(file.lastPathComponent).font(.system(size: 13)).lineLimit(1).truncationMode(.middle).frame(width: 108).foregroundStyle(picked.contains(file) ? tint : bright)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { NSWorkspace.shared.open(file) }
                            .onTapGesture { if picked.remove(file) == nil { picked.insert(file) } }
                            .onDrag { NSItemProvider(object: file as NSURL) }
                            .contextMenu {
                                Button("Open") { NSWorkspace.shared.open(file) }
                                Button("Show in Finder") { Files.reveal([file]) }
                                Button("Let Go") { notch.drop(file) }
                            }
                            .accessibilityElement(children: .combine).accessibilityAddTraits(picked.contains(file) ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }
                .scrollIndicators(.never).padding(.top, 10).fall(1)
                HStack(spacing: 26) {
                    Button(picked.isDisjoint(with: notch.files) ? "AirDrop all" : "AirDrop \(chosenFiles.count)") { airDrop(chosenFiles) }.buttonStyle(Plain(tint: tint, strong: true))
                    Menu(notch.converting ? "Converting…" : "Convert") {
                        ForEach(Converter.choices(chosenFiles), id: \.self) { ext in Button("To \(ext.uppercased())") { notch.convert(chosenFiles, to: ext) } }
                    }
                    .menuStyle(.button).buttonStyle(Plain(tint: bright)).menuIndicator(.hidden).fixedSize().disabled(notch.converting)
                    Button("Clear") { notch.drop(nil) }.buttonStyle(Plain(tint: quiet))
                }
                .frame(height: 44).fall(2)
            }
        }
    }
}

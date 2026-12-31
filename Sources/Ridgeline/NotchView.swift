import AVFoundation
import RidgelineCore
import SwiftUI

struct NotchView: View {
    @ObservedObject var notch: Notch
    @ObservedObject var model: Model
    @ObservedObject var media: Media
    @ObservedObject var mic: Mic
    @ObservedObject var voice: Voice
    @AppStorage("notchColor") private var color = "#ffe3b8"
    @AppStorage("notchCorner") private var corner = 28.0
    @AppStorage("dim") private var dim = false
    @State private var over = false

    private var tint: Color { Outside.accent(color) }

    var body: some View {
        let size = notch.size, round = notch.open == nil ? min(notch.level != nil || notch.dragging != nil || notch.question != nil || notch.pull != nil || notch.claude.asking != nil ? 28 : voice.isActive ? 24 : notch.notice == nil ? 11 : 20, corner) : corner
        let shape = NotchShape(round: round, flare: notch.open == nil ? 6 : 14)
        VStack(spacing: 0) {
            Color.clear.frame(height: notch.cutout.height).overlay { top }
            if let open = notch.open {
                // Laid out at full size from the start, so the growing shape uncovers it.
                panel(open).padding(open == .settings ? EdgeInsets() : EdgeInsets(top: 14, leading: 28, bottom: 8, trailing: 28)).frame(width: notch.across).frame(maxHeight: .infinity, alignment: .top)
                    .transition(.asymmetric(insertion: .modifier(active: Unveil(part: 0), identity: Unveil(part: 1)), removal: .opacity.animation(.easeOut(duration: 0.12))))
            } else if let pull = notch.pull {
                VStack(spacing: 0) {
                    Text("\(pulled(pull))").font(.system(size: 58, weight: .ultraLight)).monospacedDigit().contentTransition(.numericText())
                    Text("minutes").foregroundStyle(quiet)
                }
                .opacity(min(max((pull - 50) / 40, 0), 1)).fixedSize().padding(.bottom, 16).frame(maxHeight: .infinity, alignment: .bottom).transition(.opacity.animation(.easeOut(duration: 0.12)))
            } else if let asking = notch.claude.asking {
                ClaudeQuestion(ask: asking.ask, tint: tint, answer: notch.claude.answer) { notch.claude.answer(nil); ClaudeHooks.app(around: asking.pid)?.activate() }.transition(.modifier(active: Unveil(part: 0), identity: Unveil(part: 1)))
            } else if let half = notch.dragging {
                DropHalves(air: half == .air, tint: tint).transition(.opacity)
            } else if let question = notch.question {
                AskLine(question: question, tint: tint, done: notch.answered).id(question.id).frame(maxHeight: .infinity).transition(.opacity)
            } else if let level = notch.level {
                LevelBar(level: level, tint: tint).padding(.horizontal, 24).frame(maxHeight: .infinity).transition(.modifier(active: Unveil(part: 0), identity: Unveil(part: 1)))
            } else if voice.isActive {
                HStack(spacing: 16) {
                    Beat(color: voice.isHearing ? tint : quiet).id(voice.isHearing).accessibilityLabel(voice.isHearing ? "Listening" : "Answering")
                    Text(voice.words).font(.system(size: 14, weight: .medium)).lineSpacing(3).lineLimit(4).truncationMode(.head).frame(maxWidth: .infinity, alignment: .leading)
                    Button { voice.stop() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(quiet).frame(width: 30, height: 30).contentShape(Rectangle()) }.accessibilityLabel("Stop")
                }
                .padding(.leading, 24).padding(.trailing, 14).frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
            } else if let notice = notch.notice {
                HStack(spacing: 14) {
                    Text(notice.words).fontWeight(.medium).lineLimit(1)
                    if let button = notice.button {
                        Spacer(minLength: 0)
                        Button(button) { notice.action?(); notch.hush() }.fontWeight(.semibold).foregroundStyle(tint)
                    }
                }
                .padding(.horizontal, 20).frame(height: 40).transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .overlay(alignment: .bottom) { if notch.open != nil, let level = notch.level { LevelBar(level: level, tint: tint).padding(.horizontal, 18).frame(width: 260, height: 38).background(Capsule().fill(.black)).padding(.bottom, 8).transition(.opacity) } }
        .clipShape(shape)
        .overlay { if let ends = notch.ends, notch.open == nil, notch.pull == nil { Rim(shape: NotchShape(round: round, flare: 6, whole: false), ends: ends, all: notch.whole, tint: tint) } }
        .background(shape.fill(.black)) // the same as the camera's own notch, with nothing around it, so the two are one shape
        .contentShape(Rectangle())
        .onTapGesture { if notch.open == nil, notch.question == nil, !voice.isActive { notch.toggle() } }
        .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .global).onChanged { notch.pull($0.translation.height) }.onEnded { _ in notch.letGo() })
        .onDrop(of: [.fileURL], delegate: NotchDrop(notch: notch))
        .whileHovered { over = $0; notch.hovered($0) }
        .onExitCommand { notch.close() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .tint(tint)
        .accessibilityElement(children: .contain).accessibilityLabel("Notch").accessibilityAction { notch.toggle() }
    }

    // MARK: Beside the camera

    @ViewBuilder private var top: some View {
        if let open = notch.open {
            let all = notch.panels, half = min((all.count + 4) / 2, all.count) // three more buttons sit at the right end
            HStack(spacing: 0) {
                HStack(spacing: 0) { ForEach(all.prefix(half), id: \.self) { tab($0, open) }; Spacer(minLength: 0) }
                Color.clear.frame(width: notch.cutout.width)
                HStack(spacing: 0) { Spacer(minLength: 0); ForEach(all.dropFirst(half), id: \.self) { tab($0, open) }; extra("circle.lefthalf.filled", "Dim the rest", lit: dim) { dim.toggle() }; extra("ladybug", "Report a bug", lit: false) { notch.report() }; tab(.settings, open) }
            }
            .padding(.horizontal, 16).frame(width: notch.across).transition(.opacity)
        } else {
            let sides = notch.sides
            HStack {
                side("notchLeft", sides[0])
                Spacer()
                if notch.micSays {
                    Button { notch.flipMic() } label: {
                        Image(systemName: mic.muted ? "mic.slash.fill" : "mic.fill").font(.system(size: 13)).foregroundStyle(Color(nsColor: NSColor(hex: mic.muted ? "#ff6e5c" : "#5bd98a"))).frame(width: 30, height: 24).contentShape(Rectangle())
                    }
                    .accessibilityLabel(mic.muted ? "Microphone off. Turn it on" : "Microphone on. Turn it off")
                } else { side("notchRight", sides[1]) }
            }
            .font(.system(size: 12, weight: .medium)).monospacedDigit().padding(.horizontal, 14)
        }
    }

    private func extra(_ icon: String, _ name: String, lit: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 13)).foregroundStyle(lit ? tint : quiet).padding(.horizontal, 5).frame(maxHeight: .infinity).contentShape(Rectangle()) }
            .help(name).accessibilityLabel(name).accessibilityAddTraits(lit ? .isSelected : [])
    }

    private func tab(_ item: Notch.Panel, _ open: Notch.Panel) -> some View {
        Button { notch.show(item) } label: {
            // Up to five are words. More than that become symbols, and only the open one says its name.
            let many = notch.panels.count > 5
            HStack(spacing: 6) {
                if many || item == .settings { Image(systemName: item.icon).font(.system(size: 13)) }
                if !many && item != .settings || item == open { Text(item.rawValue).fontWeight(.medium).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(item == open ? tint : quiet).padding(.horizontal, many ? 5 : 9).frame(maxHeight: .infinity).contentShape(Rectangle())
        }
        .help(item.rawValue).accessibilityLabel(item.rawValue)
        .accessibilityAddTraits(item == open ? .isSelected : [])
    }

    @ViewBuilder private func side(_ key: String, _ words: String) -> some View {
        if !words.isEmpty {
            HStack(spacing: 5) {
                if let load = notch.load {
                    if key == "notchLeft" { Image(systemName: "arrow.down").foregroundStyle(tint).accessibilityLabel("Downloading \(load.name)") } else { Text(words).foregroundStyle(tint) }
                } else { switch notch.kind(key) {
                case .song: Beat(color: tint)
                case .session, .week: AppPicture(name: "Claude", size: 15); Text(words)
                case .timer: Text(words).foregroundStyle(tint)
                case .weather: Image(systemName: WeatherCard.icon(model.peek?.code ?? 0)).foregroundStyle(tint); Text(words)
                case .processor: Image(systemName: "cpu").foregroundStyle(quiet); Text(words)
                case .memory: Image(systemName: "memorychip").foregroundStyle(quiet); Text(words)
                case .network: Image(systemName: "arrow.down").foregroundStyle(quiet); Text(words)
                default: Text(words)
                } }
            }
            .fixedSize()
        }
    }

    // MARK: Panels

    @ViewBuilder private func panel(_ open: Notch.Panel) -> some View {
        switch open {
        case .now:
            HStack(alignment: .top, spacing: 36) {
                ForEach(["notchCardA", "notchCardB"], id: \.self) { key in
                    card(Notch.Card(rawValue: Prefs.text(key)) ?? .music).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case .mirror: Mirror(tint: tint)
        case .notes: NotesPanel(tint: tint)
        case .apps: AppsPanel(notch: notch, model: model, tint: tint)
        case .files: FilesPanel(notch: notch)
        case .timer: TimerCard(notch: notch, tint: tint).frame(maxWidth: .infinity)
        case .day: DayCard(model: model, rows: 6)
        case .updates: UpdatesPanel(updates: notch.updates, tint: tint)
        case .translate: TranslatePanel(start: notch.toTranslate, tint: tint).id(notch.toTranslate)
        case .scores: ScoresPanel(scores: notch.scores, tint: tint)
        case .wifi: WifiPanel(doctor: notch.doctor, tint: tint)
        case .phone: PhonePanel(notch: notch, tint: tint)
        case .settings: notch.settings().id(notch.page)
        }
    }

    @ViewBuilder private func card(_ card: Notch.Card) -> some View {
        switch card {
        case .music: MusicCard(media: media, tint: tint)
        case .claude: ClaudeCard(limits: notch.limits, tint: tint)
        case .podium: PodiumCard(model: model, tint: tint)
        case .closet: ClosetCard(model: model)
        case .day: DayCard(model: model, rows: 4)
        case .timer: TimerCard(notch: notch, tint: tint)
        case .weather: WeatherCard(model: model, tint: tint)
        }
    }
}

/// Comes into focus as the notch grows around it.
private struct Unveil: ViewModifier {
    let part: Double
    func body(content: Content) -> some View { content.opacity(part).blur(radius: 9 * (1 - part)).scaleEffect(0.94 + 0.06 * part, anchor: .top) }
}

/// Round at the bottom, and curving out into the screen's edge at the top like the real one.
private struct NotchShape: Shape {
    var round: CGFloat, flare: CGFloat, whole = true
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(round, flare) } set { (round, flare) = (newValue.first, newValue.second) } }
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX - flare, y: r.minY))
            p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: flare)
            p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.midX, y: r.maxY), radius: round)
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: round)
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX + flare, y: r.minY), radius: flare)
            if whole { p.closeSubpath() }
        }
    }
}

/// A line of light along the notch's edge that runs out with the timer.
private struct Rim: View {
    let shape: NotchShape, ends: Date, all: Double, tint: Color
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            shape.trim(from: 0, to: min(max(ends.timeIntervalSince(time.date) / max(all, 1), 0), 1)).stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .shadow(color: tint.opacity(0.8), radius: 4).animation(.linear(duration: 1), value: time.date)
        }
        .accessibilityHidden(true)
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

struct Pill: ButtonStyle {
    var fill = Color.white.opacity(0.12), ink = bright
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.fontWeight(.medium).foregroundStyle(ink).lineLimit(1).padding(.horizontal, 15).frame(height: 34).background(Capsule().fill(fill))
            .opacity(configuration.isPressed ? 0.7 : 1).contentShape(Capsule())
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

/// Three small bars that move with a song.
private struct Beat: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var up = false
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Capsule().fill(color).frame(width: 3, height: 13).scaleEffect(y: up ? 1 : 0.3)
                    .animation(still ? nil : .easeInOut(duration: 0.42 + 0.13 * Double(i)).repeatForever(autoreverses: true), value: up)
            }
        }
        .onAppear { up = true }.accessibilityLabel("Playing")
    }
}

private struct Bar: View {
    let part: Double, tint: Color
    var body: some View {
        GeometryReader { area in
            Capsule().fill(.white.opacity(0.18)).overlay(alignment: .leading) { Capsule().fill(tint).frame(width: area.size.width * min(max(part, 0), 1)) }
        }
        .frame(height: 3)
    }
}

private struct MusicCard: View {
    @ObservedObject var media: Media
    let tint: Color
    var body: some View {
        if let track = media.track {
            HStack(alignment: .top, spacing: 18) {
                Group {
                    if let art = media.art, track.player == "Spotify" { Image(nsImage: art).resizable().scaledToFill() }
                    else if let icon = (track.player.flatMap(AppPicture.url) ?? track.app).map({ NSWorkspace.shared.icon(forFile: $0.path) }) { Image(nsImage: icon).resizable().scaledToFit() }
                    else { Color.white.opacity(0.1) }
                }
                .frame(width: 118, height: 118).clipShape(RoundedRectangle(cornerRadius: 12)).onTapGesture { media.open() }.accessibilityLabel("Open the player")
                TimelineView(.periodic(from: .now, by: 1)) { time in
                    let at = media.played(time.date), line = media.lyrics.last { $0.at <= at + 0.3 }?.words ?? ""
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                        Text(line.isEmpty ? track.artist : line).foregroundStyle(line.isEmpty ? quiet : tint).lineLimit(1).padding(.top, 2)
                        if track.length > 0 {
                            GeometryReader { area in
                                Bar(part: at / track.length, tint: tint).frame(maxHeight: .infinity).contentShape(Rectangle()).onTapGesture { media.seek(to: $0.x / area.size.width) }
                            }
                            .frame(height: 20).padding(.top, 8)
                            HStack { Text(clockText(at.rounded(.down))); Spacer(); Text(clockText(track.length)) }.font(.system(size: 12)).monospacedDigit().foregroundStyle(quiet)
                        }
                        HStack(spacing: 10) {
                            key("backward.end.fill", "Previous", 14) { media.press(.previous) }
                            key(track.playing ? "pause.fill" : "play.fill", track.playing ? "Pause" : "Play", 20) { media.press(.playPause) }
                            key("forward.end.fill", "Next", 14) { media.press(.next) }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .onAppear(perform: dress).onChange(of: track.title) { dress() }
        } else { Text("Nothing is playing").foregroundStyle(quiet) }
    }
    private func dress() { media.dress(); media.findLyrics() }
    private func key(_ icon: String, _ name: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: size)).frame(width: 40, height: 38).contentShape(Rectangle()) }.accessibilityLabel(name)
    }
}

private struct ClaudeCard: View {
    let limits: ClaudeLimits?, tint: Color
    @State private var on = ClaudeLine.isOn
    @State private var failed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { openApp("Claude") } label: { HStack(spacing: 9) { AppPicture(name: "Claude", size: 22); Text("Claude").font(.system(size: 17, weight: .semibold)) } }
            if let limits {
                if let session = limits.session { row("This session", session, "at \(session.resets.formatted(date: .omitted, time: .shortened))") }
                if let week = limits.week { row("This week", week, week.resets.formatted(.dateTime.weekday(.wide))) }
            } else if on {
                Text("Your limits show up after Claude Code's next reply in Terminal.").foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(failed ? "Claude Code's settings file couldn't be read, so nothing was changed." : "See how much of your plan is used, straight from Claude Code.").foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true)
                Button("Connect Claude Code") { failed = !ClaudeLine.set(true); on = ClaudeLine.isOn }.buttonStyle(Pill())
            }
        }
    }
    private func row(_ name: String, _ window: ClaudeLimits.Window, _ resets: String) -> some View {
        let used = window.used(at: Date())
        return VStack(alignment: .leading, spacing: 5) {
            HStack { Text(name).fontWeight(.medium); Spacer(); Text("\(Text("\(Int(used.rounded()))%").fontWeight(.semibold)) \(Text("used").foregroundStyle(quiet))") }
            Bar(part: used / 100, tint: tint)
            Text(window.resets > Date() ? "Starts over \(resets)" : "Started over").font(.system(size: 12)).foregroundStyle(quiet)
        }
    }
}

private struct PodiumCard: View {
    @ObservedObject var model: Model
    let tint: Color
    var body: some View {
        Button { openApp("Podium") } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 9) { AppPicture(name: "Podium", size: 22); Text("Podium").font(.system(size: 17, weight: .semibold)) }
                if let p = model.podium {
                    if let name = p.tournament { Text("\(p.daysAway) \(p.daysAway == 1 ? "day" : "days") to \(name)").lineLimit(1) }
                    if p.goal > 0 { Bar(part: p.hours / p.goal, tint: tint); Text("\(p.hours.formatted(.number.precision(.fractionLength(0...1)))) of \(p.goal.formatted()) hours this week").foregroundStyle(quiet) }
                    ForEach(Array(p.tasks.prefix(2).enumerated()), id: \.offset) { Text($0.element).lineLimit(1) }
                }
            }
            .contentShape(Rectangle())
        }
    }
}

private struct ClosetCard: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let outfit = model.outfit {
                Button { openApp("Closet") } label: {
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(outfit.pieces.prefix(4), id: \.photo) { piece in
                            if let image = NSImage(contentsOf: Model.closetPhotos.appendingPathComponent(piece.photo)) { Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 60, maxHeight: 96).accessibilityLabel(piece.name) }
                        }
                    }
                }
                HStack { Text(outfit.tomorrow ? "Tomorrow" : "Today").fontWeight(.semibold); Spacer(); Button("Another") { model.anotherOutfit() }.foregroundStyle(quiet) }
            } else { Text("Add clothes to Closet for an outfit").foregroundStyle(quiet) }
        }
    }
}

private struct DayCard: View {
    @ObservedObject var model: Model
    let rows: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.system(size: 17, weight: .semibold))
            if model.coming.isEmpty { Text("Nothing else today").foregroundStyle(quiet) }
            ForEach(Array(model.coming.prefix(rows).enumerated()), id: \.offset) { _, item in
                HStack(spacing: 14) { Text(item.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(quiet).monospacedDigit().frame(width: 70, alignment: .leading); Text(item.title).lineLimit(1) }
            }
        }
    }
}

private struct TimerCard: View {
    @ObservedObject var notch: Notch
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in Text(clockText(notch.left)).font(.system(size: 52, weight: .light)).monospacedDigit() }
                Button(notch.ends == nil ? "Start" : "Pause") { notch.runTimer() }.buttonStyle(Pill(fill: tint, ink: ink))
            }
            HStack(spacing: 6) {
                ForEach([3, 5, 8, 10], id: \.self) { m in Button("\(m)") { notch.setTimer(Double(m) * 60) }.buttonStyle(Pill()).accessibilityLabel("\(m) minutes") }
                Button("+1") { notch.setTimer(max(notch.left, 0) + 60) }.buttonStyle(Pill()).accessibilityLabel("Add a minute")
            }
        }
    }
}

/// How loud or bright it is, filling up from left to right.
private struct LevelBar: View {
    let level: Notch.Level, tint: Color
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: level.bright ? "sun.max.fill" : level.off ? "speaker.slash.fill" : level.part < 0.34 ? "speaker.wave.1.fill" : level.part < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill").font(.system(size: 13)).frame(width: 24, alignment: .leading)
            GeometryReader { area in
                Capsule().fill(.white.opacity(0.16)).overlay(alignment: .leading) { Capsule().fill(tint).frame(width: level.off ? 0 : max(area.size.width * level.part, 6)) }
            }
            .frame(height: 6)
        }
        .accessibilityHidden(true)
    }
}

/// You, the way a mirror shows you. The camera is only on while this can be seen.
private struct Mirror: View {
    let tint: Color
    @State private var allowed = AVCaptureDevice.authorizationStatus(for: .video)
    var body: some View {
        Group {
            if allowed == .authorized { Camera().accessibilityLabel("You, in the mirror") } else {
                VStack(spacing: 12) {
                    Text(allowed == .notDetermined ? "Check how you look before a call" : "Ridgeline needs the camera for this").foregroundStyle(quiet)
                    Button("Turn On the Camera") {
                        if allowed == .notDetermined { AVCaptureDevice.requestAccess(for: .video) { _ in DispatchQueue.main.async { allowed = AVCaptureDevice.authorizationStatus(for: .video) } } }
                        else { Permissions.ask(.camera) }
                    }
                    .buttonStyle(Pill(fill: tint, ink: ink))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.white.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .bottomTrailing) { Button("Open FaceTime") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/FaceTime.app")) }.buttonStyle(Pill(fill: .black.opacity(0.5))).padding(12) }
        .padding(.bottom, 10)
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
    let tint: Color
    @State private var pages = Notes.read()
    @State private var said = "Saved as you type"
    @State private var naming = false
    @AppStorage("notePage") private var page = 0
    @FocusState private var typing: Bool

    private var at: Int { min(max(page, 0), pages.count - 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, item in
                    if naming, index == at {
                        TextField("Name", text: Binding { pages[at].name } set: { pages[at].name = $0; save() }).textFieldStyle(.plain).frame(width: 110).padding(.horizontal, 12).onSubmit { naming = false }
                    } else {
                        Button(item.name.isEmpty ? "Untitled" : item.name) { if index == at { naming = true } else { page = index; naming = false } }
                            .buttonStyle(Pill(fill: .white.opacity(index == at ? 0.12 : 0), ink: index == at ? bright : quiet)).help(index == at ? "Click again to rename" : "")
                    }
                }
                Button { pages.append(.init(name: "New note", text: "")); page = pages.count - 1; save() } label: { Image(systemName: "plus").frame(width: 30, height: 30).contentShape(Rectangle()) }.accessibilityLabel("New note").foregroundStyle(quiet)
            }
            .padding(.leading, -12)
            TextEditor(text: Binding { pages[at].text } set: { pages[at].text = $0; save() }).font(.system(size: 15)).lineSpacing(5).scrollContentBackground(.hidden).padding(.leading, -5).focused($typing)
            HStack(spacing: 8) {
                Text(said).foregroundStyle(quiet)
                Spacer()
                if pages.count > 1 { Button("Delete") { remove() }.buttonStyle(Pill(fill: .clear, ink: quiet)) }
                Button("Copy") { copy(pages[at].text); said = "Copied" }.buttonStyle(Pill())
                Menu("Send") {
                    Button("Whole Note to Claude") { ask(pages[at].text) }
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Menu(line.count > 48 ? line.prefix(47) + "…" : line) {
                            Button("Ask Claude") { ask(line) }
                            Button("Copy and Open Podium") { copy(line); said = "Copied. Paste it where you want it in Podium"; openApp("Podium") }
                        }
                    }
                }
                .menuStyle(.button).buttonStyle(Pill()).menuIndicator(.hidden).fixedSize()
            }
            .disabled(pages[at].text.isEmpty && pages.count == 1)
        }
        .onAppear { typing = true }
        .onReceive(NotificationCenter.default.publisher(for: Notes.written)) { _ in pages = Notes.read() }
    }

    private var lines: [String] { pages[at].text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.suffix(20) }
    private func save() { said = Notes.save(pages) ? "Saved" : "Couldn't save" }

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
        .frame(height: 60)
    }
}

private struct FilesPanel: View {
    @ObservedObject var notch: Notch
    @State private var picked: Set<URL> = []
    /// The ones you picked, or all of them.
    private var chosenFiles: [URL] { picked.isDisjoint(with: notch.files) ? notch.files : notch.files.filter(picked.contains) }

    var body: some View {
        VStack(spacing: 14) {
            if notch.files.isEmpty {
                Text("Drop files here to hold on to them, or to turn them into something else").foregroundStyle(quiet).frame(maxWidth: .infinity).frame(height: 126).background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.07)))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(notch.files, id: \.self) { file in
                            VStack(spacing: 6) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().frame(width: 76, height: 76)
                                Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle).frame(width: 100)
                            }
                            .frame(width: 112, height: 126).background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(picked.contains(file) ? 0.14 : 0))).contentShape(Rectangle())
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
            }
            HStack(spacing: 10) {
                Menu(notch.converting ? "Converting…" : "Convert") {
                    ForEach(Converter.choices(chosenFiles), id: \.self) { ext in Button("To \(ext.uppercased())") { notch.convert(chosenFiles, to: ext) } }
                }
                .menuStyle(.button).buttonStyle(Pill()).menuIndicator(.hidden).fixedSize().disabled(notch.converting)
                Spacer()
                Button("AirDrop") { airDrop(chosenFiles) }.buttonStyle(Pill())
                Button("Clear") { notch.drop(nil) }.buttonStyle(Pill())
            }
            .disabled(notch.files.isEmpty).opacity(notch.files.isEmpty ? 0.4 : 1)
        }
    }
}

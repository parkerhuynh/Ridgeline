import RidgelineCore
import SwiftUI

let quiet = Color(nsColor: NSColor(hex: "#c3ccd8"))
let bright = Color(nsColor: NSColor(hex: "#e6eaf0"))
/// The accent, in the color of the evening sun while it sets.
var warm: Color { Outside.accent("#ffe3b8") }
let amber = "#ffb454"

/// Clicks count even though this app is never in front.
final class ClickThroughHost<Content: View>: NSHostingView<Content>, NSHostingViewLike {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Just above the desktop icons, so it can be clicked, and under every window.
let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

@MainActor func desktopPanel<Content: View>(_ content: Content) -> NSPanel {
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.level = desktopLevel
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.canHide = false
    panel.contentView = ClickThroughHost(rootView: content.font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain)
        .shadow(color: .black.opacity(0.55), radius: 4).environment(\.colorScheme, .dark))
    return panel
}

func openApp(_ name: String) {
    for folder in ["/Applications", NSHomeDirectory() + "/Applications"] {
        let url = URL(fileURLWithPath: "\(folder)/\(name).app")
        if FileManager.default.fileExists(atPath: url.path) { return NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }
    NSSound.beep()
}

struct PodiumWidget: View {
    @ObservedObject var model: Model

    var body: some View {
        Button { openApp("Podium") } label: {
            VStack(alignment: .leading, spacing: 14) {
                if let p = model.podium {
                    if let name = p.tournament {
                        HStack(alignment: .lastTextBaseline, spacing: 14) {
                            Text("\(p.daysAway)").font(.system(size: 76, weight: .ultraLight)).tracking(-3).monospacedDigit()
                            Text("\(p.daysAway == 1 ? "day" : "days") to\n\(name)").foregroundStyle(quiet).lineLimit(3)
                        }
                        .frame(height: 62)
                    }
                    if p.goal > 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            Rectangle().fill(bright.opacity(0.22)).frame(width: 300, height: 2)
                                .overlay(alignment: .leading) { Rectangle().fill(Color(nsColor: NSColor(hex: "#3d9dff"))).frame(width: 300 * min(p.hours / p.goal, 1)) }
                            Text("\(p.hours.formatted(.number.precision(.fractionLength(0...1)))) of \(p.goal.formatted()) debate hours this week").foregroundStyle(quiet)
                        }
                    }
                    if !p.tasks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(p.tasks.prefix(3).enumerated()), id: \.offset) { _, task in
                                HStack(spacing: 10) { Circle().strokeBorder(quiet, lineWidth: 1).frame(width: 11, height: 11); Text(task).lineLimit(1) }
                            }
                        }
                    }
                } else { Text("Open Podium to start").foregroundStyle(quiet) }
            }
            .contentShape(Rectangle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .help("Open Podium").contextMenu { hide("Podium", "podium") }
    }
}

struct ClosetWidget: View {
    @ObservedObject var model: Model
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 12) {
            Button { openApp("Closet") } label: {
                VStack(alignment: .trailing, spacing: 12) {
                    if let outfit = model.outfit {
                        HStack(alignment: .bottom, spacing: 14) {
                            ForEach(outfit.pieces.prefix(5), id: \.photo) { piece in
                                if let image = NSImage(contentsOf: Model.closetPhotos.appendingPathComponent(piece.photo)) {
                                    Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 84, maxHeight: 120).accessibilityLabel(piece.name)
                                } else { Text(piece.name).foregroundStyle(quiet) }
                            }
                        }
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(outfit.tomorrow ? "Tomorrow" : "Today").fontWeight(.semibold)
                            if let feels = feels(outfit.tomorrow ? 1 : 0) { Text(feels).foregroundStyle(quiet) }
                        }
                    } else { Text(model.closetNeeds.isEmpty ? "Add clothes to Closet for an outfit" : "For an outfit, Closet still needs: \(model.closetNeeds.joined(separator: ", "))").foregroundStyle(quiet) }
                }
                .contentShape(Rectangle())
            }
            .help("Open Closet")
            Button("Another") { model.anotherOutfit() }.foregroundStyle(quiet).opacity(hovering && model.outfit != nil ? 1 : 0)
        }
        .whileHovered { over in withAnimation(.easeOut(duration: 0.25)) { hovering = over } }
        .contextMenu { hide("Closet", "closet") }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }

    private func feels(_ day: Int) -> String? {
        guard let w = model.weather, w.lows.indices.contains(day), w.highs.indices.contains(day) else { return nil }
        let shown = [w.lows[day], w.highs[day]].map { Int((model.celsius ? ($0 - 32) / 1.8 : $0).rounded()) }
        return "Feels like \(shown[0])° to \(shown[1])°"
    }
}

/// Vantage's quiet wave, which turns into a player while something is on.
struct WaveWidget: View {
    @ObservedObject var media: Media
    @ObservedObject var voice: Voice
    @AppStorage("vantage") private var vantage = true
    @AppStorage("media") private var showMedia = true

    var body: some View {
        VStack(spacing: 4) {
            if showMedia, let track = media.track {
                TimelineView(.periodic(from: .now, by: 1)) { time in
                    Wave(motion: track.playing ? .playing : .still, progress: track.length > 0 ? media.played(time.date) / track.length : 1, seed: track.title) { media.seek(to: $0) }
                        .frame(width: 260, height: 40)
                }
                HStack(spacing: 12) {
                    control("backward.end.fill", "Previous", 10) { media.press(.previous) }
                    control(track.playing ? "pause.fill" : "play.fill", track.playing ? "Pause" : "Play", 14) { media.press(.playPause) }
                    control("forward.end.fill", "Next", 10) { media.press(.next) }
                }
                Button { media.open() } label: { Text("\(Text(track.title).fontWeight(.semibold))  \(Text(track.artist).foregroundStyle(quiet))").lineLimit(1) }
            } else if vantage {
                Button { voice.assistant.wake() } label: {
                    VStack(spacing: 6) {
                        Wave(motion: voice.isActive ? .playing : voice.assistantOn ? .quiet : .still, progress: nil, seed: "Vantage") { _ in }.frame(width: 260, height: 40).allowsHitTesting(false)
                        Text(!voice.assistantOn ? "Voice is off" : voice.wakeWord ? "“Hey Vantage”" : "\(Shortcuts.keys("talk").shown) to talk").foregroundStyle(quiet)
                    }
                    .contentShape(Rectangle())
                }
                .disabled(!voice.assistantOn)
            }
        }
        .contextMenu { showMedia && media.track != nil ? hide("Now Playing", "media") : hide("Voice", "vantage") }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private func control(_ icon: String, _ name: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: size)).frame(width: 28, height: 28).contentShape(Rectangle()) }.accessibilityLabel(name)
    }
}

/// Right-click a widget to put it away. It comes back from Settings.
@MainActor @ViewBuilder func hide(_ name: String, _ key: String) -> some View {
    Button("Hide \(name)") { Prefs.store.set(false, forKey: key) }
    Button("Choose Widgets…") { NSApp.sendAction(Selector(("showWidgetSettings")), to: nil, from: nil) }
}

struct FocusWidget: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 2) {
            if let start = model.podium?.focusStart {
                Text(start, style: .timer).font(.system(size: 44, weight: .light)).monospacedDigit().multilineTextAlignment(.center)
                Text(model.podium?.focusLabel ?? "").font(.system(size: 15)).foregroundStyle(quiet).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

/// Bars moved by Core Animation, so they cost almost nothing.
struct Wave: NSViewRepresentable {
    enum Motion { case still, quiet, playing }
    var motion: Motion, progress: Double?, seed: String, seek: (Double) -> Void

    func makeNSView(context: Context) -> Bars { Bars() }
    func updateNSView(_ view: Bars, context: Context) { view.show(self) }

    final class Bars: NSView {
        private var bars: [CALayer] = [], motion: Motion?, seed = "", seek: (Double) -> Void = { _ in }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { seek(convert(event.locationInWindow, from: nil).x / bounds.width) }

        func show(_ wave: Wave) {
            seek = wave.seek
            if layer == nil {
                wantsLayer = true
                bars = (0..<52).map { _ in CALayer() }
                bars.forEach { $0.cornerRadius = 1; layer?.addSublayer($0) }
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if seed != wave.seed || motion != wave.motion {
                seed = wave.seed
                motion = wave.motion
                let start = seed.unicodeScalars.reduce(7.0) { ($0 * 31 + Double($1.value)).truncatingRemainder(dividingBy: 9973) }
                for (i, bar) in bars.enumerated() {
                    let noise = abs(sin(Double(i) * 12.9898 + start) * 43758.5453).truncatingRemainder(dividingBy: 1), mid = 1 - abs(Double(i) - 25.5) / 26
                    let tall = wave.progress == nil ? 2 + mid * mid * (8 + 26 * noise) : 5 + 27 * noise * (0.55 + 0.45 * sin(Double(i) * 0.32 + 1))
                    bar.bounds = CGRect(x: 0, y: 0, width: 2, height: tall)
                    bar.position = CGPoint(x: Double(i) * 5 + 1, y: 20)
                    bar.removeAllAnimations()
                    guard motion != .still, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { continue }
                    let breathe = CABasicAnimation(keyPath: "transform.scale.y")
                    breathe.fromValue = 0.45
                    breathe.toValue = 1
                    breathe.duration = (motion == .playing ? 0.5 : 1.6) + noise * (motion == .playing ? 0.7 : 1.8)
                    breathe.autoreverses = true
                    breathe.repeatCount = .infinity
                    breathe.isRemovedOnCompletion = false
                    breathe.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                    bar.add(breathe, forKey: "breathe")
                }
            }
            for (i, bar) in bars.enumerated() {
                let mid = 1 - abs(Double(i) - 25.5) / 26, past = wave.progress.map { Double(i) / 52 <= $0 }
                bar.backgroundColor = cgColor(past ?? (mid > 0.72) ? amber : "#e6eaf0")
                bar.opacity = Float(past.map { $0 ? 1 : 0.38 } ?? 0.2 + mid * 0.75)
            }
            CATransaction.commit()
        }
    }
}

extension View {
    /// Like `onHover`, but also works while another app is in front, which here is always.
    func whileHovered(_ change: @escaping (Bool) -> Void) -> some View { overlay(HoverArea(change: change)) }
}

private struct HoverArea: NSViewRepresentable {
    let change: (Bool) -> Void
    func makeNSView(context: Context) -> HoverView { HoverView() }
    func updateNSView(_ view: HoverView, context: Context) { view.change = change }

    final class HoverView: NSView {
        var change: (Bool) -> Void = { _ in }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil } // clicks belong to the button underneath
        override func mouseEntered(with event: NSEvent) { change(true) }
        override func mouseExited(with event: NSEvent) { change(false) }
    }
}

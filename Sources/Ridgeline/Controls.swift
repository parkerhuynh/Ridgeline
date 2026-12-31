import RidgelineCore
import SwiftUI

/// In place of Control Center: what's playing, switches, thick sliders, a volume for each app and batteries.
struct ControlsView: View {
    @ObservedObject var mixer: Mixer
    @ObservedObject var mic: Mic
    @ObservedObject var awake: Awake
    @ObservedObject var media: Media
    let run: (Act) -> Void
    @AppStorage("nightNow") private var warmNow = false
    @AppStorage("night") private var night = true
    @State private var wifi = Switches.wifi
    @State private var bluetooth = Switches.bluetooth
    @State private var dark = Switches.dark
    @State private var files = Switches.desktopFiles
    @State private var brightness = Brightness.now
    @State private var volume = Double(SystemVolume.get() ?? 0)
    @State private var gadgets: [Gadget] = []
    @State private var speakers = Sound.speakers

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            if let track = media.track { playing(track) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 20) {
                if let on = wifi { round(on ? "wifi" : "wifi.slash", "Wi-Fi", on) { Switches.setWifi(!on); wifi = !on } }
                if let on = bluetooth { round("dot.radiowaves.left.and.right", "Bluetooth", on) { Switches.setBluetooth(!on); bluetooth = !on } }
                round(mic.muted ? "mic.slash.fill" : "mic.fill", mic.muted ? "Mic off" : "Mic on", !mic.muted) { mic.set(!mic.muted) }
                round("circle.lefthalf.filled", "Dark", dark) { Switches.setDark(!dark); dark.toggle() }
                round("moon.fill", "Warmth", warmNow) { if warmNow { warmNow = false } else { night = true; warmNow = true } }
                round("cup.and.saucer.fill", "Awake", awake.on) { awake.flip() }
                round("menubar.dock.rectangle", "Desktop", files) { Switches.setDesktopFiles(!files); files.toggle() }
                round("keyboard", "Clean keys", false) { run(.clean) }
            }
            VStack(spacing: 12) {
                if let now = brightness { Slab(name: "Brightness", value: now) { Image(systemName: now < 0.34 ? "sun.min.fill" : "sun.max.fill") } set: { brightness = $0; Brightness.set($0) } }
                Slab(name: "Volume", value: volume) { Image(systemName: volume == 0 ? "speaker.slash.fill" : volume < 0.34 ? "speaker.wave.1.fill" : volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill") } set: { volume = $0; SystemVolume.set(Float($0)) }
                Menu { ForEach(speakers, id: \.id) { one in Button { Sound.use(one.id); speakers = Sound.speakers } label: { if one.on { Label(one.name, systemImage: "checkmark") } else { Text(one.name) } } } } label: {
                    HStack(spacing: 8) { Image(systemName: "hifispeaker"); Text(speakers.first { $0.on }?.name ?? "Pick a speaker").lineLimit(1); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)) }.foregroundStyle(quiet).padding(.horizontal, 6).frame(height: 28).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("Sound comes out of")
            }
            if !mixer.apps.isEmpty || mixer.problem != nil {
                VStack(spacing: 10) {
                    ForEach(mixer.apps) { app in
                        Slab(name: app.name, value: mixer.level(app.id) / 1.5, shown: "\(app.name)  \(Int((mixer.level(app.id) * 100).rounded()))%", high: 38) {
                            if let url = app.url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 22, height: 22) } else { Image(systemName: "app.fill") }
                        } set: { mixer.set(app.id, $0 * 1.5) }
                    }
                    if let problem = mixer.problem { Text(problem).foregroundStyle(warm).fixedSize(horizontal: false, vertical: true) }
                }
            }
            let charged = gadgets.filter { $0.level != nil }
            if Battery.now != nil || !charged.isEmpty {
                VStack(spacing: 10) {
                    if let now = Battery.now { battery("laptopcomputer", "This Mac", Double(now.percent) / 100, "\(now.percent)%") }
                    ForEach(charged) { battery("dot.radiowaves.left.and.right", $0.name, $0.level!, $0.shown) }
                }
            }
            HStack(spacing: 0) {
                foot("gearshape", "Settings") { run(.settings) }
                foot("lock", "Lock screen") { run(.lock) }
                foot("camera.viewfinder", "Take a picture of the screen") { run(.shot) }
                foot("person.crop.square", "Mirror") { run(.mirror) }
                foot("timer", "Timer") { run(.timer) }
                foot("heart", "Mac health") { run(.health) }
            }
        }
        .frame(width: 340).padding(EdgeInsets(top: 26, leading: 40, bottom: 24, trailing: 34))
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            mixer.look()
            (wifi, bluetooth, speakers) = (Switches.wifi, Switches.bluetooth, Sound.speakers)
            if NSEvent.pressedMouseButtons == 0 { (volume, brightness) = (Double(SystemVolume.get() ?? 0), Brightness.now) } // the keys change them too
        }
        .task { mixer.look(); media.dress(); gadgets = await Task.detached { Gadget.all() }.value }
    }

    private func playing(_ track: Media.Track) -> some View {
        HStack(spacing: 14) {
            Group { if let art = media.art, track.player == "Spotify" { Image(nsImage: art).resizable().scaledToFill() } else if let app = track.app { Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable() } else { Image(systemName: "music.note").font(.system(size: 20)).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.1)) } }
                .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) { Text(track.title).font(.system(size: 15, weight: .semibold)); if !track.artist.isEmpty { Text(track.artist).foregroundStyle(quiet) } }.lineLimit(1)
            Spacer(minLength: 0)
            foot("backward.end.fill", "Previous", wide: 30) { media.press(.previous) }
            foot(track.playing ? "pause.fill" : "play.fill", track.playing ? "Pause" : "Play", wide: 30) { media.press(.playPause) }
            foot("forward.end.fill", "Next", wide: 30) { media.press(.next) }
        }
    }
    private func round(_ icon: String, _ name: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 19)).foregroundStyle(on ? ink : bright).frame(width: 56, height: 56).background(Circle().fill(on ? warm : .white.opacity(0.12)))
                Text(name).font(.system(size: 12)).foregroundStyle(on ? bright : quiet).lineLimit(1)
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .accessibilityLabel(name).accessibilityValue(on ? "On" : "Off")
    }
    private func foot(_ icon: String, _ name: String, wide: CGFloat? = nil, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 16)).frame(width: wide, height: 40).frame(maxWidth: wide == nil ? .infinity : nil).contentShape(Rectangle()) }.accessibilityLabel(name).help(name)
    }
    private func battery(_ icon: String, _ name: String, _ part: Double, _ shown: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(quiet).frame(width: 20)
            Text(name).lineLimit(1)
            Spacer(minLength: 8)
            Text(shown).monospacedDigit().foregroundStyle(part < 0.2 ? Color(nsColor: NSColor(hex: "#ff9a62")) : quiet)
        }
    }
}

/// A thick bar that fills from the left as you drag anywhere along it.
struct Slab<Icon: View>: View {
    let name: String, value: Double
    var shown = "", high: CGFloat = 46
    @ViewBuilder let icon: () -> Icon
    let set: (Double) -> Void

    var body: some View {
        GeometryReader { area in
            let full = area.size.width * min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.12))
                Rectangle().fill(warm).frame(width: full)
                label(bright)
                label(ink).mask(alignment: .leading) { Rectangle().frame(width: full) } // the words turn dark where the bar has reached them
            }
            .clipShape(Capsule()).contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(min(max($0.location.x / area.size.width, 0), 1)) })
        }
        .frame(height: high)
        .accessibilityElement().accessibilityLabel(name).accessibilityValue("\(Int((value * 100).rounded()))%")
        .accessibilityAdjustableAction { set(min(max(value + ($0 == .increment ? 0.06 : -0.06), 0), 1)) }
    }
    private func label(_ color: Color) -> some View {
        HStack(spacing: 10) { icon().frame(width: 24); Text(shown).lineLimit(1) }.font(.system(size: shown.isEmpty ? 16 : 13)).foregroundStyle(color).padding(.leading, 14).frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Gadget {
    /// "Left 90%, Right 85%, Case 60%", or just "72%".
    var shown: String { parts.map { ($0.name.isEmpty ? "" : $0.name + " ") + "\(Int(($0.level * 100).rounded()))%" }.joined(separator: ", ") }
}

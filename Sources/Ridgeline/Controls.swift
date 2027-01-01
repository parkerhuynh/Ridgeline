import RidgelineCore
import SwiftUI

/// In place of Control Center: the song, brightness and volume, a volume for each app, eight switches and batteries.
struct ControlsView: View {
    @ObservedObject var corner: Corner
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
    @State private var each = false

    var body: some View {
        let charged = gadgets.filter { $0.level != nil }, open = corner.isOpen
        VStack(alignment: .leading, spacing: 0) {
            if let track = media.track { playing(track).padding(.bottom, 14).drops(0, open) }
            VStack(spacing: 0) {
                if let now = brightness { Thin(name: "Brightness", value: now, shown: percent(now)) { Image(systemName: "sun.max") } set: { brightness = $0; Brightness.set($0) } }
                Thin(name: "Volume", value: volume, shown: percent(volume)) { Image(systemName: volume == 0 ? "speaker.slash" : "speaker.wave.2") } set: { volume = $0; SystemVolume.set(Float($0)) }
            }
            .drops(1, open)
            HStack {
                Menu { ForEach(speakers, id: \.id) { one in Button { Sound.use(one.id); speakers = Sound.speakers } label: { if one.on { Label(one.name, systemImage: "checkmark") } else { Text(one.name) } } } } label: {
                    Text(speakers.first { $0.on }?.name ?? "Pick a speaker").lineLimit(1).foregroundStyle(quietInk).frame(height: 40).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("Sound comes out of")
                Spacer(minLength: 12)
                Button { withAnimation(.timingCurve(0.3, 0.8, 0.3, 1, duration: 0.38)) { each.toggle() } } label: { Text(each ? "Done" : "Each app").fontWeight(.medium).frame(height: 40).contentShape(Rectangle()) }
            }
            .font(.system(size: 15)).padding(.leading, 36).drops(2, open)
            if each { apps.transition(.opacity) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible())], spacing: 0) {
                if let on = wifi { item("wifi", "Wi-Fi", on) { Switches.setWifi(!on); wifi = !on } }
                if let on = bluetooth { item("dot.radiowaves.left.and.right", "Bluetooth", on, gadgets.first?.name) { Switches.setBluetooth(!on); bluetooth = !on } }
                item("mic", "Microphone", !mic.muted) { mic.set(!mic.muted) }
                item("circle.lefthalf.filled", "Dark mode", dark) { Switches.setDark(!dark); dark.toggle() }
                item("flame", "Warm screen", warmNow) { if warmNow { warmNow = false } else { night = true; warmNow = true } }
                item("cup.and.saucer", "Stay awake", awake.on) { awake.flip() }
                item("folder", "Desktop files", files) { Switches.setDesktopFiles(!files); files.toggle() }
                item("keyboard", "Lock the keys", false) { run(.clean) }
            }
            .padding(.top, 6).drops(3, open)
            if Battery.now != nil || !charged.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible())], spacing: 14) {
                    if let now = Battery.now { Charge(icon: "laptopcomputer", name: "This Mac", part: Double(now.percent) / 100, open: open) }
                    ForEach(charged) { Charge(icon: $0.icon, name: $0.name, part: $0.level!, open: open).help($0.shown) }
                }
                .padding(.top, 18).drops(4, open)
            }
            HStack(spacing: 0) {
                foot("gearshape", "Settings") { run(.settings) }
                Spacer(minLength: 0)
                foot("moon.zzz", "Sleep") { run(.sleep) }
                Spacer(minLength: 0)
                foot("lock", "Lock the screen") { run(.lock) }
                Spacer(minLength: 0)
                foot("camera.viewfinder", "Picture of the screen") { run(.shot) }
                Spacer(minLength: 0)
                foot("person.crop.square", "Mirror") { run(.mirror) }
                Spacer(minLength: 0)
                foot("timer", "Timer") { run(.timer) }
                Spacer(minLength: 0)
                foot("waveform.path.ecg", "Mac health") { run(.health) }
            }
            .foregroundStyle(quietInk).padding(.top, 14).padding(.horizontal, -10).drops(5, open)
        }
        .frame(width: 400, alignment: .leading).shadow(color: .black.opacity(0.55), radius: 4, y: 1)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            mixer.look()
            (wifi, bluetooth, speakers) = (Switches.wifi, Switches.bluetooth, Sound.speakers)
            if NSEvent.pressedMouseButtons == 0 { (volume, brightness) = (Double(SystemVolume.get() ?? 0), Brightness.now) } // the keys change them too
        }
        .task { mixer.look(); media.dress(); gadgets = await Task.detached { Gadget.all() }.value }
    }

    private func percent(_ part: Double) -> String { "\(Int((part * 100).rounded()))" }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(mixer.apps) { app in
                Thin(name: app.name, value: mixer.level(app.id) / 1.5, shown: percent(mixer.level(app.id)), thin: true) {
                    if let url = app.url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 22, height: 22) } else { Image(systemName: "app") }
                } set: { mixer.set(app.id, $0 * 1.5) }
                .help(app.name)
            }
            if let problem = mixer.problem { Text(problem).foregroundStyle(warm).fixedSize(horizontal: false, vertical: true).padding(.vertical, 8) }
            else if mixer.apps.isEmpty { Text("No app is playing sound").font(.system(size: 15)).foregroundStyle(quietInk).padding(.leading, 36).frame(height: 36) }
        }
    }

    private func playing(_ track: Media.Track) -> some View {
        HStack(spacing: 14) {
            Group { if let art = media.cover { if track.page == nil { Image(nsImage: art).resizable().scaledToFill() } else { Image(nsImage: art).resizable().scaledToFit() } } else if let app = track.app { Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable() } else { Image(systemName: "music.note").font(.system(size: 20)).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.1)) } }
                .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 0) { Text(track.title).font(.system(size: 17, weight: .semibold)); if !track.artist.isEmpty { Text(track.artist).font(.system(size: 15)).foregroundStyle(quietInk) } }.lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                foot("backward.fill", "Previous") { media.press(.previous) }
                foot(track.playing ? "pause.fill" : "play.fill", track.playing ? "Pause" : "Play", 22) { media.press(.playPause) }
                foot("forward.fill", "Next") { media.press(.next) }
            }
            .padding(.trailing, -12)
        }
    }
    /// A switch is only its picture, name and state. The picture lights up while it's on.
    private func item(_ icon: String, _ name: String, _ on: Bool, _ more: String? = nil, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 18, weight: .light)).foregroundStyle(on ? warm : Color(nsColor: NSColor(hex: "#b0bac7"))).frame(width: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.system(size: 15, weight: .medium)).foregroundStyle(on ? .white : quietInk)
                    Text(on ? more ?? "On" : "Off").font(.system(size: 13)).foregroundStyle(quietInk)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: 48).contentShape(Rectangle()).animation(.easeOut(duration: 0.2), value: on)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isButton)
    }
    private func foot(_ icon: String, _ name: String, _ size: CGFloat = 17, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: size, weight: .light)).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel(name).help(name)
    }
}

/// A thin line you can drag anywhere along. Its handle only shows under the pointer.
struct Thin<Icon: View>: View {
    let name: String, value: Double, shown: String
    var thin = false
    @ViewBuilder let icon: () -> Icon
    let set: (Double) -> Void
    @State private var over = false

    var body: some View {
        let part = min(max(value, 0), 1), knob: CGFloat = thin ? 14 : 20
        HStack(spacing: 14) {
            icon().font(.system(size: 18, weight: .light)).frame(width: 22)
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22)).frame(height: thin ? 3 : 6)
                    Capsule().fill(warm).frame(width: area.size.width * part, height: thin ? 3 : 6)
                    Circle().fill(.white).frame(width: knob, height: knob).offset(x: (area.size.width - knob) * part).opacity(over ? 1 : 0).animation(.easeOut(duration: 0.15), value: over)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { set(min(max($0.location.x / area.size.width, 0), 1)) })
            }
            Text(shown).font(.system(size: thin ? 15 : 22, weight: thin ? .regular : .light)).foregroundStyle(thin ? quietInk : .white).monospacedDigit().fixedSize().frame(width: 40, alignment: .trailing)
        }
        .frame(height: thin ? 36 : 44).onHover { over = $0 }
        .accessibilityElement().accessibilityLabel(name).accessibilityValue(shown + "%")
        .accessibilityAdjustableAction { set(min(max(value + ($0 == .increment ? 0.06 : -0.06), 0), 1)) }
    }
}

/// One battery: a thin ring that fills as the panel opens, with the thing it belongs to inside.
private struct Charge: View {
    let icon: String, name: String, part: Double, open: Bool
    @State private var full = 0.0

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(.white.opacity(0.2), lineWidth: 2.5)
                Circle().trim(from: 0, to: full).stroke(part < 0.2 ? Color(nsColor: NSColor(hex: "#ff9a62")) : warm, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                Image(systemName: icon).font(.system(size: 17, weight: .light))
            }
            .frame(width: 45, height: 45)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(Int((part * 100).rounded()))").font(.system(size: 24, weight: .light)).monospacedDigit() + Text(" %").font(.system(size: 15)).foregroundStyle(quietInk)
                Text(name).font(.system(size: 13)).foregroundStyle(quietInk).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .onAppear(perform: fill).onChange(of: open) { _, _ in fill() }.onChange(of: part) { _, _ in fill() }
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue("\(Int((part * 100).rounded()))%")
    }
    private func fill() {
        guard open else { return }
        withAnimation(Corner.still() ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9).delay(0.25)) { full = part }
    }
}

extension Gadget {
    /// "Left 90%, Right 85%, Case 60%", or just "72%".
    var shown: String { parts.map { ($0.name.isEmpty ? "" : $0.name + " ") + "\(Int(($0.level * 100).rounded()))%" }.joined(separator: ", ") }
    /// A picture of the thing itself, as well as its name can tell.
    var icon: String {
        let known = [("airpods max", "airpodsmax"), ("airpods pro", "airpodspro"), ("airpods", "airpods"), ("beats", "beats.headphones"), ("keyboard", "keyboard"), ("mouse", "magicmouse"), ("trackpad", "hand.point.up.left"), ("controller", "gamecontroller"), ("pencil", "pencil")]
        return known.first { name.lowercased().contains($0.0) }?.1 ?? "headphones"
    }
}

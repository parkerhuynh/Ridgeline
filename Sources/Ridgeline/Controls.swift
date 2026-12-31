import RidgelineCore
import SwiftUI

/// Everything Control Center does, and a volume for each app.
struct ControlsView: View {
    @ObservedObject var mixer: Mixer
    @ObservedObject var mic: Mic
    @ObservedObject var awake: Awake
    let close: () -> Void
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
        VStack(alignment: .leading, spacing: 26) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 18) {
                if let on = wifi { Toggler(icon: on ? "wifi" : "wifi.slash", name: "Wi-Fi", note: on ? "On" : "Off", on: on) { Switches.setWifi(!on); wifi = !on } }
                if let on = bluetooth { Toggler(icon: "dot.radiowaves.left.and.right", name: "Bluetooth", note: on ? "On" : "Off", on: on) { Switches.setBluetooth(!on); bluetooth = !on } }
                Toggler(icon: "cup.and.saucer", name: "Keep awake", note: awake.on ? "Until you turn it off" : "Off", on: awake.on) { awake.flip() }
                Toggler(icon: mic.muted ? "mic.slash" : "mic", name: "Microphone", note: mic.muted ? "Off in every app" : "On", on: !mic.muted) { mic.set(!mic.muted) }
                Toggler(icon: "circle.lefthalf.filled", name: "Dark mode", note: dark ? "On" : "Off", on: dark) { Switches.setDark(!dark); dark.toggle() }
                Toggler(icon: "moon.haze", name: "Night warmth", note: warmNow ? "On now" : night ? "After sunset" : "Off", on: warmNow) { if warmNow { warmNow = false } else { night = true; warmNow = true } }
                Toggler(icon: "menubar.dock.rectangle", name: "Desktop files", note: files ? "Showing" : "Hidden", on: files) { Switches.setDesktopFiles(!files); files.toggle() }
            }
            VStack(spacing: 14) {
                if let now = brightness { slider("sun.max", "Brightness", now) { brightness = $0; Brightness.set($0) } }
                slider("speaker.wave.2", "Volume", volume) { volume = $0; SystemVolume.set(Float($0)) }
                HStack(spacing: 14) {
                    Image(systemName: "hifispeaker").frame(width: 22)
                    Text("Sound comes out of")
                    Spacer()
                    Menu(speakers.first { $0.on }?.name ?? "Pick one") { ForEach(speakers, id: \.id) { one in Button { Sound.use(one.id); speakers = Sound.speakers } label: { if one.on { Label(one.name, systemImage: "checkmark") } else { Text(one.name) } } } }
                        .menuStyle(.button).buttonStyle(Pill()).menuIndicator(.hidden).fixedSize()
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                Text("Sound per app").font(.system(size: 17, weight: .semibold))
                if mixer.apps.isEmpty { Text("Apps show up here while they make sound.").foregroundStyle(quiet) }
                ForEach(mixer.apps) { app in
                    HStack(spacing: 12) {
                        if let url = app.url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 26, height: 26) }
                        Text(app.name).lineLimit(1).frame(width: 110, alignment: .leading)
                        Slider(value: Binding { mixer.level(app.id) } set: { mixer.set(app.id, $0) }, in: 0...1.5) { Text(app.name) }.labelsHidden().controlSize(.small)
                        Text("\(Int((mixer.level(app.id) * 100).rounded()))%").foregroundStyle(quiet).monospacedDigit().frame(width: 42, alignment: .trailing)
                    }
                }
                if let problem = mixer.problem { Text(problem).foregroundStyle(warm).fixedSize(horizontal: false, vertical: true) }
            }
            if gadgets.contains(where: { $0.level != nil }) || Battery.now != nil {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Batteries").font(.system(size: 17, weight: .semibold))
                    if let now = Battery.now { battery("This Mac", Double(now.percent) / 100, "\(now.percent)%") }
                    ForEach(gadgets.filter { $0.level != nil }) { battery($0.name, $0.level!, $0.shown) }
                }
            }
        }
        .frame(width: 400).padding(EdgeInsets(top: 34, leading: 20, bottom: 20, trailing: 34))
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in mixer.look(); wifi = Switches.wifi; bluetooth = Switches.bluetooth; speakers = Sound.speakers }
        .task { mixer.look(); gadgets = await Task.detached { Gadget.all() }.value }
    }

    private func slider(_ icon: String, _ name: String, _ value: Double, _ set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 14) { Image(systemName: icon).frame(width: 22); Slider(value: Binding { value } set: { set($0) }, in: 0...1) { Text(name) }.labelsHidden() }
    }
    private func battery(_ name: String, _ part: Double, _ shown: String) -> some View {
        VStack(spacing: 7) { HStack { Text(name).lineLimit(1); Spacer(); Text(shown).foregroundStyle(quiet).monospacedDigit() }; Fill(part: part, tint: part < 0.2 ? Color(nsColor: NSColor(hex: "#ff9a62")) : warm) }
    }
}

extension Gadget {
    /// "Left 90%, Right 85%, Case 60%", or just "72%".
    var shown: String { parts.map { ($0.name.isEmpty ? "" : $0.name + " ") + "\(Int(($0.level * 100).rounded()))%" }.joined(separator: ", ") }
}

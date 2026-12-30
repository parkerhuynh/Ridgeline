import RidgelineCore
import SwiftUI

struct SettingsView: View {
    let choosePhoto: () -> Void, showLock: () -> Void
    @State private var page = "Clock"

    var body: some View {
        HStack(spacing: 0) {
            List(["Sky", "Ridge", "Clock", "Lock Screen", "Widgets", "Focus", "Dock and Bar"], id: \.self, selection: Binding { page } set: { page = $0 ?? page }) { Text($0) }
                .listStyle(.sidebar).frame(width: 170)
            Form {
                switch page {
                case "Sky": SkyPage(choosePhoto: choosePhoto)
                case "Ridge": RidgePage()
                case "Clock": ClockPage()
                case "Lock Screen": LockPage(showLock: showLock)
                case "Widgets": WidgetsPage()
                case "Focus": FocusPage()
                default: DockPage()
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 680, height: 520)
    }
}

private struct Choice: View {
    let name: String, options: [String]
    @AppStorage private var value: String
    init(_ name: String, _ key: String, _ options: [String]) { self.name = name; self.options = options; _value = AppStorage(wrappedValue: options[0], key) }
    var body: some View { Picker(name, selection: $value) { ForEach(options, id: \.self) { Text($0) } } }
}

private struct Switch: View {
    let name: String
    @AppStorage private var on: Bool
    init(_ name: String, _ key: String) { self.name = name; _on = AppStorage(wrappedValue: false, key) }
    var body: some View { Toggle(name, isOn: $on) }
}

private struct Amount: View {
    let name: String, range: ClosedRange<Double>
    @AppStorage private var value: Double
    init(_ name: String, _ key: String, _ range: ClosedRange<Double>) { self.name = name; self.range = range; _value = AppStorage(wrappedValue: range.lowerBound, key) }
    var body: some View { Slider(value: $value, in: range) { Text(name) } }
}

private struct Shade: View {
    let name: String
    @AppStorage private var hex: String
    init(_ name: String, _ key: String) { self.name = name; _hex = AppStorage(wrappedValue: "#ffffff", key) }
    var body: some View {
        ColorPicker(name, selection: Binding { Color(nsColor: NSColor(hex: hex)) } set: { color in
            guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
            hex = String(format: "#%02x%02x%02x", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        }, supportsOpacity: false)
    }
}

private struct SkyPage: View {
    let choosePhoto: () -> Void
    @AppStorage("snow") private var snow = ""
    @AppStorage("city") private var city = ""
    @State private var typed = ""
    var body: some View {
        Section {
            Choice("Wallpaper", "wall", Wall.allCases.map(\.rawValue))
            Button("Choose Photo…", action: choosePhoto)
        }
        Section("Mountain") {
            Choice("Sky", "sky", [Prefs.followSun] + Sky.allCases.map(\.rawValue))
            Choice("Aurora", "aurora", ["On the lock screen at night", "Every night", "Never"])
            Switch("Stars", "stars")
            Switch("Moon", "moon")
            Switch("Mist", "mist")
        }
        Section("Weather") {
            Choice("Snow", "snow", ["When it snows", "Always", "Never"])
            if snow != "Never" { Amount("How much", "snowAmount", 0.1...1.5) }
            TextField("City", text: $typed, prompt: Text("Same as Closet")).onAppear { typed = city }.onSubmit { city = typed }
            Text("Press Return to save the city. Weather and sunset times come from Open-Meteo.").font(.caption).foregroundStyle(.secondary)
        }
        Section { Switch("Pause motion on battery", "pauseOnBattery") }
    }
}

private struct RidgePage: View {
    @AppStorage("ridgeStart") private var start = 7
    @AppStorage("ridgeEnd") private var end = 23
    var body: some View {
        Section { Switch("Show the day on the ridge", "ridge"); Switch("Show events", "ridgeEvents"); Shade("Color", "ridgeColor") }
        Section {
            Stepper("Starts at \(hour(start))", value: $start, in: 0...(end - 4))
            Stepper("Ends at \(hour(end))", value: $end, in: (start + 4)...24)
        }
    }
    private func hour(_ h: Int) -> String { h == 24 ? "midnight" : Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())!.formatted(date: .omitted, time: .shortened) }
}

private struct ClockPage: View {
    var body: some View {
        Section { Switch("Show on the desktop too", "clockDesktop"); Switch("Behind the peak", "clockBehind"); Switch("Date", "clockDate") }
        Section { Switch("Seconds", "clockSeconds"); Switch("24-hour time", "clock24") }
        Section {
            Choice("Font", "clockFont", ["Clean", "Rounded", "Serif", "Mono"])
            Choice("Weight", "clockWeight", ["Medium", "Thin", "Light", "Bold"])
            Shade("Color", "clockColor")
            Amount("Size", "clockSize", 80...360)
            Amount("Position", "clockHeight", 120...620)
            Amount("Opacity", "clockOpacity", 0.15...1)
        }
    }
}

private struct LockPage: View {
    let showLock: () -> Void
    @AppStorage("away") private var away = true
    @AppStorage("awayMinutes") private var minutes = 5.0
    var body: some View {
        Section {
            Toggle("Show the clock when I step away", isOn: $away)
            if away { Stepper("After \(Int(minutes)) minutes", value: $minutes, in: 1...60) }
            Button("Show It Now", action: showLock)
        }
        Section {
            Switch("Match the picture behind the Mac's lock screen", "lockPicture")
            Text("macOS draws its own clock and password box there, and doesn't let apps change them. Your old picture comes back when you turn this off or quit.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct WidgetsPage: View {
    var body: some View {
        Section { Switch("Podium", "podium"); Switch("Closet", "closet"); Switch("Vantage", "vantage"); Switch("Now playing", "media") }
    }
}

private struct FocusPage: View {
    @AppStorage("focusMinutes") private var minutes = 60.0
    var body: some View {
        Section {
            Switch("Change the desktop while Podium's timer runs", "focus")
            Switch("Podium's focus colors in the sky", "focusSky")
            Switch("Hide widgets and dock", "focusHides")
            Stepper("Reach the end of the ridge in \(Int(minutes)) minutes", value: $minutes, in: 10...240, step: 5)
        }
    }
}

private struct DockPage: View {
    @State private var hidden = AppleDock.hidden
    var body: some View {
        Section("Dock") {
            Switch("Ridgeline's dock", "dock")
            Switch("Grey icons", "dockGrey")
            Toggle("Hide Apple's Dock", isOn: $hidden).onChange(of: hidden) { _, hide in hide ? AppleDock.hide() : AppleDock.restore(forget: true) }
        }
        Section("Menu bar") { Choice("Shape behind it", "bar", ["Pill", "Shade", "None"]) }
    }
}

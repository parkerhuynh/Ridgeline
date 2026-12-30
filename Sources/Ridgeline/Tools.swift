import CoreWLAN
import IOKit.pwr_mgt
import RidgelineCore
import SwiftUI
import Vision

/// Keeps the Mac from sleeping until it's turned off.
@MainActor final class Awake: ObservableObject {
    @Published private(set) var on = false
    private var hold: IOPMAssertionID = 0
    func flip() {
        if on { IOPMAssertionRelease(hold); on = false; return }
        on = IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Keep awake, from Ridgeline" as CFString, &hold) == kIOReturnSuccess
    }
}

/// Takes the blue out of the screen after sunset, the way a color setting would. macOS puts the screen back the moment Ridgeline stops.
@MainActor enum Night {
    private static var now = 0.0
    static func match(sunrise: Date, sunset: Date) {
        let part = Prefs.on("night") ? (Prefs.on("nightNow") ? 1 : warmth(at: Date(), sunrise: sunrise, sunset: sunset)) : 0
        set((part * Prefs.number("nightAmount") * 200).rounded() / 200)
    }
    static func set(_ amount: Double, again: Bool = false) {
        guard amount != now || (again && amount > 0) else { return }
        now = amount
        guard amount > 0 else { return CGDisplayRestoreColorSyncSettings() }
        var screens = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        CGGetActiveDisplayList(16, &screens, &count)
        for screen in screens.prefix(Int(count)) { CGSetDisplayTransferByFormula(screen, 0, 1, 1, 0, Float(1 - 0.28 * amount), 1, 0, Float(1 - 0.62 * amount), 1) }
    }
    /// A new screen, or waking up, starts out blue again.
    static func refresh() { set(now, again: true) }
}

@MainActor enum Pickers {
    /// Copies the color of any spot on the screen, such as #FFE3B8.
    static func color(_ say: @escaping (String) -> Void) {
        NSColorSampler().show { color in
            guard let c = color?.usingColorSpace(.sRGB) else { return }
            let hex = String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            DispatchQueue.main.async { say("\(hex) copied") }
        }
    }

    /// Drag over any words on the screen to copy them, even in a picture or a video.
    static func words(_ say: @escaping (String) -> Void) {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else { return say("Turn on Screen Recording for Ridgeline, then try again") }
        Task {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("ridgeline-words.png")
            let found: String? = await Task.detached {
                _ = ask("/usr/sbin/screencapture", ["-i", "-x", file.path])
                defer { try? FileManager.default.removeItem(at: file) }
                guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil } // Escape was pressed
                return (try? ScreenReader.words(in: image)) ?? ""
            }.value
            guard let found else { return }
            if found.isEmpty { return say("No words there") }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(found, forType: .string)
        }
    }
}

/// Command Q has to be held, so a slip next to Command W doesn't close everything.
@MainActor final class SafeQuit {
    private var on = false, wait: DispatchWorkItem?
    var say: (String) -> Void = { _ in }
    func match() {
        let next = Prefs.on("safeQuit")
        guard next != on else { return }
        on = next
        guard next else { return HotKeys.clear(22) }
        HotKeys.set(22, 12, 256 /* Command */, released: { [weak self] in
            if let wait = self?.wait, !wait.isCancelled { wait.cancel(); self?.wait = nil; self?.say("Hold ⌘Q to quit") }
        }) { [weak self] in
            guard let app = NSWorkspace.shared.frontmostApplication else { return }
            let work = DispatchWorkItem { self?.wait = nil; app.terminate() }
            self?.wait = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
        }
    }
}

// MARK: Switches macOS keeps in different places

enum Switches {
    static var wifi: Bool? { CWWiFiClient.shared().interface().map { $0.powerOn() } }
    static func setWifi(_ on: Bool) { try? CWWiFiClient.shared().interface()?.setPower(on) }

    private static let blue = "Frameworks/IOBluetooth.framework/IOBluetooth"
    private static let blueRead = hidden("IOBluetoothPreferenceGetControllerPowerState", in: blue, as: (@convention(c) () -> Int32).self)
    private static let blueWrite = hidden("IOBluetoothPreferenceSetControllerPowerState", in: blue, as: (@convention(c) (Int32) -> Void).self)
    static var bluetooth: Bool? { blueRead.map { $0() != 0 } }
    static func setBluetooth(_ on: Bool) { blueWrite?(on ? 1 : 0) }

    private static let look = "PrivateFrameworks/SkyLight.framework/SkyLight"
    private static let lookWrite = hidden("SLSSetAppearanceThemeLegacy", in: look, as: (@convention(c) (Bool) -> Void).self)
    static var dark: Bool { UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark" }
    static func setDark(_ on: Bool) { lookWrite?(on) }

    static var desktopFiles: Bool { CFPreferencesAppSynchronize("com.apple.finder" as CFString); return CFPreferencesCopyAppValue("CreateDesktop" as CFString, "com.apple.finder" as CFString) as? Bool ?? true }
    /// Finder only looks at this when it starts, so it's started again. Its windows come back.
    static func setDesktopFiles(_ on: Bool) {
        CFPreferencesSetAppValue("CreateDesktop" as CFString, on as CFBoolean, "com.apple.finder" as CFString)
        CFPreferencesAppSynchronize("com.apple.finder" as CFString)
        Task.detached { _ = ask("/usr/bin/killall", ["Finder"]) }
    }
}

/// Batteries of things connected by Bluetooth, from macOS's own report.
struct Gadget: Equatable, Identifiable {
    let name: String, parts: [Part], connected: Bool
    struct Part: Equatable { let name: String, level: Double }
    var id: String { name }
    var level: Double? { parts.filter { $0.name != "Case" }.map(\.level).min() ?? parts.first?.level }

    /// Takes about a second, so never on the main thread.
    static func all() -> [Gadget] { read(ask("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"])) }

    static func read(_ data: Data) -> [Gadget] {
        guard let root = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        return root.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }.flatMap { $0 }.compactMap { name, value in
            guard let about = value as? [String: Any] else { return nil }
            let parts = [("Left", "device_batteryLevelLeft"), ("Right", "device_batteryLevelRight"), ("Case", "device_batteryLevelCase"), ("", "device_batteryLevelMain")].compactMap { shown, key -> Part? in
                (about[key] as? String).flatMap { Double($0.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)) }.map { Part(name: shown, level: $0 / 100) }
            }
            return Gadget(name: name, parts: parts, connected: true)
        }.sorted { $0.name < $1.name }
    }
}

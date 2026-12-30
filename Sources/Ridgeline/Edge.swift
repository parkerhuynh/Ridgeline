import AudioToolbox
import CoreAudio
import RidgelineCore
import SwiftUI

/// Light around the edge of the screen when the charger goes in or the battery runs low, and thin lines while the volume and brightness keys are pressed. Clicks pass straight through.
@MainActor final class Edge: ObservableObject {
    struct Glow: Equatable { let color: String, big: String, words: String, pulses: Bool }
    struct Level: Equatable { let bright: Bool, part: Double, off: Bool }
    @Published fileprivate var glow: Glow?
    @Published fileprivate var level: Level?
    private var panel: NSPanel?, glowEnds: DispatchWorkItem?, levelEnds: DispatchWorkItem?
    private var wasPlugged: Bool?, warned = 101

    // MARK: Battery

    /// Called whenever macOS says something about power changed, and once at the start.
    func power() {
        guard let now = Battery.now else { return }
        defer { wasPlugged = now.plugged }
        if now.plugged { warned = 101 }
        guard let before = wasPlugged else { return warned = now.percent <= 5 ? 5 : now.percent <= 10 ? 10 : 101 }
        if now.plugged, !before, Prefs.on("glowCharge") { charge(now.percent) }
        for mark in [10, 5] where !now.plugged && now.percent <= mark && warned > mark {
            warned = mark
            if Prefs.on("glowLow") { low(now.percent) }
        }
    }

    func charge(_ percent: Int) {
        var words = "Charging"
        if percent >= 100 { words = "Full" } else if let minutes = Battery.minutesToFull { words = "Charging, full by \(Date().addingTimeInterval(Double(minutes) * 60).formatted(date: .omitted, time: .shortened))" }
        light(Glow(color: "#4fd08e", big: "\(percent)%", words: words, pulses: false), for: 3.6)
    }
    func low(_ percent: Int) { light(Glow(color: "#ff6a3c", big: "\(percent)%", words: "Plug in soon", pulses: true), for: 5) }

    private func light(_ next: Glow, for seconds: Double) {
        show()
        withAnimation(.easeOut(duration: 0.7)) { glow = next }
        glowEnds?.cancel()
        glowEnds = after(seconds) { [weak self] in withAnimation(.easeInOut(duration: 1.1)) { self?.glow = nil }; self?.tidy(1.2) }
    }

    // MARK: Volume and brightness

    func show(_ next: Level) {
        show()
        withAnimation(.easeOut(duration: level == nil ? 0.2 : 0.1)) { level = next }
        levelEnds?.cancel()
        levelEnds = after(1.1) { [weak self] in withAnimation(.easeOut(duration: 0.45)) { self?.level = nil }; self?.tidy(0.5) }
    }

    private func after(_ seconds: Double, _ then: @escaping () -> Void) -> DispatchWorkItem {
        let work = DispatchWorkItem(block: then)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        return work
    }
    private func tidy(_ seconds: Double) { _ = after(seconds) { [weak self] in if let self, self.glow == nil, self.level == nil { self.panel?.orderOut(nil) } } }

    private func show() {
        if panel == nil {
            let made = desktopPanel(EdgeView(edge: self))
            made.level = .screenSaver
            made.ignoresMouseEvents = true
            panel = made
        }
        guard let screen = NSScreen.screens.first else { return }
        panel?.setFrame(screen.frame, display: true)
        panel?.orderFrontRegardless()
    }
}

private struct EdgeView: View {
    @ObservedObject var edge: Edge
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var dim = false
    var body: some View {
        ZStack {
            if let glow = edge.glow {
                let color = Color(nsColor: NSColor(hex: glow.color))
                ZStack {
                    side(color, .top, .bottom).frame(height: 150).frame(maxHeight: .infinity, alignment: .top)
                    side(color, .bottom, .top).frame(height: 210).frame(maxHeight: .infinity, alignment: .bottom)
                    side(color, .leading, .trailing).frame(width: 190).frame(maxWidth: .infinity, alignment: .leading)
                    side(color, .trailing, .leading).frame(width: 190).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .opacity(dim && glow.pulses ? 0.35 : 1)
                .onAppear { dim = false; if !still { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true } } }
                .transition(.opacity)
                VStack(spacing: 4) {
                    Text(glow.big).font(.system(size: 64, weight: .ultraLight)).monospacedDigit()
                    Text(glow.words).font(.system(size: 16))
                }
                .shadow(color: .black.opacity(0.7), radius: 14).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 300).transition(.opacity)
            }
            if let level = edge.level {
                GeometryReader { area in
                    let tall = min(area.size.height * 0.46, 420)
                    VStack(spacing: 14) {
                        Image(systemName: level.bright ? "sun.max" : level.off ? "speaker.slash" : "speaker.wave.2").font(.system(size: 15)).frame(width: 26, height: 20)
                        Capsule().fill(.white.opacity(0.24)).frame(width: 3, height: tall).overlay(alignment: .bottom) { Capsule().fill(warm).frame(width: 3, height: tall * (level.off ? 0 : level.part)) }
                    }
                    .shadow(color: .black.opacity(0.8), radius: 6).padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: level.bright ? .leading : .trailing)
                }
                .transition(.opacity)
            }
        }
        .accessibilityHidden(true)
    }
    private func side(_ color: Color, _ from: UnitPoint, _ to: UnitPoint) -> LinearGradient {
        LinearGradient(stops: [.init(color: color.opacity(0.55), location: 0), .init(color: color.opacity(0.2), location: 0.4), .init(color: color.opacity(0), location: 1)], startPoint: from, endPoint: to)
    }
}

/// The built-in screen's brightness. macOS has no public way to change it.
enum Brightness {
    private static let folder = "PrivateFrameworks/DisplayServices.framework/DisplayServices"
    private static let read = hidden("DisplayServicesGetBrightness", in: folder, as: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self)
    private static let write = hidden("DisplayServicesSetBrightness", in: folder, as: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self)
    /// nil on a screen that doesn't let the Mac dim it.
    static var now: Double? {
        var value: Float = 0
        return read?(CGMainDisplayID(), &value) == 0 ? Double(value) : nil
    }
    @discardableResult static func set(_ part: Double) -> Bool { write?(CGMainDisplayID(), Float(min(max(part, 0), 1))) == 0 }
}

/// Answers the volume and brightness keys, so Ridgeline's line shows instead of Apple's box. Any key it can't handle goes to macOS as usual.
@MainActor final class LevelKeys {
    private let edge: Edge
    private var tap: CFMachPort?, source: CFRunLoopSource?, watch: Any?
    init(edge: Edge) { self.edge = edge }

    func match() {
        let on = Prefs.on("levels") && Snapper.allowed, watches = Prefs.on("levels") && !on
        if watches, watch == nil {
            // Without the permission macOS still answers the keys and shows its own box, and the line follows along where macOS says the key was pressed.
            watch = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
                guard event.subtype.rawValue == 8, event.data1 >> 8 & 0xFF == 0xA else { return }
                let code = event.data1 >> 16 & 0xFFFF
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { MainActor.assumeIsolated { self?.follow(code) } }
            }
        } else if !watches, let old = watch { NSEvent.removeMonitor(old); watch = nil }
        guard on != (tap != nil) else { return }
        if !on {
            if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            (tap, source) = (nil, nil)
            return
        }
        guard let made = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << 14, callback: { _, type, event, me in
            let keys = Unmanaged<LevelKeys>.fromOpaque(me!).takeUnretainedValue()
            let used = MainActor.assumeIsolated { () -> Bool in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let tap = keys.tap { CGEvent.tapEnable(tap: tap, enable: true) }; return false }
                return keys.pressed(event)
            }
            return used ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = made
        source = CFMachPortCreateRunLoopSource(nil, made, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func follow(_ code: Int) {
        switch code {
        case 0, 1, 7: if let now = SystemVolume.get() { let off = SystemVolume.muted == true || now <= 0.001; edge.show(.init(bright: false, part: Double(now), off: off)) }
        case 2, 3: if let now = Brightness.now { edge.show(.init(bright: true, part: now, off: false)) }
        default: break
        }
    }

    private func pressed(_ event: CGEvent) -> Bool {
        guard let key = NSEvent(cgEvent: event), key.type == .systemDefined, key.subtype.rawValue == 8 else { return false }
        let code = key.data1 >> 16 & 0xFFFF, down = key.data1 >> 8 & 0xFF == 0xA
        let step = key.modifierFlags.isSuperset(of: [.shift, .option]) ? 1.0 / 64 : 1.0 / 16
        switch code {
        case 0, 1: // volume up and down
            guard let now = SystemVolume.get(), SystemVolume.canSet else { return false }
            if down {
                let next = min(max(Double(now) + (code == 0 ? step : -step), 0), 1)
                SystemVolume.set(Float(next))
                SystemVolume.muted = next <= 0.001
                edge.show(.init(bright: false, part: next, off: next <= 0.001))
            }
        case 7:
            guard let muted = SystemVolume.muted else { return false }
            if down { SystemVolume.muted = !muted; edge.show(.init(bright: false, part: Double(SystemVolume.get() ?? 0), off: !muted)) }
        case 2, 3: // brightness up and down
            guard let now = Brightness.now else { return false }
            if down {
                let next = min(max(now + (code == 2 ? step : -step), 0), 1)
                guard Brightness.set(next) else { return false }
                edge.show(.init(bright: true, part: next, off: false))
            }
        default: return false
        }
        return true
    }
}

extension SystemVolume {
    private static func at(_ what: AudioObjectPropertySelector) -> AudioObjectPropertyAddress { AudioObjectPropertyAddress(mSelector: what, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain) }
    static var canSet: Bool {
        var address = at(kAudioHardwareServiceDeviceProperty_VirtualMainVolume), can: DarwinBoolean = false
        return AudioObjectIsPropertySettable(output(), &address, &can) == noErr && can.boolValue
    }
    /// nil for a device without a mute of its own.
    static var muted: Bool? {
        get {
            var address = at(kAudioDevicePropertyMute), on: UInt32 = 0, size = UInt32(4)
            return AudioObjectGetPropertyData(output(), &address, 0, nil, &size, &on) == noErr ? on != 0 : nil
        }
        set {
            var address = at(kAudioDevicePropertyMute), on: UInt32 = newValue == true ? 1 : 0
            AudioObjectSetPropertyData(output(), &address, 0, nil, 4, &on)
        }
    }
}

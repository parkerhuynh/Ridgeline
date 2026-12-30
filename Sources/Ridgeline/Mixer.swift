import AppKit
import CoreAudio
import RidgelineCore
import SwiftUI

/// Volume for each app. An app at full volume is left completely alone; anything else is passed through here and made quieter or louder on the way to the speakers.
@MainActor final class Mixer: ObservableObject {
    struct App: Identifiable, Equatable { let id: String, name: String, url: URL?, sounding: Bool }
    @Published private(set) var apps: [App] = []
    @Published private(set) var levels: [String: Double] = Prefs.store.dictionary(forKey: "mix") as? [String: Double] ?? [:]
    @Published private(set) var problem: String?
    private var taps: [String: AnyObject] = [:]

    func level(_ id: String) -> Double { levels[id] ?? 1 }

    func set(_ id: String, _ level: Double) {
        levels[id] = abs(level - 1) < 0.02 ? nil : min(max(level, 0), 1.5)
        Prefs.store.set(levels, forKey: "mix")
        look()
    }

    /// Finds what's making sound, and keeps every chosen level in place as apps come and go.
    func look() {
        guard #available(macOS 14.2, *) else { return problem = "Needs macOS 14.2 or newer" }
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        var found: [String: (app: NSRunningApplication, all: [AudioObjectID], sounding: Bool)] = [:]
        for process in Sound.processes {
            guard var bundle = Sound.text(process, kAudioProcessPropertyBundleID) else { continue }
            if bundle.hasPrefix("com.apple.WebKit") { bundle = "com.apple.Safari" } // Safari plays through a helper
            guard let app = running.first(where: { $0.bundleIdentifier.map { bundle == $0 || bundle.hasPrefix($0 + ".") } ?? false }), let id = app.bundleIdentifier else { continue }
            let on = (Sound.read(process, kAudioProcessPropertyIsRunningOutput, UInt32(0)) ?? 0) != 0
            found[id] = (app, (found[id]?.all ?? []) + [process], (found[id]?.sounding ?? false) || on)
        }
        let next = found.filter { $0.value.sounding || levels[$0.key] != nil }.map { App(id: $0.key, name: $0.value.app.localizedName ?? $0.key, url: $0.value.app.bundleURL, sounding: $0.value.sounding) }.sorted { $0.name < $1.name }
        if next != apps { apps = next }

        let speaker = Sound.speaker
        for (id, tap) in taps {
            guard let tap = tap as? Tap else { continue }
            if levels[id] == nil || found[id] == nil || tap.processes != found[id]!.all.sorted() || tap.speaker != speaker { tap.stop(); taps[id] = nil }
        }
        for (id, level) in levels {
            guard let now = found[id], now.sounding || taps[id] != nil else { continue }
            if let tap = taps[id] as? Tap { tap.level = Float(level); tap.settle(); continue }
            guard let speaker, let tap = Tap(now.all.sorted(), speaker) else { problem = "macOS wouldn't let Ridgeline change this app's sound"; continue }
            tap.level = Float(level)
            taps[id] = tap
        }
        let waiting = taps.values.contains { ($0 as? Tap)?.waitedTooLong == true }
        let said = waiting ? "Ridgeline needs your permission to change the sound of single apps" : nil
        if said != problem { problem = said; if waiting { Permissions.ask(.sound) } }
    }

    func stop() {
        if #available(macOS 14.2, *) { taps.values.forEach { ($0 as? Tap)?.stop() } }
        taps = [:]
    }
}

/// Reading things from Core Audio.
enum Sound {
    static func at(_ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func read<T>(_ id: AudioObjectID, _ what: AudioObjectPropertySelector, _ start: T) -> T? {
        var at = at(what), value = start, size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(id, &at, 0, nil, &size, $0) } == noErr ? value : nil
    }
    static func text(_ id: AudioObjectID, _ what: AudioObjectPropertySelector) -> String? {
        var at = at(what), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        return AudioObjectGetPropertyData(id, &at, 0, nil, &size, &value) == noErr ? value?.takeRetainedValue() as String? : nil
    }
    static func list(_ what: AudioObjectPropertySelector) -> [AudioObjectID] {
        var at = at(what), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &at, 0, nil, &size) == noErr, size > 0 else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(system, &at, 0, nil, &size, &all) == noErr ? all : []
    }
    @available(macOS 14.2, *) static var processes: [AudioObjectID] { list(kAudioHardwarePropertyProcessObjectList) }
    /// The chosen speaker's own name for itself.
    static var speaker: String? { read(system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)).flatMap { text($0, kAudioDevicePropertyDeviceUID) } }

    /// Everything sound can come out of. Ridgeline's own helpers for each app's volume are left out.
    static var speakers: [(id: AudioObjectID, name: String, on: Bool)] {
        let now = read(system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
        return list(kAudioHardwarePropertyDevices).compactMap { id in
            var streams = at(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput), size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &size) == noErr, size > 0, let name = text(id, kAudioObjectPropertyName), name != "Ridgeline", read(id, kAudioDevicePropertyIsHidden, UInt32(0)) != 1 else { return nil }
            return (id, name, id == now)
        }
    }
    static func use(_ speaker: AudioObjectID) {
        var at = at(kAudioHardwarePropertyDefaultOutputDevice), id = speaker
        AudioObjectSetPropertyData(system, &at, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id)
    }

    /// Headphones and speakers connected by Bluetooth, by name.
    static var bluetooth: Set<String> {
        Set(list(kAudioHardwarePropertyDevices).filter { [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(read($0, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0) }.compactMap { text($0, kAudioObjectPropertyName) })
    }
}

/// One app's sound, taken before it reaches the speakers. macOS puts everything back the moment this stops, even after a crash.
@available(macOS 14.2, *) @MainActor private final class Tap {
    let processes: [AudioObjectID], speaker: String
    private let about: CATapDescription, began = Date()
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown), run: AudioDeviceIOProcID?
    /// Shared with the sound thread: [how loud, whether anything was heard, whether to play].
    private let shared = UnsafeMutablePointer<Float>.allocate(capacity: 3)
    var level: Float { get { shared[0] } set { shared[0] = newValue } }
    /// Nothing but silence means macOS hasn't given permission. Until something is heard, the app keeps playing by itself.
    var waitedTooLong: Bool { shared[1] == 0 && Date().timeIntervalSince(began) > 4 }

    init?(_ processes: [AudioObjectID], _ speaker: String) {
        (self.processes, self.speaker) = (processes, speaker)
        shared.initialize(repeating: 0, count: 3)
        shared[0] = 1
        about = CATapDescription(stereoMixdownOfProcesses: processes)
        about.uuid = UUID()
        about.isPrivate = true
        about.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(about, &tap) == noErr else { shared.deallocate(); return nil }
        let both: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ridgeline", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceMainSubDeviceKey: speaker,
            kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: speaker]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: about.uuid.uuidString]],
        ]
        let shared = shared
        guard AudioHardwareCreateAggregateDevice(both as CFDictionary, &device) == noErr,
              AudioDeviceCreateIOProcIDWithBlock(&run, device, nil, { _, input, _, output, _ in Self.pass(input, output, shared) }) == noErr, AudioDeviceStart(device, run) == noErr else { stop(); return nil }
    }

    /// Runs on the sound thread, so it only copies numbers.
    private nonisolated static func pass(_ input: UnsafePointer<AudioBufferList>, _ output: UnsafeMutablePointer<AudioBufferList>, _ shared: UnsafeMutablePointer<Float>) {
        let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)), to = UnsafeMutableAudioBufferListPointer(output)
        for one in to { if let data = one.mData { memset(data, 0, Int(one.mDataByteSize)) } }
        guard let source = from.last, let samples = source.mData?.assumingMemoryBound(to: Float.self), source.mNumberChannels > 0 else { return } // the app's own sound comes after any microphone on the same device
        let wide = Int(source.mNumberChannels), frames = Int(source.mDataByteSize) / 4 / wide, level = shared[0]
        if shared[1] == 0 { for i in 0..<frames * wide where samples[i] != 0 { shared[1] = 1; break } }
        guard shared[2] == 1 else { return }
        var channel = 0
        for one in to {
            let across = Int(one.mNumberChannels)
            guard across > 0, let data = one.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let count = min(frames, Int(one.mDataByteSize) / 4 / across)
            for c in 0..<across where channel + c < 2 { let side = min(channel + c, wide - 1); for i in 0..<count { data[i * across + c] = max(-1, min(1, samples[i * wide + side] * level)) } }
            channel += across
        }
    }

    /// Once its sound really arrives here, the app stops playing by itself and this takes over.
    func settle() {
        guard shared[1] == 1, shared[2] == 0 else { return }
        about.muteBehavior = .mutedWhenTapped
        var at = Sound.at(kAudioTapPropertyDescription), next = about
        let done = withUnsafeMutablePointer(to: &next) { AudioObjectSetPropertyData(tap, &at, 0, nil, UInt32(MemoryLayout<CATapDescription>.size), $0) }
        if done == noErr { shared[2] = 1 }
    }

    private var stopped = false
    func stop() {
        guard !stopped else { return }
        stopped = true
        if device != kAudioObjectUnknown {
            if let run { AudioDeviceStop(device, run); AudioDeviceDestroyIOProcID(device, run) }
            AudioHardwareDestroyAggregateDevice(device)
        }
        AudioHardwareDestroyProcessTap(tap)
        let old = shared
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { old.deallocate() } // after any last call from the sound thread
    }
}

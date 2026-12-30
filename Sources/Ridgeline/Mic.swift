import CoreAudio
import Foundation

/// One switch for the microphone that works in any call, because it's the Mac's own.
@MainActor final class Mic: ObservableObject {
    @Published private(set) var muted = false
    @Published private(set) var inUse = false
    private var before: [AudioObjectID: Float32] = [:] // levels to put back, for microphones with no mute of their own

    private static func address(_ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static func read<T>(_ id: AudioObjectID, _ at: AudioObjectPropertyAddress, _ start: T) -> T? {
        var at = at, value = start, size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(id, &at, 0, nil, &size, $0) } == noErr ? value : nil
    }
    private static func write<T>(_ id: AudioObjectID, _ at: AudioObjectPropertyAddress, _ value: T) -> Bool {
        var at = at, value = value, can: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(id, &at, &can) == noErr, can.boolValue else { return false }
        return withUnsafeMutablePointer(to: &value) { AudioObjectSetPropertyData(id, &at, 0, nil, UInt32(MemoryLayout<T>.size), $0) } == noErr
    }

    /// Every device that can hear, not just the chosen one, since a call can pick its own.
    private static var devices: [AudioObjectID] {
        var at = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &at, 0, nil, &size) == noErr, size > 0 else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &at, 0, nil, &size, &all) == noErr else { return [] }
        return all.filter {
            var streams = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput), bytes: UInt32 = 0
            return AudioObjectGetPropertyDataSize($0, &streams, 0, nil, &bytes) == noErr && bytes > 0
        }
    }

    /// Returns false when a microphone couldn't be turned off.
    @discardableResult func set(_ off: Bool) -> Bool {
        let mute = Self.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput), level = Self.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput)
        var all = true
        for id in Self.devices {
            if Self.write(id, mute, UInt32(off ? 1 : 0)) { continue }
            if off {
                guard let now = Self.read(id, level, Float32(0)) else { all = false; continue }
                if before[id] == nil { before[id] = now }
                all = Self.write(id, level, Float32(0)) && all
            } else if let old = before.removeValue(forKey: id) { _ = Self.write(id, level, old) }
        }
        muted = off
        return all
    }

    /// Catches a microphone plugged in while muted, and notices when another app is listening.
    func tick() {
        let devices = Self.devices
        let on = devices.contains { Self.read($0, Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere), UInt32(0)) ?? 0 != 0 }
        var others = on
        if on, #available(macOS 14.2, *) { // Ridgeline's own listening doesn't count
            others = Sound.processes.contains { Sound.read($0, kAudioProcessPropertyIsRunningInput, UInt32(0)) ?? 0 != 0 && Sound.read($0, kAudioProcessPropertyPID, pid_t(0)) != getpid() }
        }
        if others != inUse { inUse = others }
        if muted { set(true) }
    }
}

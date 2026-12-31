import AppKit
import AVFoundation
import Combine
import CoreAudio
import IOKit.ps
import SwiftUI
import VantageCore

/// Something the assistant was asked to bring up later.
struct Notice { let icon: String, title: String, text: String, actionName: String, action: () -> Void
    init(icon: String, title: String, text: String, actionName: String, action: @escaping () -> Void) { (self.icon, self.title, self.text, self.actionName, self.action) = (icon, title, text, actionName, action) }
}

/// Vantage's voice and assistant, living in Ridgeline. Its answers appear in the notch.
final class Voice: ObservableObject {
    enum Answer { case done(String?), say(String), no }
    struct Playing { let title: String, artist: String, id: String?, playing: Bool, changed: Date }

    let assistant = Assistant(), jukebox = Jukebox()
    /// Types into the app in front.
    let dictation = Dictation()
    /// Writes in the notch's scratchpad.
    let memo = Dictation()
    /// Hold a key to type by voice in any app.
    let talk = Talk()
    @Published var notebook = Notebook() { didSet { save("voiceBook", notebook) } }
    @Published var voicePrint: VoicePrint? { didSet { save("voicePrint", voicePrint) } }

    /// What only Ridgeline can do or knows.
    var house: (Order) -> Answer = { _ in .no }
    var playing: () -> Playing? = { nil }
    var remind: (Notice) -> Void = { _ in }
    var changed: () -> Void = {}
    var trouble: (String) -> Void = { _ in }

    var assistantOn: Bool { Prefs.on("voice") }
    var wakeWord: Bool { Prefs.on("voiceName") }
    var smart: Bool { Prefs.on("voiceSmart") }
    var canInterrupt: Bool { Prefs.on("voiceInterrupt") }
    var keepListening: Bool { Prefs.on("voiceGoOn") }
    var useNatural: Bool { Prefs.on("voiceGeorge") }
    var onlyMe: Bool { Prefs.on("voiceOnly") }
    var useGmail: Bool { Prefs.on("voiceGmail") }
    var useSpotify: Bool { Prefs.text("voicePlayer") == "Spotify" }
    var answerSeconds: Double { 4 }

    static let vantageApp = "io.github.parkerhuynh.neonmouse"
    /// Two assistants answering to the same name would talk over each other.
    static var vantageIsOpen: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: vantageApp).isEmpty }

    private var watching: [AnyCancellable] = [], waiting = false, held: Date?, fresh = true

    init() {
        bringOver()
        func load<T: Decodable>(_ key: String) -> T? { Prefs.store.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        if let book: Notebook = load("voiceBook") { notebook = book }
        voicePrint = load("voicePrint")
        assistant.model = self
        jukebox.model = self
        assistant.voiceID.onLearned = { [weak self] in self?.voicePrint = $0; Prefs.store.set(true, forKey: "voiceOnly") }
        assistant.voiceID.onChange = { [weak self] in self?.assistant.earTaken = $0 }
        dictation.onChange = { [weak self] in self?.assistant.earTaken = $0 }
        talk.ear.onChange = { [weak self] in self?.assistant.earTaken = $0; self?.talk.heard($0) }
        talk.starts = { [weak self] in self?.assistant.dismiss() }
        talk.say = { [weak self] in self?.trouble($0) }
        memo.onChange = { [weak self] on in
            self?.assistant.earTaken = on
            if on, self?.held == nil { DispatchQueue.main.async { self?.memo.stop() } } // let go while macOS was still asking about the microphone
        }
        memo.typesIntoApps = false
        memo.type = { [weak self] words in
            Notes.add(self?.fresh == true ? (Notes.opener ?? "") + words.trimmingCharacters(in: .whitespaces) : words)
            self?.fresh = false
        }
        memo.key = { if $0 == "enter" { Notes.add("\n") } else if $0 == "backspace" { Notes.takeBack() } }
        for change in [assistant.objectWillChange, dictation.objectWillChange, memo.objectWillChange, talk.ear.objectWillChange, talk.objectWillChange] {
            change.sink { [weak self] _ in
                self?.objectWillChange.send()
                DispatchQueue.main.async { // once the new value is in
                    guard let self else { return }
                    self.changed()
                    for one in [self.memo, self.dictation, self.talk.ear] { if let problem = one.problem { one.problem = nil; self.trouble(problem) } }
                }
            }.store(in: &watching)
        }
    }

    /// The first time, takes along what Vantage was taught. Vantage keeps its own copy.
    private func bringOver() {
        guard !Prefs.on("voiceMoved"), let old = UserDefaults(suiteName: Self.vantageApp) else { return }
        Prefs.store.set(true, forKey: "voiceMoved")
        for (from, to) in [("notebook", "voiceBook"), ("voicePrint", "voicePrint")] { if let data = old.data(forKey: from) { Prefs.store.set(data, forKey: to) } }
        for (from, to) in [("wakeWord", "voiceName"), ("onlyMe", "voiceOnly"), ("smart", "voiceSmart"), ("useNatural", "voiceGeorge"), ("keepListening", "voiceGoOn"), ("canInterrupt", "voiceInterrupt"), ("useGmail", "voiceGmail")] {
            if let value = old.object(forKey: from) as? Bool { Prefs.store.set(value, forKey: to) }
        }
        if let spotify = old.object(forKey: "useSpotify") as? Bool { Prefs.store.set(spotify ? "Spotify" : "Music", forKey: "voicePlayer") }
    }
    private func save<T: Encodable>(_ key: String, _ value: T) { Prefs.store.set(try? JSONEncoder().encode(value), forKey: key) }

    /// Starts or stops waiting for "Hey Vantage", as the settings say. Safe to call often.
    func match(quietly testing: Bool) {
        let wait = assistantOn && wakeWord && !assistant.isUnsure && !testing && !Self.vantageIsOpen
        guard wait != waiting else { return }
        waiting = wait
        wait ? assistant.startWaiting() : assistant.stopWaiting()
    }

    // MARK: Holding a key to write a note

    func holdMemo() {
        guard !memo.on else { return memo.finish() } // a press that got stuck
        held = Date()
        fresh = true
        assistant.dismiss()
        memo.start()
    }
    func releaseMemo() {
        defer { held = nil }
        guard memo.on, let held, Date().timeIntervalSince(held) > 0.35 else { return memo.stop() }
        memo.finish()
    }

    // MARK: What the notch shows

    var isActive: Bool { memo.on || dictation.on || talk.ear.on || talk.tidying || assistant.state != .idle }
    var isHearing: Bool { memo.on || dictation.on || talk.ear.on || assistant.state == .listening }
    var words: String {
        if memo.on { return memo.hearing.isEmpty ? "Talk, then let go. It goes in your notes." : memo.hearing }
        if talk.ear.on { return talk.ear.hearing.isEmpty ? "Talk, then let go. It types where your cursor is." : talk.ear.hearing }
        if talk.tidying { return "Typing it" }
        if dictation.on { return dictation.hearing.isEmpty ? "Typing what you say. Say “stop dictating” to finish." : dictation.hearing }
        return assistant.caption
    }
    func stop() {
        memo.finish()
        dictation.stop()
        talk.cancel()
        assistant.dismiss()
    }
}

/// Moves and clicks the pointer. Places are measured from the top left of the main screen.
enum Pointer {
    static func send(_ kind: CGEventType, _ at: CGPoint, count: Int = 1, right: Bool = false) {
        let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: at, mouseButton: right ? .right : .left)
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
        event?.post(tap: .cghidEventTap)
    }
    static func click(_ at: CGPoint, times: Int = 1, right: Bool = false) {
        for i in 1...times { send(right ? .rightMouseDown : .leftMouseDown, at, count: i, right: right); send(right ? .rightMouseUp : .leftMouseUp, at, count: i, right: right) }
    }
    static func scroll(_ by: Double) { CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(by), wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap) }
}

enum WindowGrabber {
    static func area() -> CGRect? {
        let pointer = NSEvent.mouseLocation, all = NSScreen.screens
        guard let main = all.first, let screen = all.first(where: { $0.frame.contains(pointer) }) else { return nil }
        let area = screen.visibleFrame
        return CGRect(x: area.minX, y: main.frame.maxY - area.maxY, width: area.width, height: area.height)
    }
    static func set(_ window: AXUIElement, _ frame: CGRect) { _ = AppWindow(element: window).move(to: frame, in: area() ?? frame) }
    static func frame(of element: AXUIElement) -> CGRect? { AppWindow(element: element).frame }
}

enum MacLoad {
    private static var before: (busy: UInt32, idle: UInt32)?
    /// 0 to 1, since the last time this was asked. The first answer is since the Mac started.
    static var processor: Double {
        var info = host_cpu_load_info(), count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) } }
        guard ok == KERN_SUCCESS else { return 0 }
        let busy = info.cpu_ticks.0 &+ info.cpu_ticks.1 &+ info.cpu_ticks.3, idle = info.cpu_ticks.2, old = before ?? (0, 0)
        before = (busy, idle)
        let worked = Double(busy &- old.busy), rested = Double(idle &- old.idle) // the counters wrap around
        return worked + rested > 0 ? worked / (worked + rested) : 0
    }
    /// What apps and macOS can't give back, the way Activity Monitor counts it, in bytes.
    static var memory: (used: Double, all: Double) {
        var info = vm_statistics64(), count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) } }
        let all = Double(ProcessInfo.processInfo.physicalMemory)
        guard ok == KERN_SUCCESS else { return (0, all) }
        let pages = Double(info.internal_page_count) - Double(info.purgeable_count) + Double(info.wire_count) + Double(info.compressor_page_count)
        return (min(max(pages, 0) * Double(getpagesize()), all), all)
    }
}

enum SystemVolume {
    private static var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    static func output() -> AudioObjectID {
        var device = AudioObjectID(kAudioObjectUnknown), bytes = UInt32(MemoryLayout<AudioObjectID>.size)
        var which = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
                                               mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &which, 0, nil, &bytes, &device)
        return device
    }

    static func get() -> Float? {
        var volume: Float = 0, bytes = UInt32(MemoryLayout<Float>.size)
        return AudioObjectGetPropertyData(output(), &address, 0, nil, &bytes, &volume) == noErr ? volume : nil
    }

    static func set(_ volume: Float) {
        var value = min(max(volume, 0), 1)
        AudioObjectSetPropertyData(output(), &address, 0, nil, UInt32(MemoryLayout<Float>.size), &value)
    }
}

import AppKit
import AVFoundation
import CoreAudio
import RidgelineCore
import SwiftUI
import Translation

/// Words for whatever the Mac is playing, or for the room, low on the screen. Nothing is kept.
@MainActor final class Captions: ObservableObject {
    @Published private(set) var on = false
    @Published private(set) var lines: [CaptionLines.Line] = []
    @Published private(set) var first: [CaptionLines.Line] = [] // what was really said, above its translation
    @Published private(set) var note = ""
    var say: (String) -> Void = { _ in }

    private var spoken = CaptionLines(), translated = CaptionLines()
    private var waiting: [String] = [], live = "", works = false, heardAt = Date.distantPast // what the translator still has to do, and whether it can
    private var hearing: AnyObject?, source: (() -> Void)?, stillThere: () -> Bool = { true }
    private var panel: NSPanel?, chosen: [String] = [], look = "", turn = 0

    static var from: Locale { Prefs.text("captionFrom").isEmpty ? .current : Locale(identifier: Prefs.text("captionFrom")) }
    /// nil when there's nothing to translate.
    static var to: String? {
        let to = Prefs.text("captionTo")
        return to.isEmpty || Locale.Language(identifier: to).minimalIdentifier == from.language.minimalIdentifier ? nil : to
    }
    static var room: Bool { Prefs.text("captionHears") == "The room" }
    static var size: CGFloat { Prefs.number("captionSize") }
    static var width: CGFloat { min(size * 34, (NSScreen.main?.frame.width ?? 1440) * 0.8) }
    private static func fits(_ size: CGFloat) -> (String) -> Bool {
        let font = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: size, weight: .semibold)]
        return { ($0 as NSString).size(withAttributes: font).width <= width }
    }

    func toggle() { on ? stop() : start() }

    private func start() {
        guard #available(macOS 26, *) else { return say("Live captions need macOS 26 or newer") }
        if Self.room, Permissions.microphone.state != .on { Permissions.ask(.microphone); return say("Allow the microphone, then turn captions on again") }
        if !Self.room, Permissions.sound.state != .on { Permissions.ask(.sound); return say("Allow Ridgeline to hear the Mac's sound, then turn captions on again") }
        on = true
        chosen = Self.choices
        show()
        begin()
    }

    private static var choices: [String] { ["captionFrom", "captionTo", "captionHears"].map(Prefs.text) }

    @available(macOS 26, *) private func begin(_ file: URL? = nil) {
        turn += 1
        let mine = turn, from = Self.from
        clear()
        note = "Getting ready"
        Task {
            do {
                let ear = try await Hearing(from) { [weak self] part in
                    if self?.turn == mine { self?.note = "Downloading \(Self.name(from.identifier)), once. \(Int(part * 100))%" }
                } heard: { [weak self] words, settled in
                    if self?.turn == mine { self?.hear(words, settled) }
                } failed: { [weak self] error in
                    NSLog("Captions stopped: \(error)")
                    if self?.turn == mine { self?.stop(); self?.say("Captions stopped. Turn them on again") }
                }
                guard on, turn == mine else { return ear.stop() }
                hearing = ear
                if let file { try Self.play(file, into: ear) } else { try listen(ear) }
                note = Self.room ? "Listening to the room" : "Captions are on"
                heardAt = Date()
            } catch {
                NSLog("Captions could not start: \(error)")
                guard turn == mine else { return }
                stop()
                switch error {
                case Hearing.Trouble.language: say("Captions don't know \(Self.name(from.identifier)) yet")
                case Hearing.Trouble.sound: say(Self.room ? "No microphone found" : "macOS wouldn't let Ridgeline hear the Mac's sound")
                default: say("Captions couldn't start. A new language needs the internet once")
                }
            }
        }
    }

    @available(macOS 26, *) private func listen(_ ear: Hearing) throws {
        if Self.room {
            let engine = try Self.microphone(into: ear)
            source = { engine.inputNode.removeTap(onBus: 0); engine.stop() }
            stillThere = { engine.isRunning } // it stops when another microphone takes over
        } else {
            guard let sound = MacSound({ ear.add($0) }) else { throw Hearing.Trouble.sound }
            source = { sound.stop() }
            stillThere = { sound.isCurrent }
        }
    }

    @available(macOS 26, *) nonisolated private static func microphone(into ear: Hearing) throws -> AVAudioEngine {
        let engine = AVAudioEngine(), format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Hearing.Trouble.sound }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { sound, _ in ear.add(sound) }
        try engine.start()
        return engine
    }

    /// For the build's own check, where nothing plays: captions for a sound file, at the speed it was spoken.
    func demo(_ file: URL) {
        guard #available(macOS 26, *) else { return }
        on = true
        chosen = Self.choices
        show()
        begin(file)
    }
    @available(macOS 26, *) private static func play(_ file: URL, into ear: Hearing) throws {
        let sound = try AVAudioFile(forReading: file), format = sound.processingFormat, some = AVAudioFrameCount(format.sampleRate / 10)
        Task.detached {
            while sound.framePosition < sound.length, let part = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: some) { try sound.read(into: part, frameCount: some); ear.add(part); try await Task.sleep(for: .seconds(0.1)) }
            for _ in 0..<30 { if let hush = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: some) { hush.frameLength = some; ear.add(hush); try await Task.sleep(for: .seconds(0.1)) } }
        }
    }

    private func hush() {
        source?()
        source = nil
        if #available(macOS 26, *) { (hearing as? Hearing)?.stop() }
        hearing = nil
    }

    func stop() {
        guard on else { return }
        on = false
        turn += 1
        hush()
        clear()
        note = ""
        panel?.orderOut(nil)
    }

    // MARK: The words

    private func hear(_ words: String, _ settled: Bool) {
        if CommandLine.arguments.contains("--test"), settled { NSLog("caption: \(words)") }
        note = ""
        heardAt = Date()
        if settled { spoken.settle(words, fits: Self.fits(small)) } else { spoken.live = words }
        if Self.to != nil {
            if settled { waiting.append(words) }
            live = settled ? "" : words
        }
        draw()
    }

    private var small: CGFloat { Self.to == nil || !works ? Self.size : Self.size * 0.62 }

    private func draw() {
        let count = Int(Prefs.number("captionLines")), whole = Self.to != nil && works // until then, the words as they were said are better than none
        let main = whole ? translated.last(count, fits: Self.fits(Self.size)) : spoken.last(count, fits: Self.fits(small))
        let above = whole && Prefs.on("captionBoth") ? spoken.last(1, fits: Self.fits(small)) : []
        if main != lines { lines = main }
        if above != first { first = above }
        let empty = lines.isEmpty && first.isEmpty && note.isEmpty && !over
        if panel?.ignoresMouseEvents != empty { panel?.ignoresMouseEvents = empty }
    }

    private func clear() {
        (spoken, translated, waiting, live) = (.init(), .init(), [], "")
        draw()
    }

    /// Settled words in order, and in between, a first try at the ones still being said.
    @available(macOS 26, *) func translate(with first: TranslationSession) async {
        var session = first
        var tried = ""
        works = false
        while !Task.isCancelled {
            let mine = turn
            do {
                if let next = waiting.first {
                    let answer = try await session.translate(next).targetText
                    begins()
                    guard mine == turn, waiting.first == next else { continue }
                    waiting.removeFirst()
                    if CommandLine.arguments.contains("--test") { NSLog("translated: \(answer)") }
                    translated.settle(answer, fits: Self.fits(Self.size))
                    draw()
                } else if live != tried, !live.isEmpty {
                    tried = live
                    let answer = try await session.translate(tried).targetText
                    begins()
                    guard mine == turn, waiting.isEmpty, !live.isEmpty else { continue }
                    translated.live = answer
                    draw()
                }
                try await Task.sleep(for: .seconds(0.3))
            } catch {
                guard !Task.isCancelled else { return }
                NSLog("Captions could not be translated: \(error)")
                works = false
                clear()
                guard let to = Self.to else { return }
                let from = Self.from.language, into = Locale.Language(identifier: to)
                guard await LanguageAvailability().status(from: from, to: into) == .supported else { return say("Captions can't translate into \(Self.name(to))") }
                say("\(Self.name(to)) starts once it has downloaded")
                while await LanguageAvailability().status(from: from, to: into) != .installed { do { try await Task.sleep(for: .seconds(4)) } catch { return } }
                session = TranslationSession(installedSource: from, target: into)
                waiting = []
            }
        }
    }

    /// The first translation takes the place of the spoken words, which then get smaller lines.
    private func begins() {
        guard !works else { return }
        works = true
        spoken = .init()
    }

    static func name(_ code: String) -> String { Locale.current.localizedString(forIdentifier: code) ?? code }

    // MARK: Keeping up

    /// Called every second and after any setting changes.
    func match() {
        guard on else { return }
        if chosen != Self.choices { // another language or another source
            hush()
            on = false
            return start()
        }
        if source != nil, !stillThere(), #available(macOS 26, *) { // other speakers, or another microphone
            source?()
            source = nil
            if let ear = hearing as? Hearing { do { try listen(ear) } catch { stop(); say("Captions lost the sound") } }
        }
        let now = Self.looks
        if now != look { show(); clear() } // lines set for another size wouldn't fit
        if hearing != nil, Date().timeIntervalSince(heardAt) > 5, !lines.isEmpty || !note.isEmpty { note = ""; clear() }
    }

    private static var looks: String { ["captionSize", "captionLines", "captionBoth", "captionPlace"].map(Prefs.text).joined(separator: " ") }

    /// While the pointer is here, clicks land here too, even between two sentences.
    fileprivate var over = false { didSet { draw() } }

    private func show() {
        look = Self.looks
        if panel == nil {
            let made = desktopPanel(CaptionsView(captions: self))
            made.level = .statusBar
            made.appearance = NSAppearance(named: .darkAqua) // for macOS's own question about downloading a language
            panel = made
            NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: made, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.moved() } }
        }
        guard let panel, let screen = (panel.isVisible ? panel.screen : nil) ?? NSScreen.main else { return }
        let size = CGSize(width: Self.width + 124, height: 84 + Self.size * (1.3 * Prefs.number("captionLines") + (Self.to != nil && Prefs.on("captionBoth") ? 0.9 : 0)) + 28)
        let place = Prefs.text("captionPlace").split(separator: ",").compactMap { Double($0) }, room = screen.visibleFrame
        let middle = place.count == 2 ? screen.frame.minX + screen.frame.width * place[0] : room.midX, foot = place.count == 2 ? screen.frame.minY + screen.frame.height * place[1] : max(room.minY, screen.frame.minY + 90) - 10 // clear of the dock, under the shade's soft edge
        panel.setFrame(NSRect(x: min(max(middle - size.width / 2, room.minX), max(room.minX, room.maxX - size.width)), y: min(max(foot, screen.frame.minY), room.maxY - size.height), width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    /// Stays where you drag it, as a part of the screen so it fits another one too.
    private func moved() {
        guard NSEvent.pressedMouseButtons != 0, let panel, let screen = panel.screen?.frame else { return }
        Prefs.store.set("\((panel.frame.midX - screen.minX) / screen.width),\((panel.frame.minY - screen.minY) / screen.height)", forKey: "captionPlace")
        look = Self.looks
    }
}

/// Everything the Mac plays, copied on its way to the speakers and left as it was. Ridgeline's own sound is left out: it carries other apps' sound when their volume is changed here.
@available(macOS 14.2, *) private final class MacSound {
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown), run: AudioDeviceIOProcID?
    private let speaker: String?, own: [AudioObjectID]
    private static var ours: [AudioObjectID] { Sound.processes.filter { Sound.read($0, kAudioProcessPropertyPID, pid_t(0)) == getpid() } }
    var isCurrent: Bool { speaker == Sound.speaker && own == Self.ours }

    init?(_ give: @escaping (AVAudioPCMBuffer) -> Void) {
        (speaker, own) = (Sound.speaker, Self.ours)
        let about = CATapDescription(stereoGlobalTapButExcludeProcesses: own)
        about.uuid = UUID()
        about.isPrivate = true
        about.muteBehavior = .unmuted
        guard let speaker, AudioHardwareCreateProcessTap(about, &tap) == noErr else { return nil }
        let both: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ridgeline", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceMainSubDeviceKey: speaker,
            kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: speaker]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: about.uuid.uuidString]],
        ]
        guard var kind = Sound.read(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription()), let format = AVAudioFormat(streamDescription: &kind),
              AudioHardwareCreateAggregateDevice(both as CFDictionary, &device) == noErr,
              AudioDeviceCreateIOProcIDWithBlock(&run, device, DispatchQueue(label: "captions", qos: .userInitiated), { _, input, _, _, _ in
                  // the tap comes after any microphone on the same device
                  guard let last = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)).last else { return }
                  var one = AudioBufferList(mNumberBuffers: 1, mBuffers: last)
                  if let sound = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: &one) { give(sound) }
              }) == noErr, AudioDeviceStart(device, run) == noErr else { stop(); return nil }
    }

    func stop() {
        if device != kAudioObjectUnknown {
            if let run { AudioDeviceStop(device, run); AudioDeviceDestroyIOProcID(device, run) }
            AudioHardwareDestroyAggregateDevice(device)
            device = AudioObjectID(kAudioObjectUnknown)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = AudioObjectID(kAudioObjectUnknown) }
    }
}

// MARK: How it looks

private struct CaptionsView: View {
    @ObservedObject var captions: Captions
    @AppStorage("captionSize") private var size = 26.0
    @AppStorage("captionBack") private var back = "Soft shade"
    @AppStorage("captionTo") private var to = ""
    @AppStorage("captionFrom") private var from = ""
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) private var still

    private var empty: Bool { captions.lines.isEmpty && captions.first.isEmpty && captions.note.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer(minLength: 0)
            CaptionsBar(captions: captions).opacity(over ? 1 : 0).allowsHitTesting(over)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(captions.first) { Text($0.words).font(.system(size: size * 0.62, weight: .semibold)).foregroundStyle(quiet) }
                if captions.lines.isEmpty, !captions.note.isEmpty { Text(captions.note).font(.system(size: size * 0.7, weight: .medium)).monospacedDigit() }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(captions.lines) { Text($0.words).font(.system(size: size, weight: .semibold)).lineLimit(1).fixedSize().frame(height: size * 1.3).transition(.opacity) }
                }
                .clipped()
                .animation(still ? nil : .easeOut(duration: 0.22), value: captions.lines.first?.id)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28).padding(.vertical, 12)
            .background { shade }
            .overlay { Grip() }
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 34).padding(.bottom, 26) // room for the shade's soft edge
        .whileHovered { over = $0; captions.over = $0 }
        .opacity(empty && !over ? 0 : 1)
        .animation(still ? nil : .easeOut(duration: 0.3), value: empty)
        .animation(.easeOut(duration: 0.15), value: over)
        .modifier(Translating(captions: captions, from: from, to: to))
    }

    @ViewBuilder private var shade: some View {
        switch back {
        case "Dark": RoundedRectangle(cornerRadius: 18).fill(.black.opacity(0.82))
        case "Nothing": Color.black.opacity(0.02) // enough to grab
        default: RoundedRectangle(cornerRadius: 26).fill(.black.opacity(0.58)).blur(radius: 16)
        }
    }
}

/// Which language into which, what it listens to and off, while the pointer is there.
private struct CaptionsBar: View {
    let captions: Captions
    @AppStorage("captionHears") private var hears = "The Mac"
    var body: some View {
        HStack(spacing: 8) {
            CaptionLanguages(menu: true)
            Button(hears == "The room" ? "The room" : "The Mac's sound") { hears = hears == "The room" ? "The Mac" : "The room" }.buttonStyle(Pill(fill: .black.opacity(0.7))).accessibilityHint("Switches between the Mac's sound and the room")
            Spacer()
            Button { captions.stop() } label: { Image(systemName: "xmark") }.buttonStyle(Pill(fill: .black.opacity(0.7))).accessibilityLabel("Turn captions off")
        }
        .padding(.horizontal, 16)
    }
}

/// The two language menus, here and in Settings.
struct CaptionLanguages: View {
    var menu = false
    @AppStorage("captionFrom") private var from = ""
    @AppStorage("captionTo") private var to = ""
    @State private var heard: [String] = []
    @State private var written: [String] = []

    var body: some View {
        HStack(spacing: 8) {
            pick("Spoken language", Captions.name(from.isEmpty ? Locale.current.identifier : from), $from, [("", "This Mac's language")] + heard.map { ($0, Captions.name($0)) })
            Image(systemName: "arrow.right").foregroundStyle(quiet).accessibilityHidden(true)
            pick("Captions in", to.isEmpty ? "As spoken" : Captions.name(to), $to, [("", "As spoken")] + written.map { ($0, Captions.name($0)) })
        }
        .task {
            if #available(macOS 26, *) {
                heard = await Hearing.languages().map { $0.identifier(.bcp47) }.sorted { Captions.name($0) < Captions.name($1) }
                written = await LanguageAvailability().supportedLanguages.map(\.minimalIdentifier).sorted { Captions.name($0) < Captions.name($1) }
            }
        }
    }

    @ViewBuilder private func pick(_ name: String, _ now: String, _ value: Binding<String>, _ all: [(String, String)]) -> some View {
        if menu {
            Menu { Picker(name, selection: value) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.inline).labelsHidden() } label: { Text(now) }
                .menuStyle(.button).buttonStyle(Pill(fill: .black.opacity(0.7))).menuIndicator(.hidden).fixedSize().accessibilityLabel("\(name): \(now)")
        } else {
            Picker(name, selection: value) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().frame(maxWidth: 170)
        }
    }
}

/// Apple's own translation, on this Mac. macOS asks before it downloads a language.
private struct Translating: ViewModifier {
    let captions: Captions, from: String, to: String
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.translationTask(captions.on && Captions.to != nil ? .init(source: Captions.from.language, target: Locale.Language(identifier: to)) : nil) { await captions.translate(with: $0) }
        } else { content }
    }
}

/// Drags the captions around.
private struct Grip: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Hold() }
    func updateNSView(_: NSView, context: Context) {}
    private final class Hold: NSView {
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
}

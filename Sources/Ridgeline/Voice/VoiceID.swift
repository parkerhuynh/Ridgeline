import AVFoundation
import CVoice
import VantageCore

/// The last seconds the microphone heard, in memory only. Filled on the audio thread.
final class Recent {
    private let lock = NSLock(), most: Double
    private var samples: [Float] = [], dropped = 0
    private(set) var rate = 48000.0
    init(seconds: Double = 10) { most = seconds }

    func add(_ buffer: AVAudioPCMBuffer) {
        guard let from = buffer.floatChannelData else { return }
        lock.lock(); defer { lock.unlock() }
        rate = buffer.format.sampleRate
        samples.append(contentsOf: UnsafeBufferPointer(start: from[0], count: Int(buffer.frameLength)))
        let extra = samples.count - Int(most * rate)
        if extra > Int(rate) { samples.removeFirst(extra); dropped += extra } // once a second, not each time
    }
    /// The moment `back` seconds ago, for `since`.
    func mark(_ back: Double = 0) -> Int { lock.lock(); defer { lock.unlock() }; return dropped + samples.count - Int(back * rate) }
    func since(_ mark: Int) -> [Float] { lock.lock(); defer { lock.unlock() }; return Array(samples.dropFirst(max(0, mark - dropped))) }
}

/// Learns one voice and tells it from others, on this Mac. An optional download, like George.
final class VoiceID: ObservableObject {
    /// WeSpeaker ResNet34 (CC BY 4.0).
    private static let modelFile = VoiceFile(url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/wespeaker_en_voxceleb_resnet34_LM.onnx",
                                             sha256: "ce2c5db3fb2c438f1d58de35577c951bc27ea0d41ef74968de4a480a1a59e39b")
    private static let folder = URL.applicationSupportDirectory.appending(path: "Vantage/VoiceID")
    private static let model = folder.appending(path: "wespeaker_en_voxceleb_resnet34_LM.onnx")
    private static var hasGeorge: Bool { FileManager.default.fileExists(atPath: NaturalVoice.engine.path) }
    /// George brings the same engine, so it is only downloaded without him.
    private static var engine: URL { hasGeorge ? NaturalVoice.engine : folder.appending(path: NaturalVoice.enginePath) }
    static var installed: Bool { [model, engine].allSatisfy { FileManager.default.fileExists(atPath: $0.path) } }
    static var size: String { hasGeorge ? "27 MB" : "36 MB" }

    static let sentences = [
        "Hey Vantage, open Safari and scroll down to the bottom of the page.",
        "What is the weather like today, and should I take an umbrella with me?",
        "Remind me to stretch in twenty minutes, then play some music I like.",
    ]

    /// Which sentence is being read, while learning.
    @Published private(set) var reading: Int?
    @Published private(set) var progress: Double?
    @Published private(set) var problem: String?
    @Published private(set) var checking = false
    /// Called when the microphone is wanted, and when it is free again.
    var onChange: (Bool) -> Void = { _ in }
    var onLearned: (VoicePrint) -> Void = { _ in }

    private let queue = DispatchQueue(label: "voice id", qos: .userInitiated)
    private var matcher: UnsafeMutableRawPointer? // used on `queue` only
    private var mic: AVAudioEngine?, recent = Recent(seconds: 20), readings: [[Float]] = []

    func warm() { if Self.installed { queue.async { _ = self.load() } } }
    private func load() -> Bool {
        if matcher == nil, Self.installed { matcher = print_open(Self.engine.path, Self.model.path) }
        return matcher != nil
    }

    private func numbers(_ samples: ArraySlice<Float>, _ rate: Double) -> [Float]? {
        guard load() else { return nil }
        var out = [Float](repeating: 0, count: 1024)
        let made = Array(samples).withUnsafeBufferPointer { print_make(matcher, $0.baseAddress, Int32($0.count), Int32(rate), &out, Int32(out.count)) }
        return made > 0 ? Array(out.prefix(Int(made))) : nil
    }

    /// Whether this person spoke in these samples. Answers on the main thread. No when there is no way to tell; a switch in Settings turns the whole check off.
    func isOwner(_ print: VoicePrint, _ samples: [Float], rate: Double, _ answer: @escaping (Bool) -> Void) {
        queue.async {
            let ok = self.judge(print, samples, rate)
            DispatchQueue.main.async { answer(ok) }
        }
    }

    private func judge(_ print: VoicePrint, _ samples: [Float], _ rate: Double) -> Bool {
        let voice = talking(samples, rate: rate)
        func fits(_ part: ArraySlice<Float>) -> Bool? { numbers(part, rate).map { print.likeness($0) >= VoicePrint.enough(Double(part.count) / rate) } }
        guard let whole = fits(voice.suffix(Int(3 * rate))) else { return false }
        if whole { return true }
        // Somebody else may have talked before or after: look for the user in shorter stretches, newest first.
        let size = Int(0.9 * rate)
        return stride(from: voice.count - size, through: 0, by: -size / 2).contains { fits(voice[$0..<$0 + size]) == true }
    }

    // MARK: Learning

    @MainActor func learn() async {
        guard reading == nil, progress == nil, !checking else { return }
        problem = nil
        if !Self.installed {
            progress = 0
            defer { progress = nil }
            do {
                let list = Self.hasGeorge ? [Self.modelFile] : [NaturalVoice.engineFile, Self.modelFile]
                try await fetch(list, shares: Self.hasGeorge ? [0...1] : [0...0.25, 0.25...1], into: Self.folder) { [weak self] now in if self?.progress != nil { self?.progress = now } }
            } catch { problem = "The voice matcher could not be downloaded. Check your connection and try again."; return }
        }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { problem = "Turn on Ridgeline under Microphone, then try again."; Permissions.open(.microphone); return }
        warm()
        onChange(true)
        let mic = AVAudioEngine(), format = mic.inputNode.outputFormat(forBus: 0), recent = Recent(seconds: 20)
        guard format.sampleRate > 0, format.channelCount > 0 else { fail("I can't find a microphone."); return }
        mic.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in recent.add(buffer) }
        self.mic = mic
        do { try mic.start() } catch { fail("The microphone could not start."); return }
        (self.recent, readings, reading) = (recent, [], 0)
        start = recent.mark()
        waitForReader()
    }
    /// A forgotten microphone turns itself off.
    private func waitForReader() {
        let (at, mine) = (reading, mic)
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { if self.reading == at, self.mic === mine, mine != nil { self.fail("That took a while, so I stopped listening. Start again when you're ready.") } }
    }
    private var start = 0

    /// The user finished reading the sentence.
    func next() {
        guard let at = reading, !checking else { return }
        let samples = recent.since(start), rate = recent.rate
        (checking, problem) = (true, nil)
        queue.async {
            let voice = talking(samples, rate: rate)
            let made = Double(voice.count) / rate >= 2 ? self.numbers(voice[...], rate) : nil
            DispatchQueue.main.async {
                self.checking = false
                guard self.reading == at else { return } // cancelled meanwhile
                self.start = self.recent.mark()
                guard let made else { self.problem = "I didn't hear enough. Please read it again."; return }
                self.readings.append(made)
                guard self.readings.count == Self.sentences.count else { self.reading = at + 1; self.waitForReader(); return }
                guard let print = VoicePrint(self.readings) else { self.fail("Those didn't sound like one person. Try again somewhere quieter."); return }
                self.cancel()
                self.onLearned(print)
            }
        }
    }

    func cancel() {
        mic?.inputNode.removeTap(onBus: 0)
        mic?.stop()
        (mic, reading, readings) = (nil, nil, [])
        onChange(false)
    }
    private func fail(_ why: String) { cancel(); problem = why }
}

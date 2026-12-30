import AVFoundation
import CVoice
import VantageCore

/// George, a British voice from the Kokoro model, spoken by this Mac without going online. An optional download: the app itself stays small.
final class NaturalVoice: ObservableObject {
    // Exactly these versions: CVoice depends on the engine's layout, and the fingerprints stop anything else from being installed.
    static let engineFile = VoiceFile(url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.13.8/sherpa-onnx-v1.13.8-osx-arm64-shared-lib.tar.bz2",
                                      sha256: "ae77050cdae565496059d96f5ab33d77b397a0864282a4e4a26e3b3b3effb948")
    static let enginePath = "sherpa-onnx-v1.13.8-osx-arm64-shared-lib/lib/libsherpa-onnx-c-api.dylib"
    private static let files = [
        engineFile,
        VoiceFile(url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-int8-en-v0_19.tar.bz2",
             sha256: "c9f0dd393615805b0bab050c340834d5e684e732aec91c0e860cd30e982c08bd"),
    ]
    private static let folder = URL.applicationSupportDirectory.appending(path: "Vantage/Voice")
    static let engine = folder.appending(path: enginePath)
    private static let model = folder.appending(path: "kokoro-int8-en-v0_19")
    private static let george: Int32 = 9

    @Published private(set) var installed = FileManager.default.fileExists(atPath: engine.path) && FileManager.default.fileExists(atPath: model.path)
    /// 0...1 while downloading.
    @Published private(set) var progress: Double?
    @Published private(set) var problem: String?

    // MARK: Installing

    @MainActor func install() async {
        guard progress == nil else { return }
        (progress, problem) = (0, nil)
        defer { progress = nil }
        do {
            try await fetch(Self.files, shares: [0.0...0.08, 0.08...1], into: Self.folder) { [weak self] now in if self?.progress != nil { self?.progress = now } }
            installed = true
        } catch { problem = "The voice could not be downloaded. Check your connection and try again." }
    }

    // MARK: Speaking

    private(set) var isSpeaking = false
    private let queue = DispatchQueue(label: "voice", qos: .userInitiated)
    private var voice: UnsafeMutableRawPointer? // used on `queue` only
    private let audio = AVAudioEngine(), player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    private var turn = 0, waiting = 0, complete = false, spoke = false, begun = false
    private var started: (() -> Void)?, finished: ((Bool) -> Void)?

    init() {
        audio.attach(player)
        audio.connect(player, to: audio.mainMixerNode, format: format)
        // Headphones were plugged in or out: the engine stops by itself, and would otherwise seem to talk forever.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: audio, queue: .main) { [weak self] _ in
            if self?.isSpeaking == true, self?.spoke == true { self?.end(true) } // before the first word nothing is lost: it starts when needed
        }
    }

    /// Loads the model ahead of time, which takes about half a second.
    func warm() { if installed { queue.async { _ = self.load() } } }

    private func load() -> Bool {
        if voice == nil {
            func path(_ name: String) -> String { Self.model.appending(path: name).path }
            // In this data "en" means Great Britain.
            voice = voice_open(Self.engine.path, path("model.int8.onnx"), path("voices.bin"), path("tokens.txt"), path("espeak-ng-data"), "en")
        }
        return voice != nil
    }

    /// Starts an answer whose sentences arrive one by one. `started` is called at the first sound, `finished` is told whether anything could be said. That one is not called after `stop()`.
    func begin(started: @escaping () -> Void, finished: @escaping (Bool) -> Void) {
        stop()
        self.started = started
        (isSpeaking, waiting, complete, spoke, begun, self.finished) = (true, 0, false, false, false, finished)
    }

    func add(_ text: String) {
        let mine = turn
        var pieces = spokenPieces(text)
        if !begun, let first = pieces.first { pieces.replaceSubrange(0..<1, with: opening(first)) }
        begun = true
        queue.async {
            guard self.load() else { return }
            for piece in pieces {
                guard DispatchQueue.main.sync(execute: { self.turn == mine }) else { return }
                guard let sound = self.make(piece) else { continue }
                DispatchQueue.main.async { self.play(sound, mine) }
            }
        }
    }

    /// Nothing more is coming.
    func finish() {
        let mine = turn
        queue.async {
            DispatchQueue.main.async {
                guard self.turn == mine else { return }
                self.complete = true
                if !self.spoke { self.end(false) } else if self.waiting == 0 { self.end(true) }
            }
        }
    }

    func stop() {
        turn += 1
        (started, finished) = (nil, nil)
        isSpeaking = false
        player.stop()
        audio.stop()
    }

    private func end(_ ok: Bool) {
        let tell = finished
        stop()
        tell?(ok)
    }

    private func make(_ text: String) -> AVAudioPCMBuffer? {
        var sound: UnsafeRawPointer?, samples: UnsafePointer<Float>?, count: Int32 = 0, rate: Int32 = 0
        guard voice_make(voice, text, Self.george, 1, &sound, &samples, &count, &rate) == 1, let samples else { return nil }
        defer { voice_free(voice, sound) }
        guard Double(rate) == format.sampleRate, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        buffer.floatChannelData![0].update(from: samples, count: Int(count))
        return buffer
    }

    private func play(_ sound: AVAudioPCMBuffer, _ mine: Int) {
        guard turn == mine else { return }
        if !audio.isRunning { do { try audio.start() } catch { end(false); return } }
        waiting += 1
        player.scheduleBuffer(sound, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.turn == mine else { return }
                self.waiting -= 1
                if self.complete, self.waiting == 0 { self.end(true) }
            }
        }
        player.play()
        if !spoke { spoke = true; started?() }
    }
}

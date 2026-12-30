import AVFoundation
import Carbon.HIToolbox
import Speech
import VantageCore

/// Turns speech into text on this Mac, one stretch at a time.
final class Dictation: ObservableObject {
    @Published private(set) var on = false
    @Published private(set) var hearing = ""
    @Published var problem: String?
    var typesIntoApps = true
    var type: (String) -> Void = { ScreenActions.type($0) }
    var key: (String) -> Void = { ScreenActions.key($0) }
    /// Called when the microphone is wanted, and when it is free again.
    var onChange: (Bool) -> Void = { _ in }
    /// Audio arrives on another thread while the request is replaced on the main one.
    private final class Inbox {
        private let lock = NSLock()
        private var request: SFSpeechAudioBufferRecognitionRequest?
        func set(_ r: SFSpeechAudioBufferRecognitionRequest?) { lock.lock(); request?.endAudio(); request = r; lock.unlock() }
        func add(_ b: AVAudioPCMBuffer) { lock.lock(); request?.append(b); lock.unlock() }
    }
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), inbox = Inbox()
    private var engine: AVAudioEngine?, task: SFSpeechRecognitionTask?
    private var turn = 0, chunks: [String] = []
    private var pause: DispatchWorkItem?, quiet: DispatchWorkItem?

    func toggle() { on ? stop() : start() }

    /// `first` is typed before anything that is said.
    func start(with first: String? = nil) {
        guard !on else { return }
        problem = nil
        SFSpeechRecognizer.requestAuthorization { speech in
            AVCaptureDevice.requestAccess(for: .audio) { microphone in
                DispatchQueue.main.async {
                    guard speech == .authorized, microphone else { self.problem = "Turn on Ridgeline here, then try again"; MainActor.assumeIsolated { Permissions.open(microphone ? .speech : .microphone) }; return }
                    self.open(first)
                }
            }
        }
    }

    private func open(_ first: String?) {
        guard !on else { return }
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { problem = "Turn on Dictation in Keyboard settings first."; return }
        onChange(true)
        let engine = AVAudioEngine(), format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { problem = "No microphone found."; onChange(false); return }
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [inbox] b, _ in inbox.add(b) }
        do { try engine.start() } catch { engine.inputNode.removeTap(onBus: 0); problem = "The microphone could not start."; onChange(false); return }
        self.engine = engine
        chunks = []
        on = true
        next()
        waitForQuiet()
        if let first { take(.text(first)) }
    }

    func stop() {
        guard on else { return }
        turn += 1
        [pause, quiet].forEach { $0?.cancel() }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        inbox.set(nil)
        task?.cancel()
        (on, hearing) = (false, "")
        onChange(false)
    }

    /// Takes the last words along, which arrive a moment after they're said.
    func finish() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard self.on else { return }
            if !self.hearing.isEmpty { self.take(.text(self.hearing)) }
            self.stop()
        }
    }

    /// A forgotten microphone turns itself off.
    private func waitForQuiet() {
        quiet?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        quiet = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 45, execute: work)
    }

    /// Each stretch of speech gets a fresh recognition: long ones slow down and lose their beginning.
    private func next() {
        turn += 1
        let mine = turn, request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        task?.cancel()
        inbox.set(request)
        hearing = ""
        task = recognizer?.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.on, self.turn == mine else { return }
                if let text = result?.bestTranscription.formattedString, !text.isEmpty, text != self.hearing {
                    self.hearing = text
                    self.waitForQuiet()
                    self.pause?.cancel()
                    let work = DispatchWorkItem { [weak self] in self?.commit() }
                    self.pause = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
                }
                guard error != nil || result?.isFinal == true else { return }
                self.pause?.cancel()
                if self.hearing.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if self.on, self.turn == mine { self.next() } } } else { self.commit() }
            }
        }
    }

    private func commit() {
        guard on else { return }
        take(Dictated(hearing))
        if on { next() }
    }

    func take(_ said: Dictated) {
        guard !typesIntoApps || !IsSecureEventInputEnabled() else { problem = "That is a password box, so I won't dictate into it."; stop(); return }
        switch said {
        case .stop: stop()
        case .newLine: key("enter"); chunks = []
        case .scratch: for _ in 0..<(chunks.popLast()?.count ?? 0) { key("backspace") }
        case .text(let text):
            guard !text.isEmpty else { return }
            let chunk = (chunks.isEmpty ? "" : " ") + text
            type(chunk)
            chunks.append(chunk)
        }
    }
}

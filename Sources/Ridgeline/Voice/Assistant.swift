import AVFoundation
import AppKit
import VantageCore
import Speech
import SwiftUI

/// Vantage: listens for one command, does it, and answers aloud. Speech is recognised on this Mac only.
final class Assistant: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum State { case idle, listening, thinking, speaking }
    @Published private(set) var state = State.idle {
        didSet {
            if state == .idle { waitForName() } else if oldValue == .idle, state != .listening { stopListening() } // it must not hear itself
        }
    }
    @Published private(set) var caption = ""
    weak var model: Voice?

    private let voice = AVSpeechSynthesizer()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var heard = ""
    /// Goes up when a new exchange begins, so what belongs to an old one stops.
    private var turn = 0
    private var earTurn = 0
    /// Everything being said, while the microphone listens for an interruption.
    private var talkingOver: String?
    private var said = "", allSaid = true
    private var thinking: Task<Void, Never>?
    private var pause: DispatchWorkItem?
    let natural = NaturalVoice(), voiceID = VoiceID()
    /// What the microphone heard lately, and from where on it counts for this request.
    private var recent = Recent(), heardFrom = 0
    /// While it is being checked who called, and how many words turned out to be somebody else's.
    private var checking = false, ignored = 0, latest = ""
    /// False while only waiting for "hey Vantage".
    private var awake = true
    private var timers: [DispatchWorkItem] = []
    private var volumeBeforeMute: Float?
    private var lastLine = ""
    /// The user is talking with Vantage, so it listens on after answering.
    private var inTalk = false
    /// This listening began by itself, after an answer.
    private var byItself = false
    /// The last request that was no fixed command, in case the user says what they meant.
    private var missed: String?
    /// A request whose outcome the conversation should still hear about, so "a bit more" makes sense after "volume up".
    private var unnoted: String?
    private func note(_ outcome: String) {
        if #available(macOS 26, *), let unnoted { (brain as? Brain)?.note(unnoted, outcome, .command) }
        unnoted = nil
    }
    private var canThink: Bool { if #available(macOS 26, *) { model?.smart == true && Brain.problem == nil } else { false } }
    /// Vantage just asked something, so any answer counts.
    private var asked: Bool { if #available(macOS 26, *) { (brain as? Brain)?.asked == true } else { false } }
    /// Something else is using the microphone.
    var earTaken = false { didSet { if earTaken { stopListening(); if state == .listening { state = .idle } } else if state == .idle { waitForName() } } }

    /// A line from the list, never the same one twice running.
    private func pick(_ lines: [String]) -> String {
        lastLine = lines.filter { $0 != lastLine }.randomElement() ?? lines[0]
        return lastLine
    }

    override init() {
        super.init()
        voice.delegate = self
    }

    /// The best British voice on this Mac, looked up each time so a newly downloaded one is used at once.
    static var british: AVSpeechSynthesisVoice? { AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-GB" }.max { score($0) < score($1) } }
    static var hasEnhanced: Bool { (british?.quality ?? .default) != .default }
    private static func score(_ v: AVSpeechSynthesisVoice) -> Int {
        v.quality.rawValue * 10 + (v.name.hasPrefix("Daniel") ? 5 : 0) + (v.gender == .male ? 2 : 0) - (v.identifier.contains("eloquence") ? 20 : 0)
    }

    // MARK: Listening

    func wake() {
        guard state != .listening else { stopListening(); state = .idle; return }
        pause?.cancel()
        renew?.cancel()
        turn += 1
        hush()
        SFSpeechRecognizer.requestAuthorization { speech in
            AVCaptureDevice.requestAccess(for: .audio) { microphone in
                DispatchQueue.main.async {
                    if speech == .authorized, microphone { self.listen() } else {
                        self.say("I need the microphone and speech recognition. Turn on Ridgeline in the page I just opened, then ask me again.")
                        MainActor.assumeIsolated { Permissions.ask(microphone ? .speech : .microphone) }
                    }
                }
            }
        }
    }

    private func listen(byItself: Bool = false) {
        guard state != .listening, !earTaken else { return }
        self.byItself = byItself
        stopListening()
        turn += 1
        if let problem = openEar() { inTalk = false; say(problem); return }
        warm()
        awake = true
        heard = ""
        if !byItself { caption = pick(Lines.wake) } // the answer stays readable
        state = .listening
        finish(after: byItself ? max(linger, 4) : 6)
    }

    /// Asks for what "hey Vantage" needs, then starts waiting for it.
    func startWaiting() {
        SFSpeechRecognizer.requestAuthorization { _ in AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { self.waitForName() } } }
    }

    func stopWaiting() { if !awake { stopListening() } }

    /// Listens for "hey Vantage", on this Mac only and without keeping anything.
    private func waitForName() {
        renew?.cancel()
        guard let model, model.wakeWord, model.assistantOn, !isUnsure, !earTaken else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state == .idle, !self.earTaken, SFSpeechRecognizer.authorizationStatus() == .authorized,
                  AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
            self.stopListening()
            self.awake = false
            self.heard = ""
            let failed = self.openEar() != nil
            // Recognition slows down and forgets as a recording grows, so it starts afresh. A busy microphone is tried again.
            let again = DispatchWorkItem { [weak self] in if self?.awake == false, self?.state == .idle { self?.waitForName() } }
            self.renew = again
            DispatchQueue.main.asyncAfter(deadline: .now() + (failed ? 10 : 50), execute: again)
        }
        renew = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work) // the last words of an answer still echo
    }
    private var renew: DispatchWorkItem?

    private struct Ear { let engine: AVAudioEngine, request: SFSpeechAudioBufferRecognitionRequest, recent: Recent }
    private struct Deaf: Error { let why: String }

    /// Starts the microphone. Returns what is wrong if it cannot.
    private func openEar() -> String? {
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            return "This Mac can't recognise speech by itself yet. Turning on Dictation in Keyboard settings downloads what I need."
        }
        do { attend(try Self.makeEar(phrases, overVoice: false)) } catch { return (error as? Deaf)?.why ?? "I couldn't start the microphone." }
        return nil
    }

    private var phrases: [String] { ["Vantage", "Hey Vantage", "holograms", "HUD"] + (model.map { Array($0.notebook.routines.keys.prefix(50)) } ?? []) }

    /// `overVoice` takes out what the Mac itself is playing.
    private static func makeEar(_ phrases: [String], overVoice: Bool) throws -> Ear {
        let engine = AVAudioEngine(), request = SFSpeechAudioBufferRecognitionRequest(), recent = Recent()
        request.requiresOnDeviceRecognition = true // never sends the voice anywhere
        request.shouldReportPartialResults = true
        request.contextualStrings = phrases
        if overVoice {
            try engine.inputNode.setVoiceProcessingEnabled(true)
            engine.inputNode.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min) // or Vantage turns its own voice down
        }
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Deaf(why: "I can't find a microphone.") }
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in if let one = firstChannel(buffer) { request.append(one); recent.add(one) } }
        do { try engine.start() } catch { engine.inputNode.removeTap(onBus: 0); throw error }
        return Ear(engine: engine, request: request, recent: recent)
    }

    private func attend(_ ear: Ear) {
        (engine, request, recent) = (ear.engine, ear.request, ear.recent)
        (heardFrom, checking, ignored) = (0, false, 0)
        if voicePrint != nil { voiceID.warm() }
        earTurn += 1
        let mine = earTurn
        task = recognizer?.recognitionTask(with: ear.request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.earTurn == mine else { return }
                if let text = result?.bestTranscription.formattedString, !text.isEmpty { self.hear(text) }
                guard error != nil || result?.isFinal == true else { return }
                if self.talkingOver != nil, self.state != .listening {
                    self.stopListening()
                    let mine = self.turn // recognition gave up, but the answer goes on
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if self.turn == mine, self.state == .speaking, self.isSpeaking { self.listenOver() } }
                    return
                }
                if self.awake { self.finish(after: 0) } else { self.waitForName() }
            }
        }
    }

    private func warm() {
        natural.warm()
        if #available(macOS 26, *), model?.smart == true, Brain.problem == nil {
            let brain = self.brain as? Brain ?? Brain()
            self.brain = brain
            brain.warm()
        }
    }

    /// Listens while Vantage talks. Not with a Bluetooth microphone: switching that on would cut the voice off.
    /// macOS removes most of the echo; `interruption` ignores what is left.
    private func listenOver() {
        guard inTalk, !isUnsure, model?.canInterrupt == true, !earTaken, engine == nil, !Self.bluetoothEar, recognizer?.isAvailable == true, recognizer?.supportsOnDeviceRecognition == true,
              SFSpeechRecognizer.authorizationStatus() == .authorized, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }
        let mine = turn, phrases = phrases
        // Starting echo removal takes about a second, which would freeze the pointer.
        Self.earQueue.async {
            guard let ear = try? Self.makeEar(phrases, overVoice: true) else { return }
            DispatchQueue.main.async {
                guard self.turn == mine, self.state == .speaking, self.isSpeaking, self.engine == nil, !self.earTaken else { Self.close(ear.engine); return }
                self.attend(ear)
                self.talkingOver = self.said
            }
        }
    }

    private static let earQueue = DispatchQueue(label: "ear", qos: .userInitiated)
    private static func close(_ engine: AVAudioEngine) {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private static var bluetoothEar: Bool {
        func read(_ id: AudioObjectID, _ what: AudioObjectPropertySelector) -> UInt32 {
            var at = AudioObjectPropertyAddress(mSelector: what, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var value: UInt32 = 0, size = UInt32(4)
            return AudioObjectGetPropertyData(id, &at, 0, nil, &size, &value) == noErr ? value : 0
        }
        let kind = read(read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice), kAudioDevicePropertyTransportType)
        return kind == kAudioDeviceTransportTypeBluetooth || kind == kAudioDeviceTransportTypeBluetoothLE
    }

    /// The voice to obey, or nil to obey anyone.
    private var voicePrint: VoicePrint? { model?.onlyMe == true && VoiceID.installed ? model?.voicePrint : nil }
    /// Meant to answer one voice, but not taught it yet. Until then only the shortcut works, and nothing listens by itself.
    var isUnsure: Bool { model?.onlyMe == true && voicePrint == nil }

    private func hear(_ whole: String) {
        latest = whole
        let words = whole.split(separator: " ")
        if words.count < ignored { ignored = 0 } // recognition began a new sentence
        let all = words.dropFirst(ignored).joined(separator: " ")
        guard state != .listening, let print = voicePrint else { take(all); return }
        // Being called or interrupted: first, is it the user?
        guard !checking, talkingOver.map({ interruption(all, over: $0) != nil }) ?? (afterWake(all) != nil) else { return }
        checking = true
        let mine = earTurn, from = recent.mark(2)
        voiceID.isOwner(print, recent.since(from), rate: recent.rate) { [weak self] ok in
            guard let self, self.earTurn == mine else { return }
            self.checking = false
            if ok {
                self.heardFrom = from
                self.take(self.latest.split(separator: " ").dropFirst(self.ignored).joined(separator: " "))
            } else { self.ignored = words.count; self.hear(self.latest) }
        }
    }

    private func take(_ all: String) {
        var text = all
        if let own = talkingOver {
            guard state == .speaking || state == .listening, let words = interruption(all, over: own) else { return }
            if state == .speaking {
                turn += 1
                closing?.cancel()
                hush()
                (awake, byItself, heard) = (true, false, "")
                caption = pick(Lines.wake)
                state = .listening
                warm()
                finish(after: 5)
            }
            text = afterButtingIn(words)
        }
        let called = afterWake(text)
        if !awake {
            guard called != nil else { return }
            renew?.cancel()
            turn += 1
            (awake, byItself) = (true, false)
            warm()
            caption = pick(Lines.wake)
            state = .listening
            finish(after: 5)
        }
        // "Hey Vantage, open Safari" works in one breath.
        let request = called ?? text
        guard !request.isEmpty, request != heard else { return }
        heard = request
        caption = request
        finish(after: patience(request)) // a short silence ends the command
    }

    private func finish(after delay: Double) {
        pause?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state == .listening else { return }
            let samples = self.recent.since(self.heardFrom), rate = self.recent.rate
            self.stopListening()
            guard !self.heard.isEmpty else { self.state = .idle; return }
            guard let print = self.voicePrint else { self.obey(); return }
            self.state = .thinking
            let mine = self.turn
            self.voiceID.isOwner(print, samples, rate: rate) { [weak self] ok in
                guard let self, self.turn == mine, self.state == .thinking else { return }
                if ok { self.obey(); return }
                if self.byItself { self.state = .idle; return }
                self.caption = "That didn't sound like you"
                self.close(after: 2)
            }
        }
        pause = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Does what was heard.
    private func obey() {
        var orders = understandAll(model?.notebook.routine(heard) ?? heard)
        // "Show me how to tie a tie" is not an app.
        if canThink, case .openApp(let name)? = orders.first, name.contains(" "), ScreenActions.findApp(name) == nil { orders = [] }
        // Nobody called it this time, so a stray word is probably not meant for it.
        if byItself, orders.isEmpty, heard.split(separator: " ").count < 3, !(canThink && (asked || isReply(heard))) { state = .idle; return }
        state = .thinking
        inTalk = true
        unnoted = heard
        if case .correct? = orders.first {} else { missed = orders.isEmpty ? heard : nil }
        if orders.isEmpty { think(heard) } else { run(orders[...]) }
    }

    private func stopListening() {
        talkingOver = nil
        guard let engine else { return }
        earTurn += 1
        pause?.cancel()
        Self.close(engine)
        request?.endAudio()
        task?.cancel()
        (self.engine, request, task) = (nil, nil, nil)
    }

    // MARK: Speaking

    func say(_ text: String, showing: String? = nil) {
        note(text)
        hush()
        said = ""
        add(text)
        if let showing { caption = showing }
        endOfAnswer()
    }

    /// Says one more sentence of an answer that is still being thought out.
    private func add(_ text: String) {
        let first = said.isEmpty
        said += (first ? "" : " ") + text
        caption = said
        if first {
            state = .speaking
            (lastSpeech, allSaid) = (nil, false)
            if useGeorge {
                // Opening the microphone while the sound starts would hold up the app.
                natural.begin(started: { [weak self] in self?.listenOver() }) { [weak self] spoke in
                    guard let self else { return }
                    if spoke { if self.state == .speaking { self.spoken() } } else { self.speakBasic(self.said) }
                }
            }
        }
        if useGeorge { natural.add(text) } else { speakBasic(text) }
        if talkingOver != nil { talkingOver = said } else if first, !useGeorge { listenOver() }
        // In case macOS never reports the end of the speech, the answer still goes away.
        close(after: Double(said.count) / 9 + 5 + linger, even: true)
    }

    private func endOfAnswer() {
        allSaid = true
        if useGeorge { natural.finish() } else if !voice.isSpeaking { spoken() }
    }
    private var useGeorge: Bool { natural.installed && model?.useNatural != false }
    private var isSpeaking: Bool { voice.isSpeaking || natural.isSpeaking }
    private func hush() {
        thinking?.cancel()
        lastSpeech = nil // before stopping, which reports an end too
        voice.stopSpeaking(at: .immediate)
        natural.stop()
    }

    /// macOS's own voice, for when George is not installed.
    private func speakBasic(_ text: String) {
        let speech = AVSpeechUtterance(string: text)
        speech.voice = Self.british
        lastSpeech = speech
        voice.speak(speech)
    }
    private var lastSpeech: AVSpeechUtterance?
    private var linger: Double { model?.answerSeconds ?? 4 }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { ended(utterance) }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { ended(utterance) }
    private func ended(_ utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { if self.state == .speaking, self.allSaid, utterance === self.lastSpeech { self.spoken() } }
    }

    /// After an answer the user can simply go on talking.
    private func spoken() {
        stopListening()
        close(after: linger)
        guard inTalk, !isUnsure, model?.keepListening == true else { return }
        let mine = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if self.turn == mine, self.state == .speaking { self.closing?.cancel(); self.listen(byItself: true) } } // once the room is quiet
    }

    private var closing: DispatchWorkItem?
    /// `even` while still speaking, for speech that never reports its end.
    private func close(after delay: Double, even speaking: Bool = false) {
        closing?.cancel()
        let mine = turn, work = DispatchWorkItem { [weak self] in
            guard let self, self.turn == mine, self.state != .listening else { return }
            if speaking, self.isSpeaking { self.close(after: 3, even: true); return }
            self.state = .idle
        }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// The × on the answer: stops talking or listening.
    func dismiss() {
        stopListening()
        turn += 1
        closing?.cancel()
        hush()
        state = .idle
    }

    /// For quick actions, where talking would only slow things down.
    private func done(_ text: String? = nil) {
        caption = text ?? pick(Lines.done)
        note(caption)
        close(after: 1.5)
    }

    // MARK: Doing

    /// One after another, leaving a newly opened app time to appear.
    private func run(_ orders: ArraySlice<Order>) {
        guard let first = orders.first else { return }
        run(first)
        guard orders.count > 1 else { return }
        var wait = 0.7
        switch first { case .openApp, .openSite, .email: wait = 2; default: break }
        let mine = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { if self.turn == mine { self.run(orders.dropFirst()) } }
    }

    private func run(_ order: Order) {
        guard let model else { return }
        switch order { // nothing more to say after these
        case .openApp, .openSite, .email, .quitApp, .search, .nevermind, .chat(.bye), .chat(.thanks), .practice: inTalk = false
        default: break
        }
        switch order {
        case .click, .doubleClick, .rightClick, .hold, .letGo, .press, .move, .scroll, .window, .key, .type, .readSelection, .media, .play, .keyboard(true), .dictate(true), .transcribe:
            guard AXIsProcessTrusted() else {
                MainActor.assumeIsolated { Snapper.ask() }
                say("I need your permission to control the Mac first. Follow the card I just opened, then ask me again.")
                return
            }
        default: break
        }
        let cursor = CGEvent(source: nil)?.location ?? .zero
        switch order {
        case .click: Pointer.click(cursor); done()
        case .doubleClick: Pointer.click(cursor, times: 2); done()
        case .rightClick: Pointer.click(cursor, right: true); done()
        case .hold: Pointer.send(.leftMouseDown, cursor); done("Holding. Say “let go” to drop")
        case .letGo: Pointer.send(.leftMouseUp, cursor); done()
        case .move(let dx, let dy):
            Pointer.send(.mouseMoved, CGPoint(x: cursor.x + dx, y: cursor.y + dy))
            done()
        case .scroll(let pages):
            for i in 0..<12 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.016) { Pointer.scroll(-pages * 45) } }
            done()
        case .press(let label):
            caption = "Looking for “\(label)”"
            ScreenActions.press(label) { found, spot in
                guard found else { self.say("I can't find \(label) on the screen."); return }
                if let spot { Pointer.click(spot) }
                self.done()
            }
        case .window(let place): if ScreenActions.place(place) { done() } else { say("There's no window I can do that to.") }
        case .key(let name): ScreenActions.key(name); done()
        case .type(let text): ScreenActions.type(text); done("Typed")
        case .media(let m): ScreenActions.media(m); done()
        case .readSelection:
            if let text = ScreenActions.selectedText(), !text.isEmpty { say(String(text.prefix(4000)), showing: "Reading your selection") } else { say("Select some text first, then ask me again.") }

        case .openApp(let name):
            guard let app = ScreenActions.findApp(name) else { say("I can't find an app called \(name)."); return }
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
            say(pick(Lines.yes) + " Opening \(app.deletingPathExtension().lastPathComponent).")
        case .quitApp(let name):
            let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            guard let app = running.first(where: { $0.localizedName?.lowercased() == name }) ?? running.first(where: { $0.localizedName?.lowercased().contains(name) == true }) else {
                say("\(name) isn't open.")
                return
            }
            app.terminate() // politely, so the app can still ask about unsaved work
            say("Closing \(app.localizedName ?? name).")
        case .openSite(let site):
            guard let url = URL(string: "https://" + site), url.host != nil else { say("That doesn't look like a website."); return }
            NSWorkspace.shared.open(url)
            say(pick(Lines.yes) + " Opening \(site).")
        case .email:
            let app = model.useGmail ? nil : NSWorkspace.shared.urlForApplication(toOpen: URL(string: "mailto:")!)
            if let app { NSWorkspace.shared.openApplication(at: app, configuration: .init()) } else { NSWorkspace.shared.open(URL(string: "https://mail.google.com")!) }
            say(pick(Lines.yes) + " Opening your email.")
        case .search(let query): search(query, google: true)
        case .ask(let question):
            think(question)
        case .tell(let text): say(text)
        case .chat(let chat): say(pick(Lines.reply(chat)))

        case .volume(let percent): SystemVolume.set(Float(percent) / 100); done("Volume \(percent)%")
        case .volumeBy(let change):
            guard let now = SystemVolume.get() else { say("This speaker's volume can't be changed from here."); return }
            SystemVolume.set(now + Float(change) / 100)
            done("Volume \(Int((min(max(now + Float(change) / 100, 0), 1) * 100).rounded()))%")
        case .mute(true):
            if let now = SystemVolume.get(), now > 0 { volumeBeforeMute = now }
            SystemVolume.set(0)
            done("Muted")
        case .mute(false): SystemVolume.set(volumeBeforeMute ?? 0.4); done("Sound on")

        case .time: say("It's \(Date().formatted(date: .omitted, time: .shortened)).")
        case .date: say("It's \(Date().formatted(.dateTime.weekday(.wide).month(.wide).day())).")
        case .timer(let seconds):
            let f = DateComponentsFormatter()
            f.unitsStyle = .full
            let length = f.string(from: Double(seconds)) ?? "\(seconds) seconds"
            ring(in: seconds, Notice(icon: "timer", title: "Timer done", text: length, actionName: "5 more minutes") { [weak self] in self?.run(.timer(300)) }, "Your timer for \(length) is done.")
            say("Timer set for \(length).")
        case .remind(let what, let seconds):
            ring(in: seconds, Notice(icon: "bell", title: what.prefix(1).uppercased() + what.dropFirst(), text: "You asked me to remind you", actionName: "Again in 10 minutes") { [weak self] in self?.run(.remind(what, 600)) }, "You asked me to remind you to \(flipped(what)).")
            say("I'll remind you in \(DateComponentsFormatter.localizedString(from: DateComponents(second: seconds).spread, unitsStyle: .full) ?? "a while").")
        case .play(let song):
            caption = "Finding \(song.words)…"
            let mine = turn
            model.jukebox.play(song) { playing, text in
                guard self.turn == mine else { return }
                if playing { self.done("♪ " + text) } else { self.say(text) }
            }
        case .remember(let fact): model.notebook.remember(fact); say("I'll remember that.")
        case .recall:
            let book = model.notebook
            say(book.isEmpty ? "Nothing yet. Say remember, and then anything you like." : (book.facts.suffix(5).map { flipped($0) + "." } + (book.routines.isEmpty ? [] : ["I also know the phrases \(book.routines.keys.sorted().prefix(5).joined(separator: ", "))."])).joined(separator: " "), showing: book.facts.suffix(5).joined(separator: "\n"))
        case .forget(let what):
            let n = model.notebook.forget(what)
            say(n == 0 ? "I don't have anything about that." : n == 1 ? "Forgotten." : "Forgotten, all \(n) of them.")
        case .teach(let phrase, let doing): model.notebook.teach(phrase, doing); say("Understood. When you say \(phrase), I'll \(doing).")
        case .correct(let meant):
            let orders = understandAll(meant)
            if let missed, !orders.isEmpty { model.notebook.teach(missed, meant) } // the next time it will know
            missed = nil
            if orders.isEmpty { think(meant) } else { run(orders[...]) }
        case .dictate(let on):
            state = .idle // hands the microphone over
            if on { model.dictation.start() } else { model.dictation.stop() }
        case .transcribe(let first): transcribe(first)
        case .cancelTimers: timers.forEach { $0.cancel() }; timers = []; say("Timers cancelled.")

        case .readScreen(let question): readScreen(question)
        case .help: say("Try: open Safari. Click sign in. Scroll down. Type hello. Window left. Volume fifty. Set a timer for ten minutes. Or, who is Ada Lovelace.")
        case .nevermind: state = .idle
        default:
            switch model.house(order) {
            case .done(let words): done(words)
            case .say(let words): say(words)
            case .no: say("That one needs the Vantage app and its camera.")
            }
        }
    }

    /// Types into the box the user is in, or else into a new note: loose typing could set off an app's shortcuts.
    private func transcribe(_ first: String?) {
        caption = "Getting ready to write…"
        let mine = turn
        Task { @MainActor in
            func inBox(_ tries: Int) async -> Bool {
                for i in 0..<tries {
                    if i > 0 { try? await Task.sleep(for: .seconds(0.3)) }
                    if await withCheckedContinuation({ c in ScreenActions.inTextBox(waking: true) { c.resume(returning: $0) } }) { return true }
                }
                return false
            }
            var ready = await inBox(3)
            guard self.turn == mine else { return }
            if !ready {
                let editor = await ScreenActions.newNote()
                for _ in 0..<20 where editor != nil && editor?.isActive != true { try? await Task.sleep(for: .seconds(0.1)) }
                ready = editor?.isActive == true ? await inBox(5) : false
            }
            guard self.turn == mine, let model = self.model else { return }
            guard ready else { self.say("I couldn't open a note to write in. Click into a text box and ask me again."); return }
            self.state = .idle // hands the microphone over
            model.dictation.start(with: first)
        }
    }

    // MARK: Thinking

    /// Speaks and shows something later.
    private func ring(in seconds: Int, _ notice: Notice, _ words: String) {
        let work = DispatchWorkItem { [weak self] in
            NSSound(named: "Glass")?.play()
            self?.model?.remind(notice)
            guard self?.earTaken == false else { return } // it would be typed
            self?.stopListening()
            self?.inTalk = false
            self?.say(words)
        }
        timers.append(work)
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(seconds), execute: work)
    }

    private func puzzled() { say(pick(Lines.confused)) }

    /// Lets the language model on this Mac work out what the fixed commands could not.
    private func think(_ request: String) {
        let question = request.range(of: "^(who|what|where|when|why|how|which|is|are|does|did|do)\\b", options: [.regularExpression, .caseInsensitive]) != nil
        let aboutUser = request.range(of: "\\b(my|i|me|mine)\\b", options: [.regularExpression, .caseInsensitive]) != nil
        let known = aboutUser ? Array((model?.notebook.facts(about: request) ?? []).prefix(3)) : []
        /// What the user said, said back as it was told.
        func recite() { say(known.map { let s = flipped($0); return s.prefix(1).uppercased() + s.dropFirst() }.joined(separator: ". ") + ".") }
        guard #available(macOS 26, *), model?.smart == true, Brain.problem == nil else {
            if question, !known.isEmpty { recite(); return }
            // Facts can just be answered. How and why questions need the full results.
            if question { search(request, google: request.range(of: "^(who|what|where|when)", options: [.regularExpression, .caseInsensitive]) == nil) } else { puzzled() }
            return
        }
        let brain = self.brain as? Brain ?? Brain()
        self.brain = brain
        state = .thinking
        caption = "Thinking…"
        let mine = turn, talking = brain.talking
        let about = Brain.background(request, facts: known, app: NSWorkspace.shared.frontmostApplication?.localizedName)
        thinking = Task { @MainActor in
            var spoke = false
            let speak: Brain.Speak = { sentence in
                guard self.turn == mine else { return }
                if !spoke { self.said = "" }
                spoke = true
                self.add(sentence)
            }
            func chat() async throws {
                guard self.turn == mine else { return }
                try await brain.chat(request, about: about, personal: !known.isEmpty, speak: speak)
                guard self.turn == mine else { return }
                self.unnoted = nil // the brain keeps its own talk
                spoke ? self.endOfAnswer() : self.puzzled()
            }
            do {
                let decision = known.isEmpty ? try await brain.decide(request) : .chat
                guard self.turn == mine else { return } // woken again meanwhile
                if known.isEmpty, Online.shared.on, Online.shared.ready(), brain.goesOnline(decision, request) {
                    do {
                        try await brain.online(request, speak: speak)
                        if self.turn == mine { self.unnoted = nil; spoke ? self.endOfAnswer() : self.puzzled() }
                        return
                    } catch { guard self.turn == mine else { return } } // offline or out of free questions: the model on this Mac does it
                }
                switch decision {
                case .command(let text):
                    let orders = understandAll(text)
                    if !orders.isEmpty, orders.allSatisfy(harmless) { self.run(orders[...]); return }
                    // It may have the wrong app in mind, so closing one takes the user's own words.
                    if case .quitApp(let name)? = orders.first { self.say("To be safe, I only close things when you name them. Say: quit \(name)."); return }
                    try await chat()
                case .screen: self.readScreen(request)
                case .hard, .chat: try await chat()
                case .live(let query):
                    if understand(query) == .weather { self.run(.weather); return }
                    self.showGoogle(query); self.say("I don't have today's news myself, so I've put a search on your screen.")
                case .fact(let subject):
                    let article = try? await Knowledge.answer(subject, sentences: 10)
                    guard self.turn == mine else { return }
                    if let article, try await brain.answer(request, from: article, speak: speak) { if self.turn == mine { self.unnoted = nil; self.endOfAnswer() } } else { try await chat() }
                }
            } catch { // the model sometimes declines harmless questions
                guard self.turn == mine else { return }
                self.unnoted = nil
                if spoke { self.endOfAnswer() } else if question, !known.isEmpty { recite() } else if question, !talking { self.search(request, google: false) } else { self.puzzled() }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { if self.turn == mine, self.state == .thinking { self.turn += 1; self.puzzled() } }
    }
    private var brain: AnyObject?

    /// Looks at the window under the pointer and answers aloud.
    private func readScreen(_ question: String) {
        guard ScreenReader.allowed else {
            CGRequestScreenCaptureAccess()
            say("I need your permission to see the screen. Turn on Ridgeline under Screen and System Audio Recording, then reopen me.")
            return
        }
        state = .thinking
        caption = "Reading the screen…"
        let mine = turn
        thinking = Task { @MainActor in
            let text = (try? await ScreenReader.read()) ?? ""
            guard self.turn == mine else { return }
            guard !text.isEmpty else { self.say("I can't see any words there. Point at the window you mean."); return }
            if #available(macOS 26, *), self.model?.smart == true, Brain.problem == nil {
                let brain = self.brain as? Brain ?? Brain()
                self.brain = brain
                var spoke = false
                try? await brain.explain(question, screen: text) { sentence in
                    guard self.turn == mine else { return }
                    if !spoke { self.said = "" }
                    spoke = true
                    self.add(sentence)
                }
                if spoke { if self.turn == mine { self.unnoted = nil; self.endOfAnswer() }; return }
            }
            // Without the language model it can still read aloud.
            if self.turn == mine { self.say("It says: " + text.prefix(600).replacingOccurrences(of: "\n", with: ". "), showing: String(text.prefix(300))) }
        }
    }

    private func showGoogle(_ query: String) {
        var google = URLComponents(string: "https://www.google.com/search")!
        google.queryItems = [URLQueryItem(name: "q", value: query)]
        google.percentEncodedQuery = google.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        NSWorkspace.shared.open(google.url!)
    }

    /// Google goes on the screen; the spoken answer comes from Wikipedia, because Google does not let apps read its results.
    func search(_ query: String, google wanted: Bool) {
        if wanted { showGoogle(query) }
        caption = pick(Lines.searching)
        if state != .thinking { hush(); state = .thinking }
        let mine = turn
        Task { @MainActor in
            let answer = try? await Knowledge.answer(query)
            guard self.turn == mine else { return } // woken again meanwhile
            if let answer { self.say("According to Wikipedia: " + answer, showing: answer) } else {
                if !wanted { showGoogle(query) }
                self.say(self.pick(Lines.onScreen))
            }
        }
    }
}

/// "my partner" said back becomes "your partner".
func flipped(_ s: String) -> String {
    let swap = ["i": "you", "i'm": "you're", "my": "your", "me": "you", "mine": "yours", "am": "are", "i've": "you've", "myself": "yourself"]
    return s.split(separator: " ").map { swap[$0.lowercased()] ?? String($0) }.joined(separator: " ")
}

private extension DateComponents {
    /// 5400 seconds as 1 hour and 30 minutes.
    var spread: DateComponents { let s = second ?? 0; return DateComponents(hour: s / 3600, minute: s % 3600 / 60, second: s % 60) }
}

/// Echo removal delivers several channels, of which only the first is the cleaned voice; speech recognition wants one.
private func firstChannel(_ all: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    guard all.format.channelCount > 1 else { return all }
    guard let from = all.floatChannelData, let format = AVAudioFormat(standardFormatWithSampleRate: all.format.sampleRate, channels: 1),
          let one = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: all.frameLength) else { return nil }
    one.frameLength = all.frameLength
    for i in 0..<Int(all.frameLength) { one.floatChannelData![0][i] = from[0][i * all.stride] }
    return one
}

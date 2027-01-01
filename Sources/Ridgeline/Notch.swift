import AppKit
import IOKit.ps
import RidgelineCore
import SwiftUI

/// The black shape around the camera. Closed, it can show a little on each side. Open, it holds the panels you picked.
@MainActor final class Notch: ObservableObject {
    enum Panel: String, CaseIterable { case now = "Now", day = "Day", todo = "To do", due = "Due", timer = "Timer", notes = "Notes", files = "Files", claude = "Claude", mirror = "Mirror", apps = "Apps", updates = "Updates", translate = "Translate", scores = "Scores", wifi = "Wi-Fi", phone = "Phone", settings = "Settings", find = "Find", leave = "Leave"
        static let picks = allCases.filter { ![.settings, .find, .leave].contains($0) } // Settings is always there, behind the gear. The last two come by themselves
        var icon: String {
            switch self {
            case .now: "music.note"; case .mirror: "person"; case .notes: "pencil"; case .apps: "square.grid.2x2"; case .files: "doc"; case .timer: "timer"; case .day: "calendar"; case .todo: "checkmark.circle"; case .due: "calendar.badge.exclamationmark"; case .claude: "sparkle"
            case .updates: "arrow.down.app"; case .translate: "character.bubble"; case .scores: "sportscourt"; case .wifi: "wifi"; case .phone: "iphone"; case .settings: "slider.horizontal.3"; case .find: "magnifyingglass"; case .leave: "car"
            }
        }
        var name: String { switch self { case .now: "Music"; case .day: "Your day"; default: rawValue } }
    }
    enum Side: String, CaseIterable { case nothing = "Nothing", song = "Song", session = "Claude session", week = "Claude week", timer = "Timer", next = "Next event", hours = "Podium hours", battery = "Battery", weather = "Weather", score = "Score", processor = "Processor", memory = "Memory", network = "Network" }
    struct Notice: Equatable {
        let words: String, note: String, icon: String, button: String?, action: (() -> Void)?, id = UUID()
        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }

    struct Question: Equatable {
        let hint: String, button: String, send: (String) async -> Void, id = UUID()
        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }
    enum Half { case keep, air }

    struct Level: Equatable { let bright: Bool, part: Double, off: Bool }

    @Published private(set) var open: Panel? { didSet { if oldValue == .find, open != .find { launcher?.close() } } }
    var launcher: Launcher?
    let trip = Trip()
    @Published private(set) var level: Level? // while you press the volume or brightness keys
    @Published private(set) var notice: Notice?
    @Published private(set) var question: Question? // while you type one line
    @Published private(set) var dragging: Half?     // while a file is held over it
    @Published private(set) var pull: CGFloat?      // how far down it's being pulled, for a timer
    let claude = ClaudeHooks()
    @Published private(set) var toTranslate = ""
    @Published private(set) var limits: ClaudeLimits?
    @Published private(set) var ends: Date?     // the countdown while it runs
    @Published var paused = 480.0               // and what is left while it doesn't
    @Published private(set) var files: [URL] = []
    @Published private(set) var cutout = CGSize(width: 185, height: 32)
    @Published private var changes = 0
    @Published private(set) var load: News.Load? // a download coming in
    func loading(_ next: News.Load?) { if next != load { load = next; changes += 1; fit() } }
    @Published private(set) var converting = false
    @Published var page = SettingsPage.sky
    /// How much of the top it may take. An app's menus and icons go first, and in full screen there's nothing beside the camera.
    enum Room { case all, camera, none }
    var room = Room.all { didSet { if room != oldValue { withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) { changes += 1 }; fit() } } }
    /// Looks at what's beside it, which may have moved.
    func makeRoom() {
        guard Prefs.on("notch"), let screen = Self.screen else { return }
        let real = screen.safeAreaInsets.top > 0
        if Front.fills { return room = real ? .camera : .none }
        let taken = Front.bar(on: screen), middle = screen.frame.width / 2
        func hits(_ half: CGFloat) -> Bool { taken.contains { $0.upperBound > middle - half + 1 && $0.lowerBound < middle + half - 1 } }
        room = !real && hits(cutout.width / 2) ? .none : hits(cutout.width / 2 + (load == nil && !trip.isBeside ? wings : 115)) ? .camera : .all
    }
    var opened: () -> Void = {}
    var settings: () -> AnyView = { AnyView(EmptyView()) }
    let model: Model, media: Media, voice: Voice, mic = Mic(), todos = Todos(), updates = AppUpdates(), scores = Scores(), doctor = WifiDoctor(), phone = PhoneLink()
    @Published var hovering = false { didSet { if hovering != oldValue { fit() } } }
    private var panel: KeyPanel!, monitor: Any?, limitsRead: Date?, leaving: DispatchWorkItem?, closing: DispatchWorkItem?

    init(model: Model, media: Media, voice: Voice) {
        self.voice = voice
        self.model = model
        self.media = media
        files = (Prefs.store.stringArray(forKey: "shelf") ?? []).map(URL.init(fileURLWithPath:))
        panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = Self.level
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = NotchRoom(ClickThroughHost(rootView: NotchView(notch: self, model: model, media: media, mic: mic, voice: voice, todos: todos).font(.system(size: 13)).foregroundStyle(bright)
            .buttonStyle(.plain).environment(\.colorScheme, .dark)))
        panel.pressed = { [weak self] event in self?.open == .find && self?.launcher?.handle(key: Int(event.keyCode)) == true }
        // A window to choose files from, or a question, belongs in front of the notch.
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if NSApp.modalWindow != nil { self?.panel.level = .normal } } }
    }
    private static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)

    /// The screen with a real notch, even when another one is the main screen. Without one, the main screen.
    static var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first }

    // MARK: Size

    /// Without a real notch it draws one the usual size.
    func layOut() {
        guard let screen = Self.screen else { return }
        let bar = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            cutout = CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
        } else { cutout = CGSize(width: 185, height: bar) }
        fit()
    }

    var panels: [Panel] { chosen(Prefs.text("notchPanels")).filter { Panel.picks.contains($0) } }
    /// How wide the open panel is.
    var across: CGFloat { open == .settings ? Self.settingsSize.width : open == .find ? 720 : open == .leave ? 664 : 560 }
    private static let settingsSize = CGSize(width: 880, height: 580)

    /// Under a camera 32 points tall.
    static let heights: [Panel: CGFloat] = [.now: 266, .day: 290, .todo: 216, .timer: 266, .notes: 292, .files: 282, .claude: 262, .mirror: 252, .apps: 370, .updates: 400, .translate: 340, .scores: 370, .wifi: 340, .phone: 372]

    var size: CGSize {
        if open == .settings { return CGSize(width: Self.settingsSize.width, height: cutout.height + min(Self.settingsSize.height, (Self.screen?.visibleFrame.height ?? 900) - 40)) }
        if open == .find { return CGSize(width: across, height: cutout.height + 10 + (launcher.map(FindPanel.height) ?? 0)) }
        if open == .leave { return CGSize(width: across, height: cutout.height + (trip.now?.path.isEmpty == false ? 262 : 118) + (byHand ? 48 : 0)) }
        if let open { return CGSize(width: across, height: cutout.height - 32 + (open == .due ? 172 + 44 * CGFloat(Due.shared.lines) : open == .todo && model.podium != nil ? 216 + 44 * CGFloat(min(todos.items.count, 4)) : open == .mirror && Mirror.allowed ? 420 : Self.heights[open] ?? 290)) }
        if let pull { return CGSize(width: max(cutout.width, 170 + min(CGFloat(pulled(pull)), 20) * 3.3), height: cutout.height + min(max(pull, 0), 300)) }
        if claude.asking != nil { return CGSize(width: max(cutout.width + 300, 500), height: cutout.height + (claude.asking!.ask.about.isEmpty ? 152 : 174)) }
        if dragging != nil { return CGSize(width: max(cutout.width + 260, 460), height: cutout.height + 134) }
        if question != nil { return CGSize(width: max(cutout.width + 330, 520), height: cutout.height + 60) }
        if level != nil { return CGSize(width: max(cutout.width + 110, 340), height: cutout.height + 44) }
        if voice.isActive { return CGSize(width: voice.words.count > 60 ? 460 : max(cutout.width + 130, 370), height: cutout.height + (voice.words.count > 150 ? 104 : voice.words.count > 110 ? 80 : 60)) }
        if notice != nil { return CGSize(width: max(cutout.width + 130, 370), height: cutout.height + 60) }
        if ear != nil { return CGSize(width: cutout.width + 230, height: cutout.height) }
        return CGSize(width: cutout.width + (room == .all ? wings * 2 : 0) + (hovering ? 12 : 0), height: cutout.height + (hovering ? 4 : 0))
    }
    private var wings: CGFloat {
        let long = beside.map(\.count).max() ?? 0
        return long == 0 && !micWants ? 0 : long < 3 ? 48 : long < 6 ? 70 : long < 9 ? 92 : 132
    }

    /// The window is only ever as big as what it shows, so it never covers anything else. It grows before the shape does and shrinks after.
    private func fit() {
        guard Prefs.on("notch"), let screen = Self.screen else { return panel.orderOut(nil) }
        guard pull == nil else { return } // it has all the room it needs until you let go
        closing?.cancel()
        func frame(_ size: CGSize) -> NSRect {
            let size = CGSize(width: size.width + 40, height: size.height + (open == nil ? 8 : 20)) // room for the curves at the top, and a little bounce
            return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)
        }
        let next = frame(size), now = panel.frame
        if now.width > next.width || now.height > next.height, panel.isVisible {
            panel.setFrame(next.union(now), display: true)
            let shrink = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.panel.setFrame(frame(self.size), display: true)
            }
            closing = shrink
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: shrink)
        } else { panel.setFrame(next, display: true) }
        if room == .none, isIdle, flash == nil {
            let leave = DispatchWorkItem { [weak self] in if let self, self.room == .none, self.isIdle, self.flash == nil { self.panel.orderOut(nil) } }
            closing?.cancel()
            closing = leave
            return DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: leave)
        }
        panel.orderFrontRegardless()
    }

    // MARK: Opening

    func toggle() { byHand = open == nil; open == nil ? show(trip.isBeside ? .leave : ends != nil && panels.contains(.timer) ? .timer : panels.first ?? .now) : close() }

    /// The window takes its new room first and the shape grows inside it a moment later, so nothing is cut off.
    private func grow(_ change: @escaping () -> Void) {
        guard Prefs.on("notch"), let screen = Self.screen else { return change() }
        closing?.cancel()
        let room = CGSize(width: Self.settingsSize.width + 40, height: cutout.height + Self.settingsSize.height + 20)
        panel.setFrame(NSRect(x: screen.frame.midX - room.width / 2, y: screen.frame.maxY - room.height, width: room.width, height: room.height), display: true)
        panel.orderFrontRegardless()
        DispatchQueue.main.async { [weak self] in
            withAnimation(.easeOut(duration: 0.12)) { change() } // how fast the old contents leave; NotchView moves the shape itself
            self?.fit()
        }
    }

    func show(_ next: Panel) {
        if question != nil { answered() }
        opened()
        grow { [weak self] in self?.open = next; self?.notice = nil }
        if [.notes, .translate, .find].contains(next) { panel.makeKey() } // so you can type right away
        panel.becomesKeyOnlyIfNeeded = next != .todo // its field doesn't ask for the keyboard by itself
        if next == .now || next == .timer { model.objectWillChange.send() }
        if monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { if self?.held == false { self?.close() } } }
        }
        (entered, gone) = (false, nil)
        watch?.invalidate()
        watch = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } } // rests while a menu is open
    }

    // MARK: The pointer leaving

    private var watch: Timer?, entered = false, gone: Date?
    /// Stays open and out of the pointer's way, for moving icons in the menu bar.
    var held = false { didSet { panel.ignoresMouseEvents = held } }

    /// Closes once the pointer has been and gone. Opened with a shortcut, it waits until the pointer first comes by.
    private func look() {
        guard open != nil else { watch?.invalidate(); return }
        let picking = NSColorPanel.sharedColorPanelExists && NSColorPanel.shared.isVisible
        panel.level = picking ? .normal : Self.level
        guard let screen = Self.screen else { return }
        let area = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height + 2).insetBy(dx: -12, dy: -12)
        if area.contains(NSEvent.mouseLocation) { (entered, gone) = (true, nil); return }
        let typing = panel.isKeyWindow && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 3
        guard entered, !held, !picking, !typing, NSEvent.pressedMouseButtons == 0 else { gone = nil; return }
        if let gone { if Date().timeIntervalSince(gone) > 0.3 { close() } } else { gone = Date() }
    }

    func close() {
        if question != nil { answered() }
        guard open != nil else { return }
        watch?.invalidate()
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if panel.isKeyWindow { panel.orderOut(nil) } // gives the keyboard back
        withAnimation(.easeOut(duration: 0.12)) { open = nil }
        fit()
    }

    func hovered(_ over: Bool) {
        leaving?.cancel()
        guard over, open == nil, Prefs.text("notchOpens") == "When I point at it" else { return }
        let work = DispatchWorkItem { [weak self] in if self?.open == nil { self?.toggle() } }
        leaving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// One line that drops down, then goes away by itself.
    func say(_ words: String, _ button: String? = nil, note: String = "", icon: String = "", _ action: (() -> Void)? = nil) {
        guard Prefs.on("notch") else { return }
        let next = Notice(words: words, note: note, icon: icon, button: button, action: action)
        grow { [weak self] in self?.notice = next }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + (button == nil ? 4 : 8)) { [weak self] in if self?.notice == next { self?.hush() } }
    }

    /// The notch grows down around the level, and goes back a moment after the last press.
    func show(_ next: Level) {
        if level == nil, open == nil { grow { [weak self] in self?.level = next } } else { withAnimation(.easeOut(duration: 0.12)) { level = next } }
        levelEnds?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.12)) { self?.level = nil }
            self?.fit()
        }
        levelEnds = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }
    private var levelEnds: DispatchWorkItem?
    /// Ridgeline's own menu, for a right click on the closed notch.
    var menu: NSMenu? { didSet { panel.rightClicked = { [weak self] in self?.open == nil ? self?.menu : nil } } }

    /// One line to type, under the camera. Return sends it and Escape leaves.
    func ask(_ hint: String, _ button: String, _ send: @escaping (String) async -> Void) {
        close()
        grow { [weak self] in self?.notice = nil; self?.question = Question(hint: hint, button: button, send: send) }
        panel.makeKey()
        if monitor == nil { monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.close() } } }
    }
    func answered() {
        guard question != nil else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if panel.isKeyWindow { panel.orderOut(nil) }
        withAnimation(.easeOut(duration: 0.12)) { question = nil }
        fit()
    }
    func capture() { ask("Essay outline Friday 4pm", "Keep") { [weak self] line in let said = await Capture.keep(line); self?.answered(); self?.say(said) } }

    var report: () -> Void = {}
    func translate(_ words: String) { toTranslate = words; show(.translate) }

    /// The shape changes as you cross it, so a moment passes before it closes again.
    func drag(_ half: Half?) {
        undrag?.cancel()
        guard half == nil else {
            if open != nil || !Prefs.on("dropSend") { return }
            if dragging == nil { grow { [weak self] in self?.dragging = half } } else if dragging != half { dragging = half }
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard self?.dragging != nil else { return }
            withAnimation(.easeOut(duration: 0.12)) { self?.dragging = nil }
            self?.fit()
        }
        undrag = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }
    private var undrag: DispatchWorkItem?

    func hush() {
        withAnimation(.easeOut(duration: 0.12)) { notice = nil }
        fit()
    }

    /// Claude Code has a question, or it's been answered.
    func claudeAsks() {
        if claude.asking != nil {
            close()
            NSSound(named: "Tink")?.play()
            grow { [weak self] in self?.notice = nil; self?.changes += 1 }
        } else { withAnimation(.easeOut(duration: 0.12)) { changes += 1 }; fit() }
    }

    /// The assistant began, said more or finished.
    func heard() {
        if voice.isActive, open != nil { close() }
        let next = size
        guard next != talked else { return }
        talked = next
        grow { [weak self] in self?.changes += 1 }
    }
    private var talked = CGSize.zero

    // MARK: Every second

    private var shape: [String] = [], song = ""
    func tick() {
        if let ends, ends <= Date() {
            self.ends = nil
            paused = 480
            NSSound(named: "Glass")?.play()
            say("Time")
        }
        leave()
        guard !Front.quiet else { return }
        todos.changed = { [weak self] in self?.fit() }
        Due.shared.changed = { [weak self] in self?.fit() }
        if let all = model.podium?.todos { todos.read(all) }
        mic.tick()
        updates.tick()
        let showing = ["notchLeft", "notchRight"].map(Prefs.text)
        scores.tick(shown: open == .scores || showing.contains(Side.score.rawValue))
        let saved = (try? FileManager.default.attributesOfItem(atPath: ClaudeLine.answer.path))?[.modificationDate] as? Date
        if saved != limitsRead {
            limitsRead = saved
            limits = (try? Data(contentsOf: ClaudeLine.answer)).flatMap(ClaudeLimits.init) ?? (saved == nil ? nil : limits)
        }
        if let track = media.track, (track.player ?? track.page) != nil, track.playing, track.title != song {
            if Prefs.on("notchSongs"), !song.isEmpty, open == nil { say(track.title, note: track.artist, icon: "cover") }
            song = track.title
            media.dress()
        }
        watchCharger()
        let look = sides + ["\(mic.muted)\(mic.inUse)", "\(size)", "\(Prefs.on("notch"))"]
        if look != shape { shape = look; changes += 1; fit() }
    }

    /// What each side of the closed notch says. Empty when there's nothing to say, so the notch stays small.
    var sides: [String] { room == .all ? beside : ["", ""] }
    private var beside: [String] { ["notchLeft", "notchRight"].map { words(kind($0)) } }

    /// What a side holds. A running timer takes the right one when it has no place of its own.
    func kind(_ key: String) -> Side {
        if key == "notchRight", ends != nil, Prefs.text("notchLeft") != Side.timer.rawValue { return .timer }
        return Side(rawValue: Prefs.text(key)) ?? .nothing
    }

    private func words(_ side: Side) -> String {
        switch side {
        case .nothing: return ""
        case .song: return media.track?.playing == true ? "♪" : ""
        case .session: return limits?.session.map { "\(Int($0.used(at: Date()).rounded()))%" } ?? ""
        case .week: return limits?.week.map { "\(Int($0.used(at: Date()).rounded()))%" } ?? ""
        case .timer: return ends.map { clockText($0.timeIntervalSinceNow) } ?? ""
        case .next: return model.coming.first?.date.formatted(date: .omitted, time: .shortened) ?? ""
        case .hours: return model.podium.map { "\($0.hours.formatted(.number.precision(.fractionLength(0...1)))) h" } ?? ""
        case .battery: return Battery.now.map { "\($0.percent)%" } ?? ""
        case .weather: return model.peek.map { model.degrees($0.now) } ?? ""
        case .score: return scores.live?.line ?? ""
        case .processor: return "\(Int(MacLoad.processor * 100))%"
        case .memory: return "\(Int(MacLoad.memory.used / MacLoad.memory.all * 100))%"
        case .network: return Traffic.words(Traffic.now.in)
        }
    }

    // MARK: Timer

    /// Pulls the notch down for minutes. Letting go starts them.
    func pull(_ by: CGFloat) {
        guard open == nil, question == nil, claude.asking == nil, Prefs.on("pullTimer") else { return }
        if pull == nil { grow { [weak self] in self?.notice = nil; self?.pull = by } } else { withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.8)) { pull = by } }
    }
    func letGo() {
        guard let pull else { return }
        let minutes = pulled(pull)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { self.pull = nil; if minutes > 0 { startTimer(Double(minutes) * 60) } }
        fit()
    }
    private(set) var whole = 480.0 // how long the timer was set for, for the light around the notch

    var left: Double { ends?.timeIntervalSinceNow ?? paused }
    func runTimer() { if let ends { paused = max(ends.timeIntervalSinceNow, 0); self.ends = nil } else { whole = max(whole, paused); ends = Date().addingTimeInterval(paused) } }
    func startTimer(_ seconds: Double) { whole = seconds; ends = Date().addingTimeInterval(seconds) }
    func pauseTimer() { if ends != nil { runTimer() } }
    func setTimer(_ seconds: Double) { whole = seconds; if ends != nil { ends = Date().addingTimeInterval(seconds) } else { paused = seconds } }

    // MARK: Microphone

    /// Closed, with nothing to say but what's beside the camera.
    var isIdle: Bool { open == nil && pull == nil && claude.asking == nil && dragging == nil && question == nil && level == nil && !voice.isActive && notice == nil }

    struct Ear: Equatable { let icon: String, words: String, value: String }
    @Published private var flash: Ear? // the charger, for a moment
    var ear: Ear? {
        if let flash { return flash }
        guard room == .all else { return nil }
        if let words = trip.ear { return Ear(icon: "", words: "Leave", value: words) }
        return load.map { Ear(icon: "arrow.down", words: $0.name, value: "\(Int($0.part * 100))%") }
    }
    private var plugged: Bool?
    private func watchCharger() {
        guard let now = Battery.now else { return }
        defer { plugged = now.plugged }
        guard plugged == false, now.plugged, Prefs.on("notch") else { return }
        grow { [weak self] in self?.flash = Ear(icon: "bolt.fill", words: "Charging", value: "\(now.percent)%") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in withAnimation(.easeOut(duration: 0.12)) { self?.flash = nil }; self?.fit() }
    }

    /// While an app is listening, or you've turned the microphone off.
    var micSays: Bool { room == .all && micWants }
    private var micWants: Bool { mic.muted || (mic.inUse && Prefs.on("micLight")) }

    func flipMic() {
        let all = mic.set(!mic.muted)
        say(!all ? "One microphone has no off switch, so check your call" : mic.muted ? "Microphone off, in every app" : "Microphone on")
        changes += 1
    }

    // MARK: Files

    func convert(_ files: [URL], to ext: String) {
        converting = true
        Task {
            var made: [URL] = [], problem: String?
            for file in files {
                do { made += try await Task.detached { try await Converter.convert(file, to: ext) }.value } catch { problem = (error as? Converter.Problem)?.words ?? error.localizedDescription }
            }
            converting = false
            hold(made)
            NSLog("Converted \(made.map(\.lastPathComponent))\(problem.map { ", but: \($0)" } ?? "")")
            guard open == nil || problem != nil else { return }
            close()
            if let problem { say(problem) } else { say(made.count == 1 ? "\(made[0].lastPathComponent) is ready" : "\(made.count) files are ready", "Show") { Files.reveal(made) } }
        }
    }

    /// Time to go. It opens by itself once you're not in the middle of something, and folds up again if you don't come.
    private func leave() {
        if trip.tick() { changes += 1; fit() }
        if open == .leave, trip.now == nil { close() }
        guard trip.due, isIdle, Prefs.on("notch") else { return }
        (trip.due, byHand) = (false, false)
        show(.leave)
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in if self?.open == .leave, self?.entered == false { self?.close() } }
    }
    /// The search has more or fewer lines to show.
    func found() { if open == .find { changes += 1; fit() } }
    private(set) var byHand = false // you opened it, so the way to the other panels is there too

    func hold(_ more: [URL]) {
        for file in more where file.isFileURL && !files.contains(file) { files.append(file) }
        keep()
    }
    func drop(_ file: URL?) {
        files.removeAll { file == nil || $0 == file }
        keep()
    }
    private func keep() { Prefs.store.set(files.map(\.path), forKey: "shelf") }
}

/// Keeps what's drawn the same size and hanging from the top middle while the window around it grows and shrinks. When the drawing was as big as the window, every change of the window slid the notch in from the left.
private final class NotchRoom: NSView {
    private let inside: NSView
    init(_ inside: NSView) {
        self.inside = inside
        super.init(frame: .zero)
        addSubview(inside)
    }
    required init?(coder: NSCoder) { nil }
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        let room = NSSize(width: 1500, height: 1000)
        if inside.frame.size != room { inside.setFrameSize(room) }
        inside.setFrameOrigin(NSPoint(x: (size.width - room.width) / 2, y: size.height - room.height))
    }
}

/// Takes the keyboard only for typing, and never brings Ridgeline in front of your app.
class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    /// A menu for a right click, or a click with Control held.
    var rightClicked: () -> NSMenu? = { nil }
    /// true for a key that isn't for the text you're typing.
    var pressed: (NSEvent) -> Bool = { _ in false }
    override func sendEvent(_ event: NSEvent) {
        // While an input method is composing text, Return and the arrows belong to it.
        if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true, pressed(event) { return }
        if event.type == .leftMouseDown, !isKeyWindow {
            var hit = contentView?.hitTest(event.locationInWindow)
            while let view = hit, !(view is NSTextField || view is NSTextView) { hit = view.superview }
            clicked = hit
            if hit != nil { makeKey() }
        }
        guard event.type == .rightMouseDown || event.type == .leftMouseDown && event.modifierFlags.contains(.control), let menu = rightClicked(), let contentView else { return super.sendEvent(event) }
        NSMenu.popUpContextMenu(menu, with: event, for: contentView)
    }
    /// While another app is in front, the keyboard only comes after the click, so a text box in here would take two. This gives it to the one you clicked.
    private weak var clicked: NSView?
    override func becomeKey() {
        super.becomeKey()
        guard let field = clicked else { return }
        clicked = nil
        DispatchQueue.main.async { [weak self, weak field] in if let field, (field as? NSTextField)?.currentEditor() == nil { self?.makeFirstResponder(field) } }
    }
    /// macOS keeps ordinary windows below the menu bar. This one belongs in it.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

/// Claude Code tells its status line how much of your plan is used, after each reply. This listens in, and passes everything on to the status line you had.
enum ClaudeLine {
    static let folder = Model.support.appendingPathComponent("Ridgeline")
    static let answer = folder.appendingPathComponent("claude.json")
    private static let script = folder.appendingPathComponent("claude-line.sh")
    private static let settings = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json").resolvingSymlinksInPath()

    static func read() -> [String: Any]? {
        guard let data = try? Data(contentsOf: settings) else { return FileManager.default.fileExists(atPath: settings.path) ? nil : [:] }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
    private static func command(_ settings: [String: Any]) -> String? { (settings["statusLine"] as? [String: Any])?["command"] as? String }
    private static var ours: String { "'\(script.path.replacingOccurrences(of: "'", with: "'\\''"))'" }

    static var isOn: Bool { read().flatMap(command) == ours }

    /// Returns false, changing nothing, when Claude Code's settings can't be read.
    static func set(_ on: Bool) -> Bool {
        guard var all = read() else { return false }
        let now = command(all)
        guard on != (now == ours) else { return true }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if on {
                Prefs.store.set(now, forKey: "claudeLineBefore")
                var line = all["statusLine"] as? [String: Any] ?? ["type": "command"]
                line["command"] = ours
                all["statusLine"] = line
                let pass = now.map { "printf '%s' \"$input\" | {\n\($0)\n}\n" } ?? ""
                try """
                #!/bin/sh
                # Ridgeline reads how much of your Claude plan is used from the file this saves.
                umask 077
                input=$(cat)
                to='\(answer.path.replacingOccurrences(of: "'", with: "'\\''"))'
                printf '%s' "$input" > "$to.$$" && mv -f "$to.$$" "$to"
                \(pass)
                """.write(to: script, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            } else if let before = Prefs.store.string(forKey: "claudeLineBefore") {
                var line = all["statusLine"] as? [String: Any] ?? [:]
                line["command"] = before
                all["statusLine"] = line
            } else { all["statusLine"] = nil }
            try save(all)
            return true
        } catch { return false }
    }

    /// Keeps a copy of the file as it was, first.
    static func save(_ all: [String: Any]) throws {
        try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: settings.path) {
            let copy = folder.appendingPathComponent("claude-settings-before.json")
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: settings, to: copy)
        }
        try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: settings, options: .atomic)
    }
}

enum Battery {
    /// nil while macOS is still working it out.
    static var minutesToFull: Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return list.lazy.compactMap { (IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any])?[kIOPSTimeToFullChargeKey] as? Int }.first { $0 > 0 }
    }
    static var minutesLeft: Int? {
        let seconds = IOPSGetTimeRemainingEstimate()
        return seconds > 0 ? Int(seconds / 60) : nil
    }
    /// nil on a Mac without one.
    static var now: (percent: Int, charging: Bool, plugged: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let about = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any], about[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = about[kIOPSCurrentCapacityKey] as? Int, let full = about[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return (now * 100 / full, about[kIOPSIsChargingKey] as? Bool ?? false, about[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }
}

import RidgelineCore
import SwiftUI

/// Things Ridgeline can do, for the wheel, the launcher and the menu bar.
enum Act: String, CaseIterable {
    case mic = "Mute the microphone", clips = "Clipboard", left = "Left half", words = "Copy words off the screen", podium = "Open Podium", notes = "Notes", warmth = "Night warmth", clean = "Clean the keyboard",
         right = "Right half", fill = "Fill the screen", controls = "Control panel", board = "Edit widgets", health = "Mac health", notices = "Notifications", day = "Calendar", color = "Pick a color", awake = "Keep awake",
         talk = "Talk to Vantage", timer = "Speech timer", mirror = "Mirror", files = "Files in the tent", lock = "Show the lock screen", settings = "Ridgeline settings",
         capture = "Quick capture", emoji = "Emoji and symbols", side = "Folders at the edge", startup = "What opens with my Mac", remover = "Uninstall an app", updates = "App updates", translate = "Translate", scores = "Scores", wifi = "Wi-Fi doctor", phone = "Send to my phone", browse = "File windows", shot = "Picture of the screen",
         dim = "Dim the rest", park = "Park this window", sticky = "Note for this app", sweep = "Clear out Downloads", report = "Report a bug", tour = "Short tour", news = "What's new",
         captions = "Live captions", due = "What's due", sleep = "Sleep"

    var icon: String {
        switch self {
        case .mic: "mic.slash"; case .clips: "list.clipboard"; case .left: "rectangle.lefthalf.filled"; case .right: "rectangle.righthalf.filled"; case .fill: "rectangle.fill"; case .words: "text.viewfinder"
        case .podium: "clock"; case .notes: "pencil"; case .warmth: "moon"; case .clean: "keyboard"; case .controls: "switch.2"; case .board: "square.on.square.dashed"; case .health: "heart"; case .notices: "bell"
        case .day: "calendar"; case .color: "eyedropper"; case .awake: "cup.and.saucer"; case .talk: "waveform"; case .timer: "timer"; case .mirror: "person.crop.square"; case .files: "tent"; case .lock: "lock"; case .settings: "gearshape"
        case .capture: "square.and.pencil"; case .emoji: "face.smiling"; case .side: "sidebar.left"; case .startup: "power"; case .remover: "trash"; case .updates: "arrow.down.app"; case .translate: "character.bubble"; case .scores: "sportscourt"; case .wifi: "wifi"; case .phone: "iphone"; case .browse: "folder"; case .shot: "camera.viewfinder"
        case .dim: "circle.lefthalf.filled"; case .park: "rectangle.righthalf.inset.filled.arrow.right"; case .sticky: "note.text"; case .sweep: "arrow.down.circle.dotted"; case .report: "ladybug"; case .tour: "map"; case .news: "sparkles"
        case .captions: "captions.bubble"
        case .due: "checklist"
        case .sleep: "moon.zzz"
        }
    }
    static let first: [Act] = [.mic, .clips, .left, .words, .podium, .notes, .warmth, .clean]
}

/// Hold Control and Option, point at something, let go.
@MainActor final class Wheel: ObservableObject {
    @Published fileprivate var picked: Int?
    var run: (Act) -> Void = { _ in }
    private var monitor: Any?, panel: NSPanel?, watch: Timer?, held: Date?, center = NSPoint.zero
    fileprivate static var acts: [Act] { let all: [Act] = chosen(Prefs.text("wheelActs")); return all.isEmpty ? Act.first : Array(all.prefix(8)) }

    func match() {
        let on = Prefs.on("wheel") && Snapper.allowed // macOS only tells apps about keys with that permission
        if on, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in MainActor.assumeIsolated { self?.keys(event.modifierFlags) } }
        } else if !on, let old = monitor { NSEvent.removeMonitor(old); monitor = nil; close() }
    }

    private static let both: NSEvent.ModifierFlags = [.control, .option]
    private func keys(_ flags: NSEvent.ModifierFlags) {
        let held = flags.intersection([.control, .option, .command, .shift]) == Self.both
        if held, watch == nil {
            self.held = Date()
            center = NSEvent.mouseLocation
            watch = .scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        }
    }

    private func look() {
        guard let held else { return close() }
        let flags = CGEventSource.flagsState(.combinedSessionState), both = flags.contains([.maskControl, .maskAlternate]), waited = Date().timeIntervalSince(held)
        // Any other key means it was a shortcut such as Control Option Left.
        if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < waited || flags.contains(.maskCommand) || flags.contains(.maskShift) || !NSEvent.pressedMouseButtons.isZero { return close() }
        if !both {
            let pick = panel?.isVisible == true ? picked : nil
            close()
            if let pick, Self.acts.indices.contains(pick) { run(Self.acts[pick]) }
            return
        }
        if waited > 0.35, panel?.isVisible != true { show() }
        guard panel?.isVisible == true else { return }
        let p = NSEvent.mouseLocation, next = Self.slice(p.x - center.x, p.y - center.y, of: Self.acts.count)
        if next != picked { withAnimation(.easeOut(duration: 0.12)) { picked = next } }
    }

    /// Which slice a direction falls in, the first one straight up and the rest clockwise. nil near the middle.
    static func slice(_ x: Double, _ y: Double, of count: Int) -> Int? {
        guard count > 0, hypot(x, y) > 28 else { return nil }
        let turn = atan2(x, y) / (2 * .pi)
        return Int(((turn < 0 ? turn + 1 : turn) * Double(count)).rounded()) % count
    }

    private func show() {
        if panel == nil {
            let made = desktopPanel(WheelView(wheel: self))
            made.level = .popUpMenu
            made.ignoresMouseEvents = true
            panel = made
        }
        center = NSEvent.mouseLocation
        picked = nil
        let side: CGFloat = 520
        // Near an edge the wheel moves in to fit, and directions still count from the pointer.
        let room = (NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.screens.first)?.frame ?? .zero
        panel?.setFrame(NSRect(x: min(max(center.x, room.minX + 250), room.maxX - 250) - side / 2, y: min(max(center.y, room.minY + 250), room.maxY - 250) - side / 2, width: side, height: side), display: true)
        panel?.orderFrontRegardless()
    }
    private func close() {
        watch?.invalidate()
        (watch, held, picked) = (nil, nil, nil)
        panel?.orderOut(nil)
    }
    /// For the build's own check, which can't hold keys down.
    func demo() { show(); picked = 2 }
}

private extension Int { var isZero: Bool { self == 0 } }

private struct WheelView: View {
    @ObservedObject var wheel: Wheel
    var body: some View {
        let acts = Wheel.acts
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(nsColor: NSColor(hex: "#04080f")).opacity(0.94), Color(nsColor: NSColor(hex: "#04080f")).opacity(0.8), .clear], center: .center, startRadius: 90, endRadius: 258))
            Circle().strokeBorder(bright.opacity(0.18), lineWidth: 1).frame(width: 200, height: 200)
            if let at = wheel.picked {
                let slice = 1 / Double(acts.count)
                Circle().trim(from: 0, to: slice * 0.8).stroke(warm, style: StrokeStyle(lineWidth: 3, lineCap: .round)).frame(width: 200, height: 200).rotationEffect(.degrees((Double(at) - 0.4) * slice * 360 - 90))
            }
            Text(wheel.picked.map { acts[$0].rawValue } ?? "Point at one").font(.system(size: 15, weight: .medium)).foregroundStyle(wheel.picked == nil ? quiet : bright).multilineTextAlignment(.center).frame(width: 150)
            ForEach(Array(acts.enumerated()), id: \.offset) { at, act in
                let turn = Double(at) / Double(acts.count) * 2 * .pi, on = wheel.picked == at
                Image(systemName: act.icon).font(.system(size: 21)).foregroundStyle(on ? Color(nsColor: NSColor(hex: "#14181f")) : bright).frame(width: 74, height: 74).background(Circle().fill(on ? warm : .clear)).offset(x: 152 * sin(turn), y: -152 * cos(turn))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityHidden(true)
    }
}

/// Small news for the notch: headphones connecting, something about to start, a download coming in.
@MainActor final class News: ObservableObject {
    struct Load: Equatable { let name: String, part: Double }
    @Published private(set) var load: Load?
    var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }
    private let model: Model
    private var worn: Set<String>?, told: Set<String> = [], listener: Any?, loads: [Progress] = []
    init(model: Model) { self.model = model }

    func tick() {
        if Prefs.on("sayPods") {
            let now = Sound.bluetooth
            for name in now.subtracting(worn ?? now) { connected(name) }
            worn = now
        } else { worn = nil }
        if Prefs.on("saySoon") {
            for item in model.coming.prefix(3) where item.date.timeIntervalSinceNow <= 300 && told.insert("\(item.title)\(item.date)").inserted {
                let minutes = max(Int((item.date.timeIntervalSinceNow / 60).rounded(.up)), 1), words = "\(item.title) in \(minutes) \(minutes == 1 ? "minute" : "minutes")"
                if let link = item.link { say(words, "Join") { NSWorkspace.shared.open(link) } } else { say(words, nil, nil) }
            }
        }
        let say = Prefs.on("sayLoads"), watch = say || Prefs.on("nightCheck")
        if watch, listener == nil {
            // Browsers tell Finder how far a download is, which is how its icon fills up. This listens to the same thing.
            listener = Progress.addSubscriber(forFileURL: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]) { [weak self] progress in
                DispatchQueue.main.async { self?.loads.append(progress) }
                return { DispatchQueue.main.async { self?.ended(progress) } }
            }
        } else if !watch, let old = listener { Progress.removeSubscriber(old); listener = nil; loads = [] }
        loads.removeAll { $0.isFinished || $0.isCancelled }
        let next = !say ? nil : loads.last.map { Load(name: Self.name($0), part: $0.fractionCompleted) }
        if next != load { load = next }
    }

    /// The downloads still coming in.
    var running: [String] { loads.filter { !$0.isFinished && !$0.isCancelled }.map(Self.name) }

    private static func name(_ progress: Progress) -> String {
        var url = progress.fileURL
        if let at = url, ["download", "crdownload", "part"].contains(at.pathExtension) { url = at.deletingPathExtension() }
        return url?.lastPathComponent ?? "A download"
    }
    private func ended(_ progress: Progress) {
        loads.removeAll { $0 === progress }
        guard Prefs.on("sayLoads"), progress.fractionCompleted >= 1, !progress.isCancelled else { return }
        let name = Self.name(progress)
        if name.hasSuffix(".dmg"), Prefs.on("installImages") { return } // the installer speaks up about that one
        let file = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: file.path) else { return say("Download finished", nil, nil) }
        say("\(name) is downloaded", "Open") { NSWorkspace.shared.open(file) }
    }

    private func connected(_ name: String) {
        Task {
            try? await Task.sleep(for: .seconds(2)) // the case and each side report a moment later
            let found = await Task.detached { Gadget.all() }.value.first { $0.name == name }
            say([name, found?.shown ?? "connected"].filter { !$0.isEmpty }.joined(separator: "  "), nil, nil)
        }
    }
}

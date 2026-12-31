import CoreImage.CIFilterBuiltins
import CoreWLAN
import Network
import RidgelineCore
import SwiftUI
import SystemConfiguration

/// A page this Mac gives to your phone over your own Wi-Fi. What you drag there with a finger moves on this screen, and lands where you let go.
@MainActor final class PhoneLink: ObservableObject {
    @Published private(set) var problem: String?
    var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }
    private var listener: NWListener?, calls: [ObjectIdentifier: PhoneCall] = [:], retry = Date.distantPast
    private let ghost = Ghost()
    private var landed: [URL] = []
    private nonisolated static let port: NWEndpoint.Port = 47620 // always the same, so the page you saved on your phone keeps working

    private static var key: String {
        if let key = Prefs.store.string(forKey: "phoneCode"), !key.isEmpty { return key }
        let key = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
        Prefs.store.set(key, forKey: "phoneCode")
        return key
    }
    /// The code sits after the #, which a browser never sends by itself.
    static var address: String { "http://\((SCDynamicStoreCopyLocalHostName(nil) as String?) ?? "localhost").local:\(port)/#\(key)" }

    static func picture(_ words: String) -> NSImage? {
        let code = CIFilter.qrCodeGenerator()
        code.message = Data(words.utf8)
        guard let image = code.outputImage, let drawn = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return NSImage(cgImage: drawn, size: image.extent.size)
    }

    // MARK: On and off

    /// Listens only while it's switched on.
    func match() {
        guard Prefs.on("phoneSync") else { return stop() }
        guard listener == nil, Date() > retry else { return }
        do {
            let rules = NWParameters.tcp
            rules.allowLocalEndpointReuse = true
            let next = try NWListener(using: rules, on: Self.port)
            next.newConnectionHandler = { [weak self] line in MainActor.assumeIsolated { self?.answer(line) } }
            next.stateUpdateHandler = { [weak self, weak next] state in
                MainActor.assumeIsolated {
                    guard let self, let next, self.listener === next else { return }
                    if case .ready = state { self.problem = nil }
                    if case .failed(let why) = state { NSLog("Phone: \(why)"); self.problem = "Your phone can't connect right now. Trying again."; self.stop(); self.retry = Date().addingTimeInterval(20) }
                }
            }
            listener = next
            next.start(queue: .main)
        } catch { NSLog("Phone: \(error)"); retry = Date().addingTimeInterval(20) }
    }
    private func stop() {
        listener?.cancel()
        listener = nil
        calls.values.forEach { $0.end() }
        calls = [:]
    }
    /// Phones that had the old code can't send any more.
    func forget() {
        Prefs.store.removeObject(forKey: "phoneCode")
        Prefs.store.set(false, forKey: "phoneSeen")
        stop()
        match()
    }

    /// Anyone nearby could read along on Wi-Fi without a password.
    static var open: Bool {
        guard let wifi = CWWiFiClient.shared().interface(), wifi.powerOn(), wifi.wlanChannel() != nil else { return false }
        return wifi.security() == .none
    }

    private func answer(_ line: NWConnection) {
        guard calls.count < 24, !Self.open else { return line.cancel() }
        let call = PhoneCall(line, key: Self.key)
        call.act = { [weak self] in self?.did($0, $1, $2) ?? (404, "") }
        call.coming = { [weak self] in self?.ghost.wait(nil) }
        let id = ObjectIdentifier(call)
        call.gone = { [weak self] cut in
            self?.calls[id] = nil
            if cut { self?.ghost.away(); self?.landed = [] }
        }
        calls[id] = call
        call.start()
    }

    // MARK: What the phone says

    private func did(_ one: PhoneRequest, _ body: Data, _ file: URL?) -> (Int, String) {
        let last = one.query["last"] != "0"
        switch one.path {
        case "/hello":
            if !Prefs.on("phoneSeen") { Prefs.store.set(true, forKey: "phoneSeen") }
            let size = NSScreen.screens.first?.frame.size ?? CGSize(width: 16, height: 10)
            let about = ["name": Host.current().localizedName ?? "Your Mac", "ratio": size.width / size.height] as [String: Any]
            return (200, (try? JSONSerialization.data(withJSONObject: about)).map { String(decoding: $0, as: UTF8.self) } ?? "{}")
        case "/hold": landed = []; ghost.hold(NSImage(data: body), one.place)
        case "/move": ghost.move(one.place)
        case "/let": ghost.move(one.place); ghost.wait(15)
        case "/away": ghost.away()
        case "/words":
            let words = String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), link = phoneLink(words)
            guard !words.isEmpty else { return (400, "") }
            let kept = link.map { (name: phoneName($0.host) + ".webloc", data: try? PropertyListSerialization.data(fromPropertyList: ["URL": $0.absoluteString], format: .xml, options: 0)) } ?? (name: "Note from phone.txt", data: Data(words.utf8))
            let from = FileManager.default.temporaryDirectory.appendingPathComponent("phone-\(UUID().uuidString)")
            guard let data = kept.data, (try? data.write(to: from)) != nil, land(from, kept.name, one.place) else { ghost.away(); return (507, "") }
            finish(last, link)
        case "/drop":
            guard let file else { return (400, "") }
            // What came from another device is marked that way, so macOS checks an app or a script before it opens.
            var from = file, marks = URLResourceValues()
            marks.quarantineProperties = [kLSQuarantineAgentNameKey as String: "Ridgeline", kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String]
            try? from.setResourceValues(marks)
            guard land(file, phoneName(one.headers["x-name"]), one.place) else { ghost.away(); return (507, "") }
            finish(last, nil)
        default: return (404, "")
        }
        return (200, "")
    }

    /// Moves it to the desktop, then asks Finder to put its icon where the finger was.
    private func land(_ file: URL, _ name: String, _ place: CGPoint) -> Bool {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        let to = desktop.appendingPathComponent(freeName(name) { FileManager.default.fileExists(atPath: desktop.appendingPathComponent($0).path) })
        do { try FileManager.default.moveItem(at: file, to: to) } catch { NSLog("Phone: \(error)"); try? FileManager.default.removeItem(at: file); return false }
        if let size = NSScreen.screens.first?.frame.size {
            let n = landed.count, x = min(max(place.x * size.width + Double(n % 4) * 110, 60), size.width - 60), y = min(max(place.y * size.height + Double(n / 4) * 120, 80), size.height - 110)
            Task.detached {
                _ = script("on run a\ntell application \"Finder\" to set desktop position of item (item 1 of a) of desktop to {(item 2 of a) as integer, (item 3 of a) as integer}\nend run", [to.lastPathComponent, "\(Int(x))", "\(Int(y))"])
            }
        }
        landed.append(to)
        return true
    }
    private func finish(_ last: Bool, _ link: URL?) {
        guard last else { return ghost.wait(15) }
        ghost.land()
        let files = landed
        landed = []
        if let link, files.count == 1 { say("\(link.host ?? "A link") is on your desktop", "Open") { NSWorkspace.shared.open(link) } } else {
            say(files.count == 1 ? "\(files[0].lastPathComponent) is on your desktop" : "\(files.count) things are on your desktop", "Show") { Files.reveal(files) }
        }
    }
}

/// One line to the phone. Everything but the page itself needs the code, and files go straight to disk, so a long video doesn't fill the memory.
private final class PhoneCall {
    var act: @MainActor (PhoneRequest, Data, URL?) -> (Int, String) = { _, _, _ in (404, "") }
    var coming: @MainActor () -> Void = {}, gone: @MainActor (Bool) -> Void = { _ in }
    private let line: NWConnection, key: String
    private var waiting = Data(), now: PhoneRequest?, left = 0, body = Data(), file: (url: URL, handle: FileHandle)?, quiet: DispatchWorkItem?, over = false

    init(_ line: NWConnection, key: String) { (self.line, self.key) = (line, key) }

    func start() {
        line.stateUpdateHandler = { [weak self] state in
            switch state { case .failed, .cancelled: self?.end(); default: break }
        }
        line.start(queue: .main)
        next()
    }
    func end() {
        guard !over else { return }
        over = true
        quiet?.cancel()
        line.cancel()
        let cut = file != nil
        if let file { try? file.handle.close(); try? FileManager.default.removeItem(at: file.url) }
        file = nil
        MainActor.assumeIsolated { gone(cut) }
    }

    private func next() {
        quiet?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.end() }
        quiet = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
        line.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { [weak self] data, _, done, problem in
            guard let self, !self.over else { return }
            if let data { self.waiting.append(data) }
            if self.take() { done || problem != nil ? self.end() : self.next() }
        }
    }

    /// False once an answer is on its way, which goes on listening by itself.
    private func take() -> Bool {
        if now == nil {
            switch PhoneRequest.read(waiting) {
            case .more: return true
            case .bad: reply(400, stay: false); return false
            case .ready(let one, let start):
                waiting = Data(waiting.dropFirst(start))
                if one.method == "GET", let kind = ["/": "text/html; charset=utf-8", "/mountain.jpg": "image/jpeg"][one.path] {
                    reply(200, Bundle.main.url(forResource: one.path == "/" ? "phone.html" : "mountain.jpg", withExtension: nil).flatMap { try? Data(contentsOf: $0) } ?? Data(), kind: kind)
                    return false
                }
                guard one.method == "POST", one.headers["x-key"] == key else { reply(403, stay: false); return false }
                guard one.path == "/drop" || one.length < 3_000_000 else { reply(413, stay: false); return false }
                if one.path == "/drop" {
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("phone-\(UUID().uuidString)")
                    guard FileManager.default.createFile(atPath: url.path, contents: nil), let handle = try? FileHandle(forWritingTo: url) else { reply(507, stay: false); return false }
                    file = (url, handle)
                    MainActor.assumeIsolated { coming() }
                }
                (now, left, body) = (one, one.length, Data())
            }
        }
        guard let one = now else { return true }
        let part = waiting.prefix(left)
        if let file { do { try file.handle.write(contentsOf: part) } catch { reply(507, stay: false); return false } } else { body.append(part) }
        left -= part.count
        waiting = Data(waiting.dropFirst(part.count))
        guard left == 0 else { return true }
        let whole = file?.url
        try? file?.handle.close()
        (file, now) = (nil, nil)
        let (code, words) = MainActor.assumeIsolated { act(one, body, whole) }
        reply(code, Data(words.utf8))
        return false
    }

    private func reply(_ code: Int, _ body: Data = Data(), kind: String = "application/json", stay: Bool = true) {
        let head = "HTTP/1.1 \(code) \(code == 200 ? "OK" : "No")\r\nContent-Type: \(kind)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nConnection: \(stay ? "keep-alive" : "close")\r\n\r\n"
        line.send(content: Data(head.utf8) + body, completion: .contentProcessed { [weak self] problem in
            guard let self, !self.over else { return }
            guard problem == nil, stay else { return self.end() }
            if self.waiting.isEmpty || self.take() { self.next() }
        })
    }
}

/// What you're dragging on the phone, on this screen. Its window is there only while something is in the air, and clicks go through it.
@MainActor private final class Ghost {
    private var window: NSWindow?, card = CALayer(), ends: DispatchWorkItem?, turn = 0
    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func hold(_ picture: NSImage?, _ place: CGPoint) {
        guard let screen = NSScreen.screens.first else { return }
        clear()
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .screenSaver // above a full-screen panel of ours too
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        let room = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        room.wantsLayer = true
        window.contentView = room
        let whole = picture?.size ?? CGSize(width: 1, height: 1), fit = 230 / max(whole.width, whole.height, 1), size = CGSize(width: whole.width * fit, height: whole.height * fit)
        card = CALayer()
        card.bounds = CGRect(origin: .zero, size: size)
        card.shadowOpacity = 0.45
        card.shadowRadius = 26
        card.shadowOffset = CGSize(width: 0, height: -14)
        card.shadowPath = CGPath(roundedRect: card.bounds, cornerWidth: 16, cornerHeight: 16, transform: nil)
        let face = CALayer()
        face.frame = card.bounds
        face.cornerRadius = 16
        face.cornerCurve = .continuous
        face.masksToBounds = true
        face.backgroundColor = cgColor("#1b2637")
        face.contents = picture
        face.contentsGravity = .resizeAspectFill
        card.addSublayer(face)
        card.position = CGPoint(x: place.x * room.bounds.width, y: still ? spot(place, room).y : -size.height / 2) // up from the bottom edge, as if off the phone
        card.setAffineTransform(CGAffineTransform(scaleX: 0.7, y: 0.7))
        room.layer?.addSublayer(card)
        self.window = window
        window.orderFrontRegardless()
        CATransaction.flush()
        animate(0.22) { card.setAffineTransform(.identity); card.position = spot(place, room) }
        wait(5)
    }
    private func spot(_ place: CGPoint, _ room: NSView) -> CGPoint { CGPoint(x: place.x * room.bounds.width, y: (1 - place.y) * room.bounds.height) }

    func move(_ place: CGPoint) {
        guard let room = window?.contentView else { return }
        animate(0.09) { card.position = spot(place, room) } // about the time until the finger's next word, so it glides
        wait(5)
    }
    /// Goes away by itself if the phone falls silent. nil waits for as long as a file is coming in.
    func wait(_ seconds: Double?) {
        ends?.cancel()
        guard let seconds, window != nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.away() }
        ends = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
    func land() { leave(0.3) }
    func away() { leave(0.8) }

    private func leave(_ scale: CGFloat) {
        ends?.cancel()
        guard window != nil else { return }
        let mine = turn
        animate(0.32) { if !still { card.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale)) }; card.opacity = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in if self?.turn == mine { self?.clear() } }
    }
    private func clear() { turn += 1; ends?.cancel(); window?.orderOut(nil); window = nil }
    private func animate(_ seconds: Double, _ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(seconds)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        change()
        CATransaction.commit()
    }
}

/// The right side of the notch's Phone panel: a code to scan once.
struct PhoneCode: View {
    @ObservedObject var phone: PhoneLink
    let tint: Color
    @AppStorage("phoneSync") private var on = false
    @AppStorage("phoneSeen") private var seen = false
    @State private var again = false
    var body: some View {
        VStack(spacing: 12) {
            if !on {
                Image(systemName: "hand.draw").font(.system(size: 34, weight: .light)).foregroundStyle(tint)
                Text("Drag photos and links here from your iPhone").multilineTextAlignment(.center).foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true)
                Button("Connect") { on = true }.buttonStyle(Pill(fill: tint, ink: ink))
            } else if PhoneLink.open {
                note("wifi.exclamationmark", "This Wi-Fi has no password, so phone sync waits until you're on another")
            } else if let problem = phone.problem {
                note("exclamationmark.triangle", problem)
            } else if seen, !again {
                note("iphone.radiowaves.left.and.right", "Your phone is connected. Open Ridgeline's page on it to send something")
                Button("Show the Code") { again = true }.buttonStyle(Pill())
            } else {
                if let code = PhoneLink.picture(PhoneLink.address) {
                    Image(nsImage: code).interpolation(.none).resizable().frame(width: 136, height: 136).padding(8).background(RoundedRectangle(cornerRadius: 12).fill(.white)).accessibilityLabel("A code for your phone's camera")
                }
                Text("Point your iPhone's camera here").multilineTextAlignment(.center).foregroundStyle(quiet)
            }
        }
        .frame(width: 168)
    }
    private func note(_ icon: String, _ words: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 30, weight: .light)).foregroundStyle(tint)
            Text(words).multilineTextAlignment(.center).foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true)
        }
    }
}

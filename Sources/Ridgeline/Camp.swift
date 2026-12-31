import AppKit
import RidgelineCore

/// The climber and the tent. The pictures are cut from one sheet: every move one after the other, 30 across.
final class Camp {
    enum Clip: Int, CaseIterable {
        case walk, rest, drink, wave, flag, storm, star, crawl
        var frames: Int { [60, 60, 60, 30, 60, 42, 54, 36][rawValue] }
        var seconds: Double { [1.6, 5, 4.5, 1.1, 3, 1.4, 3, 1.6][rawValue] }
        /// Where the headlamp is, in meters from the climber's feet.
        var lamp: CGPoint { [CGPoint(x: 0.283, y: 1.556), .init(x: 0.15, y: 1.22), .init(x: 0.15, y: 1.23), .init(x: 0.15, y: 1.6), .init(x: 0.2, y: 1.59), .init(x: 0.4, y: 1.51), .init(x: 0.12, y: 1.62), .init(x: 0.6, y: 0.7)][rawValue] }

        static let area = CGRect(x: -0.95, y: -0.12, width: 2, height: 2.3) // of one picture, in meters around the feet
        var still: Int { [10, 20, 0, 10, 30, 10, 18, 12][rawValue] }
        /// Which part of the sheet is this picture: the big sheet holds every move, the close-up sheets one each, 8 across.
        func shot(_ frame: Int, close: Bool = false) -> CGRect {
            let all = Self.allCases, across = close ? 8 : 30, place = frame + (close ? 0 : all[..<rawValue].map(\.frames).reduce(0, +))
            let down = ((close ? frames : all.map(\.frames).reduce(0, +)) + across - 1) / across
            return CGRect(x: Double(place % across) / Double(across), y: Double(place / across) / Double(down), width: 1 / Double(across), height: 1 / Double(down))
        }
    }

    let layer = CALayer()
    private let fire = Campfire(wide: 17, small: true), tent = CALayer(), glow = CALayer(), halo = CAGradientLayer(), body = CALayer(), lamp = CAGradientLayer()
    private var x: Double?, line: RidgeLine?, sky: Sky?, wet = false, busy: DispatchWorkItem?, drinks = Date()
    private static let meter = 16.26 // points on the picture
    var still = false { didSet { if still != oldValue { idle(); fire.burn(!still) } } }
    var walked: Double { x ?? 0 }
    var climber: CGRect? { body.isHidden || x == nil ? nil : body.frame.insetBy(dx: 5, dy: 3) }
    static var tentFrame: CGRect { CGRect(x: Stage.tent - 16, y: ridgeY(Stage.tent + 16) - 38, width: 98, height: 57) }

    init() {
        func soft(_ light: CAGradientLayer, _ color: String, _ alpha: CGFloat) {
            light.type = .radial
            light.colors = [cgColor(color, alpha), cgColor(color, alpha * 0.3), cgColor(color, 0)]
            light.locations = [0, 0.3, 1]
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
        }
        soft(halo, "#ff9642", 0.34)
        soft(lamp, "#fff4e0", 0.95)
        lamp.bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
        settle()
        let size = CGSize(width: Clip.area.width * Self.meter, height: Clip.area.height * Self.meter)
        body.bounds = CGRect(origin: .zero, size: size)
        body.anchorPoint = CGPoint(x: -Clip.area.minX / Clip.area.width, y: Clip.area.maxY / Clip.area.height) // the feet
        fire.burn(true)
        [halo, tent, glow, fire.layer, body, lamp].forEach(layer.addSublayer)
        layer.isHidden = true
    }

    func feed(flare: Bool) { fire.feed(flare: flare) }

    /// Puts the tent on the mountain's edge. The climber finds the new spot the next time they're shown.
    func settle() {
        tent.frame = Self.tentFrame
        glow.frame = tent.frame
        halo.frame = tent.frame.insetBy(dx: -36, dy: -20)
        fire.layer.position = CGPoint(x: Stage.tent + 6, y: ridgeY(Stage.tent + 6) + 9)
        line = nil
        x = nil
    }

    func show(_ next: RidgeLine?, sky newSky: Sky, wet newWet: Bool) {
        guard let next, next.climber else { layer.isHidden = true; line = nil; x = nil; return }
        layer.isHidden = false
        if sky != newSky {
            sky = newSky
            tent.contents = Pictures.sprite("tent_dark", newSky)
            fire.pit.contents = Pictures.sprite("pit", newSky)
            glow.contents = Pictures.sprite("tent_lit", newSky)
            body.contents = Pictures.sprite("climber", newSky)
        }
        glow.isHidden = !next.lamp
        halo.isHidden = !next.lamp
        lamp.isHidden = !next.lamp
        let before = line, target = max(14, min(max(next.done, 0), 1) * Stage.tent), wetter = wet != newWet
        line = next
        wet = newWet
        guard let at = x, before != nil, abs(target - at) < 200, !still else { // just opened, or a new day
            x = target
            stand()
            return idle()
        }
        if next.done >= 1, before!.done < 1 { return goHome() }
        if next.flag != nil, before!.flag == nil { return act(.flag) }
        // Real steps, now and then, look better than sliding along a hair at a time.
        if target - at >= 25 { return walk(to: target) }
        if target < at - 1 { x = target; stand(); idle() }
        if wetter, busy == nil { idle() }
        if busy == nil, !wet, Date().timeIntervalSince(drinks) > 240 { drinks = Date(); act(.drink) }
    }

    private func y(_ x: Double) -> Double { (ridgeY(x - 4) + ridgeY(x) + ridgeY(x + 4)) / 3 }

    private func stand() {
        guard let x else { return }
        body.position = CGPoint(x: x, y: y(x))
    }

    private func pose(_ clip: Clip) {
        body.contentsRect = clip.shot(clip.still)
        lamp.position = CGPoint(x: body.position.x + clip.lamp.x * Self.meter, y: body.position.y - clip.lamp.y * Self.meter)
    }

    private func play(_ clip: Clip, times: Float, over seconds: Double? = nil) {
        let film = CAKeyframeAnimation(keyPath: "contentsRect")
        film.values = (0..<clip.frames).map { NSValue(rect: clip.shot($0)) }
        film.calculationMode = .discrete
        film.duration = seconds ?? clip.seconds
        film.repeatCount = times
        body.add(film, forKey: "film")
    }

    /// Sitting on a rock, or standing with the hood up in rain and snow.
    private func idle() {
        busy?.cancel()
        busy = nil
        body.removeAllAnimations()
        lamp.removeAllAnimations()
        body.isHidden = (line?.done ?? 0) >= 1 // asleep in the tent
        lamp.isHidden = body.isHidden || line?.lamp != true
        pose(wet ? .storm : .rest)
        if !still, !wet, !body.isHidden { play(.rest, times: .infinity) }
    }

    private func after(_ seconds: Double, _ then: @escaping () -> Void) {
        busy?.cancel()
        let work = DispatchWorkItem { [weak self] in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self?.busy = nil
            then()
            CATransaction.commit()
        }
        busy = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Does something once, then goes back to resting.
    func act(_ clip: Clip) {
        guard !still, busy == nil, x != nil, !body.isHidden else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pose(clip)
        let times: Float = [.wave: 3, .drink: 1, .flag: 2][clip] ?? 1
        play(clip, times: times)
        after(clip.seconds * Double(times)) { [weak self] in self?.idle() }
        CATransaction.commit()
    }

    private func walk(to target: Double, then: (() -> Void)? = nil) {
        guard busy == nil, let from = x else { return }
        let clip = wet ? Clip.storm : .walk, distance = target - from, seconds = max(distance / 11, 0.6)
        let stops = stride(from: 0.0, through: 1, by: 1 / max((distance / 2).rounded(.up), 1)).map { CGPoint(x: from + distance * $0, y: y(from + distance * $0)) }
        x = target
        stand()
        pose(clip)
        play(clip, times: .infinity, over: 25.0 / 11 * Double(clip.frames) / 60)
        for (part, off) in [(body, CGPoint.zero), (lamp as CALayer, CGPoint(x: clip.lamp.x * Self.meter, y: -clip.lamp.y * Self.meter))] {
            let go = CAKeyframeAnimation(keyPath: "position")
            go.values = stops.map { NSValue(point: CGPoint(x: $0.x + off.x, y: $0.y + off.y)) }
            go.duration = seconds
            part.add(go, forKey: "go")
        }
        after(seconds) { [weak self] in then == nil ? self?.idle() : then!() }
    }

    /// The last steps of the day: up to the tent, down on hands and knees, and in.
    private func goHome() {
        walk(to: Stage.tent) { [weak self] in
            guard let self, let from = self.x else { return }
            self.pose(.crawl)
            self.play(.crawl, times: .infinity)
            for part in [self.body, self.lamp as CALayer] {
                let go = CABasicAnimation(keyPath: "position.x"), fade = CABasicAnimation(keyPath: "opacity")
                go.byValue = 24
                fade.fromValue = 1
                fade.toValue = 0
                fade.beginTime = 2
                fade.duration = 1.2
                fade.fillMode = .forwards
                let both = CAAnimationGroup()
                both.animations = [go, fade]
                go.duration = 3.2
                both.duration = 3.2
                part.add(both, forKey: "in")
            }
            self.after(3.15) { [weak self] in self?.x = from; self?.idle() }
        }
    }
}

/// The fire in front of the tent. The gas burns for real on the graphics chip, see Live.swift, with a picture of it for when everything holds still.
final class Campfire {
    /// Its position is where the coals lie.
    let layer = CALayer(), pit = CALayer()
    private let burning = CALayer()
    private let picture = CALayer(), warmth = CAGradientLayer(), back = CALayer(), front = CALayer(), wide: Double, small: Bool

    /// `between` goes inside the flames: the logs and stones nearest to you.
    init(wide: Double, small: Bool = false, between: CALayer? = nil) {
        (self.wide, self.small) = (wide, small)
        let tall = wide * 1.75
        warmth.type = .radial
        warmth.colors = [cgColor("#ff8a34", 0.42), cgColor("#ff7a2a", 0.13), cgColor("#ff7a2a", 0)]
        warmth.locations = [0, 0.35, 1]
        warmth.startPoint = CGPoint(x: 0.5, y: 0.5)
        warmth.endPoint = CGPoint(x: 1, y: 1)
        warmth.frame = CGRect(x: -tall, y: -tall * 1.15, width: tall * 2, height: tall * 1.8)
        pit.frame = CGRect(x: -10, y: -10, width: 20, height: 15) // up close the logs are already in the picture
        picture.contents = Pictures.cloud("flame")
        picture.frame = CGRect(x: -wide / 2, y: -tall, width: wide, height: tall)
        back.addSublayer(picture)
        ([warmth] + (small ? [pit] : []) + [burning, back] + [between].compactMap { $0 } + [front]).forEach(layer.addSublayer)
        feed()
    }

    /// The fire is as high as the battery is full. Plugging in the charger throws a log on.
    func feed(flare: Bool = false) {
        let size = 0.42 + 0.58 * Outside.fuel, tall = CATransform3DMakeScale(0.5 + 0.5 * size, size, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for part in [back, front] { part.transform = tall }
        burning.opacity = Float(size)
        warmth.transform = CATransform3DMakeScale(0.6 + 0.4 * size, 0.6 + 0.4 * size, 1)
        CATransaction.commit()
        guard flare else { return }
        for part in [back, front, warmth] {
            let leap = CAKeyframeAnimation(keyPath: "transform.scale")
            leap.values = [1, 1.75, 1.45, 1.6, 1.2, 1].map { $0 * (part === warmth ? 1 : size) }
            leap.keyTimes = [0, 0.12, 0.3, 0.45, 0.75, 1]
            leap.duration = 3.4
            leap.calculationMode = .cubic
            part.add(leap, forKey: "flare")
        }
    }

    func burn(_ on: Bool) {
        warmth.removeAllAnimations()
        burning.sublayers?.forEach { $0.removeFromSuperlayer() }
        for part in [back, front] { part.sublayers?.filter { $0 is Flame }.forEach { $0.removeFromSuperlayer() } }
        picture.isHidden = false
        guard on else { return }
        Self.flicker(warmth, from: 0.65, to: 1)
        guard let flame = Flame(wide: wide, sharp: small ? 3 : 2, sparks: small ? 6 : 34) else { return }
        picture.isHidden = true
        back.addSublayer(flame)
        if Prefs.on("wind"), let smoke = Smoke(wide: wide * (small ? 0.62 : 0.4)) { burning.addSublayer(smoke) }
        // Some of the flames come out on your side of the logs.
        if !small, let near = Flame(wide: wide * 0.64, sharp: 2, strength: 0.8, mirrored: true) { near.position.y -= 4; front.addSublayer(near) }
    }

    /// Uneven, the way firelight is.
    static func flicker(_ light: CALayer, from: Double, to: Double) {
        let change = CAKeyframeAnimation(keyPath: "opacity")
        change.values = [0.6, 0.9, 0.4, 0.75, 1, 0.55, 0.8, 0.15, 0.7, 0.95, 0.5, 0.85, 0.3, 0.6].map { from + (to - from) * $0 }
        change.duration = 2.6
        change.repeatCount = .infinity
        change.calculationMode = .cubic
        light.add(change, forKey: "flicker")
    }
}

/// The tent and the climber up close, filling the desktop.
final class CloseUp {
    let layer = CALayer()

    init(sky: Sky, wet: Bool, lit: Bool, home: Bool, flag: Bool, still: Bool) {
        self.sky = sky
        // A flag once the goal is reached, and a look up at a shooting star after dark.
        turns = [.wave, .drink, .rest] + (flag ? [.flag, .rest] : []) + (lit ? [.star, .rest] : [])
        layer.masksToBounds = true
        layer.isGeometryFlipped = true
        layer.backgroundColor = .black
        func add(_ contents: CGImage?, _ frame: CGRect) -> CALayer {
            let part = CALayer()
            part.frame = frame
            part.contents = contents
            layer.addSublayer(part)
            return part
        }
        // The same sky, drawn small: stretching it is what makes it look far away.
        let back = add(Stage.still(Scenery(sky: sky), size: CGSize(width: 180, height: 112)), CGRect(x: -760, y: -330, width: 2592, height: 1620))
        back.opacity = 0.85
        let ground = CGRect(x: 0, y: 300, width: 1440, height: 600)
        let dark = Pictures.sprite("close_dark", sky, keep: false)
        _ = add(dark, ground)
        // The same view by firelight, with the lamp in the tent after dark. It flickers with the flames.
        let bright = Pictures.sprite(lit ? "close_lit" : "close_fire", sky, keep: false), glow = add(bright, ground)
        glow.opacity = lit ? 0.92 : 0.6
        if !still { Campfire.flicker(glow, from: lit ? 0.8 : 0.42, to: lit ? 1 : 0.7) }
        // The nearest logs and stones again, in front of the flames.
        let near = CALayer(), shape = CALayer(), at = CGPoint(x: 739, y: 748)
        near.bounds = CGRect(origin: .zero, size: ground.size)
        near.anchorPoint = .zero
        near.position = CGPoint(x: ground.minX - at.x, y: ground.minY - at.y)
        shape.frame = near.bounds
        shape.contents = Pictures.cloud("close-front")
        near.mask = shape
        for (contents, opacity) in [(dark, Float(1)), (bright, 0.75)] {
            let part = CALayer()
            part.frame = near.bounds
            part.contents = contents
            part.opacity = opacity
            near.addSublayer(part)
        }
        let fire = Campfire(wide: 150, between: near)
        self.fire = fire
        fire.layer.position = at
        fire.burn(!still)
        layer.addSublayer(fire.layer)
        guard !home || !still else { return }

        // In from the left, then a wave, a drink and a rest on a rock, over and over.
        let area = Camp.Clip.area, body = add(nil, CGRect(x: 0, y: 0, width: area.width * Self.meter, height: area.height * Self.meter))
        body.anchorPoint = CGPoint(x: -area.minX / area.width, y: area.maxY / area.height)
        body.position = Self.stop
        if home { // the day is over: down on hands and knees, and into the tent
            play(.crawl, .infinity, on: body)
            let go = CABasicAnimation(keyPath: "position"), fade = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
            (go.fromValue, go.toValue, go.duration) = (CGPoint(x: 800, y: 752), CGPoint(x: 925, y: 738), 4.2)
            (fade.fromValue, fade.toValue, fade.beginTime, fade.duration) = (1, 0, 3, 1.2)
            both.animations = [go, fade]
            both.duration = 4.2
            body.opacity = 0
            body.add(both, forKey: "in")
            then(4.2) { [weak body] in body?.removeFromSuperlayer() }
            return
        }
        self.body = body
        guard !still else {
            let last: Camp.Clip = wet ? .storm : .rest
            body.contents = film(last)
            body.contentsRect = last.shot(last.still, close: true)
            return
        }
        play(wet ? .storm : .walk, .infinity)
        let come = CABasicAnimation(keyPath: "position"), steps = 2.6
        come.fromValue = CGPoint(x: Self.stop.x - 187, y: Self.stop.y - 10)
        come.toValue = Self.stop
        come.duration = steps
        body.add(come, forKey: "come")
        then(steps) { [weak self] in self?.live(.wave) }
    }

    private static let meter = 160.0, stop = CGPoint(x: 470, y: 744)
    /// Where the climber stands, for clicking.
    static let climber = CGRect(x: stop.x - 130, y: stop.y - 330, width: 260, height: 350)
    private let sky: Sky, turns: [Camp.Clip]
    private var fire: Campfire?
    func feed(flare: Bool) { fire?.feed(flare: flare) }
    private var turn = 0
    private var body: CALayer?, now: Camp.Clip?, move = 0

    /// Answers a click. False when there's nobody to wave.
    func greet() -> Bool {
        guard let now else { return body != nil } // still walking in, or keeping still
        turn = now == .wave ? 1 : 0
        live(turns[turn])
        return true
    }

    private func live(_ clip: Camp.Clip) {
        let times = [.wave: 3, .rest: 3, .flag: 2][clip] ?? 1
        now = clip
        move += 1
        let mine = move
        play(clip, Float(times))
        then(clip.seconds * Double(times)) { [weak self] in if self?.move == mine { self?.next() } }
    }
    private func next() {
        turn = (turn + 1) % turns.count
        live(turns[turn])
    }
    private func film(_ clip: Camp.Clip) -> CGImage? { Pictures.sprite("close-\(clip)", sky, keep: false) }
    private func play(_ clip: Camp.Clip, _ times: Float, on part: CALayer? = nil) {
        let body = part ?? body
        let shots = (0..<clip.frames).map { NSValue(rect: clip.shot($0, close: true)) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body?.contents = film(clip)
        body?.contentsRect = shots[clip.still].rectValue
        let move = CAKeyframeAnimation(keyPath: "contentsRect")
        move.values = shots
        move.calculationMode = .discrete
        move.duration = clip == .walk || clip == .storm ? 2.3 * Double(clip.frames) / 60 : clip.seconds
        move.repeatCount = times
        body?.add(move, forKey: "film")
        CATransaction.commit()
    }
    /// Only happens if the close-up is still open by then.
    private func then(_ seconds: Double, _ what: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak layer] in if layer?.superlayer != nil { what() } }
    }
}

/// The parts of the wallpaper you can click: the climber, the tent, and everything while it's close.
@MainActor final class Campsite {
    var files: () -> [URL] = { [] }, hold: ([URL]) -> Void = { _ in }, open: () -> Void = {}, moved: () -> Void = {}
    var isNear: Bool { sheet != nil }
    private var spots: [NSPanel] = [], sheet: NSPanel?, wall: WallpaperWindow?

    private final class Spot: NSView {
        var clicked: () -> Void = {}, dropped: (([URL]) -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { clicked() }
        override func resetCursorRects() { if !(window is Sheet) { addCursorRect(bounds, cursor: .pointingHand) } }
        /// Fully clear parts of a window let clicks fall through, so this is nearly clear instead.
        override func draw(_ rect: NSRect) { NSColor(white: 0, alpha: 0.01).setFill(); rect.fill() }
        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { dropped != nil && Prefs.on("tentFiles") ? .link : [] }
        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
            dropped?(urls)
            return true
        }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .button }
        override func accessibilityPerformPress() -> Bool { clicked(); return true }
    }
    private final class Sheet: NSPanel {
        var leave: () -> Void = {}
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { leave() }
    }

    private func panel(_ kind: NSPanel.Type, _ name: String, _ clicked: @escaping () -> Void) -> NSPanel {
        let panel = kind.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = desktopLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        let spot = Spot()
        spot.clicked = clicked
        spot.setAccessibilityLabel(name)
        panel.contentView = spot
        return panel
    }

    func match(_ next: WallpaperWindow?, on: Bool) {
        if wall !== next { zoom(false); wall = next }
        guard let wall, on else { zoom(false); return spots.forEach { $0.orderOut(nil) } }
        if spots.isEmpty {
            spots = [panel(NSPanel.self, "Climber. Look closer") { [weak self] in self?.zoom(true) },
                     panel(NSPanel.self, "Tent") { [weak self] in
                         guard let self else { return }
                         self.files().isEmpty || !Prefs.on("tentFiles") ? self.zoom(true) : self.open()
                     }]
            let tent = spots[1].contentView as! Spot
            tent.dropped = { [weak self] in self?.hold($0) }
            tent.registerForDraggedTypes([.fileURL])
        }
        for (spot, area) in zip(spots, [wall.stage.climber, Camp.tentFrame]) {
            guard let area, sheet == nil else { spot.orderOut(nil); continue }
            let place = wall.stage.place(area).offsetBy(dx: wall.frame.minX, dy: wall.frame.minY)
            if spot.frame != place { spot.setFrame(place, display: true) }
            if !spot.isVisible { spot.orderFront(nil) }
        }
    }

    func zoom(_ on: Bool) {
        guard let wall, on != (sheet != nil) else { return }
        defer { moved() }
        // You asked to see this, so the climber moves on battery and with Reduce Motion too. Only the flight there is left out.
        wall.stage.zoom(on, moving: true, flying: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        guard on, wall.stage.isNear else {
            sheet?.orderOut(nil)
            sheet = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in if self?.sheet == nil { wall.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopWindow))) } } // once it has flown back
            return
        }
        wall.level = desktopLevel // over the folders on your desktop
        wall.orderFront(nil)
        let next = panel(Sheet.self, "Step back") { [weak self] in
            guard let self, let wall = self.wall else { return }
            let at = NSEvent.mouseLocation, spot = wall.stage.place(CloseUp.climber).offsetBy(dx: wall.frame.minX, dy: wall.frame.minY)
            if NSApp.currentEvent?.type == .leftMouseDown, spot.contains(at), wall.stage.greet() { return }
            self.zoom(false)
        } as! Sheet
        next.leave = { [weak self] in self?.zoom(false) }
        next.setFrame(wall.frame, display: true)
        next.orderFront(nil)
        next.makeKey() // for the Escape key
        spots.forEach { $0.orderOut(nil) }
        sheet = next
    }
}

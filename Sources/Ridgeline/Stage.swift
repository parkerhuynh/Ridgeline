import AppKit
import RidgelineCore

enum Wall: String, CaseIterable { case mountain = "Mountain", photo = "My Photo", ridges = "Ridges", stars = "Stars", drift = "Drift" }

/// Everything that decides what the wallpaper looks like. A new value fades in over the old one.
struct Scenery: Equatable {
    var wall = Wall.mountain, peak = Peak.first, sky = Sky.day, focus = false
    var stars = true, moon = true, mist = true, aurora = false
    var snow = 0.0, rain = 0.0 // how heavy, 0 for none
    var storm = false, season: Season?
    var phase = 0.5 // of the moon, see moonPhase
    var clock: ClockFace?
    var photoVersion = 0
    var heaven: NightSky.Spot?, clear = 1.0 // the real stars from there, and how much of them the clouds leave
    var lastLight = false, wind = 0.0
}

struct ClockFace: Equatable {
    var behind = true, date = true
    var font = "Clean", weight = "Medium", color = "#e9eff7"
    var size = 290.0, height = 207.0, opacity = 0.86

    static var chosen: ClockFace {
        ClockFace(behind: Prefs.on("clockBehind"), date: Prefs.on("clockDate"), font: Prefs.text("clockFont"), weight: Prefs.text("clockWeight"),
                  color: Prefs.text("clockColor"), size: Prefs.number("clockSize"), height: Prefs.number("clockHeight"), opacity: Prefs.number("clockOpacity"))
    }

    var nsFont: NSFont {
        let weights: [String: NSFont.Weight] = ["Thin": .thin, "Light": .light, "Medium": .medium, "Bold": .bold]
        let designs: [String: NSFontDescriptor.SystemDesign] = ["Rounded": .rounded, "Serif": .serif, "Mono": .monospaced]
        let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weights[weight] ?? .medium)
        guard let design = designs[font], let descriptor = base.fontDescriptor.withDesign(design) else { return base }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }
}

/// The light on the ridge: today's hours, or a Podium focus session.
struct RidgeLine: Equatable {
    struct Mark: Equatable { let at: Double, title: String, time: String }
    var done: Double // 0 to 1 across the picture
    var marks: [Mark] = []
    var color = "#fff1dc", glow = "#ffd9a8"
    var climber = false, lamp = false // a person in place of the dot, with a headlamp when it's dark
    var trail = true // the line along the edge and the footprints
    var solid = false // a full line in place of footprints
    var wind = 0.0, cold = false // both change what the climber does
    var flag: String? // what the flag on the summit says, once there is one
}

/// The wallpaper as Core Animation layers. macOS does the drawing, so the app itself stays idle.
/// Everything is placed on a 1440 by 900 picture, measured from its top left, and scaled to fill the screen.
final class Stage {
    static let size = CGSize(width: 1440, height: 900)
    let root = CALayer()
    private let world = CALayer(), ridge = CALayer(), camp: Camp
    private let live: Bool
    /// How much of the window's top the menu bar and the notch take.
    var covered = 0.0
    /// The first line on the 1440 by 900 picture that's clear of them.
    private var open: Double {
        guard covered > 0, let zoom = Optional(world.affineTransform().a), zoom > 0 else { return 0 }
        return (Self.size.height - root.bounds.height / zoom) / 2 + (covered + 10) / zoom
    }
    private var sheet = CALayer(), scene = CALayer() // the sheet fades, even while the scene on it is frozen
    private var clock: CATextLayer?, date: CATextLayer?
    private var shown: Scenery?, line: RidgeLine?
    private var sharpness: CGFloat = 2, paused = false

    /// One that's only drawn to a file isn't live.
    init(live: Bool = true) {
        self.live = live
        camp = Camp(live: live)
        root.masksToBounds = true
        root.backgroundColor = .black
        world.bounds = CGRect(origin: .zero, size: Self.size)
        world.isGeometryFlipped = true
        root.addSublayer(world)
        world.addSublayer(sheet)
        ridge.frame = world.bounds
        world.addSublayer(ridge)
        world.addSublayer(camp.layer)
        fog.frame = world.bounds
        fog.opacity = 0
        world.addSublayer(fog)
    }

    // MARK: The real sky

    private var night: NightSky?, sunlit: LastLight?
    /// Moves the stars and the last light along. Safe to call every second.
    func turn(_ now: Date, light: Double?) {
        night?.turnTo(now)
        sunlit?.climb(light)
    }
    /// A place in the window, or nil once the pointer is somewhere else.
    func look(_ point: CGPoint?) {
        guard let night else { return }
        let at = point.map { root.convert($0, to: world) }
        night.look(at.flatMap { $0.y < ridgeY($0.x) - 14 ? $0 : nil }) // not through the mountain
    }

    /// From the valley up to where you always see it from, when you unlock the Mac.
    func arrive() {
        guard !paused, near == nil else { return }
        let fly = CABasicAnimation(keyPath: "sublayerTransform"), fade = CABasicAnimation(keyPath: "opacity")
        fly.fromValue = CATransform3DTranslate(CATransform3DMakeScale(1.9, 1.9, 1), 90, 205, 0)
        fly.toValue = CATransform3DIdentity
        fly.duration = 2.6
        fly.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 0.8, 0.24, 1)
        fade.fromValue = 0.2
        fade.duration = 0.7
        world.add(fly, forKey: "fly")
        world.add(fade, forKey: "arrive")
    }

    // MARK: Fog and stars

    private let fog = CALayer()
    private var foggy = false

    /// Three slow banks of cloud over the lower half. They take their time to lift.
    /// The mountain's edge is somewhere else now, so everything on it moves.
    func redraw() {
        let same = line
        line = nil
        camp.settle()
        setRidge(same)
    }

    enum Animal: CaseIterable { case eagle, goat }

    /// An eagle glides over, or a goat crosses part of the ridge the climber isn't on.
    func visit(_ animal: Animal) {
        guard !paused, near == nil, let shown, shown.wall == .mountain, !shown.focus, let sheet = Pictures.art("\(animal) \(shown.sky)", { Pictures.sprite("\(animal)", shown.sky) }) else { return }
        let eagle = animal == .eagle, seconds = eagle ? 27.0 : 26.0
        let flap = Array(0..<36), slow = Array(36..<48)
        let glide = slow + Array(repeating: 47, count: 170) + slow.reversed()
        let frames = eagle ? flap + flap + flap + glide : flap
        let across = 8.0, down = eagle ? 6.0 : 5.0
        let body = CALayer(), side = eagle ? 104.0 : 31.7 // the goat is as big as a goat next to the climber
        body.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        body.anchorPoint = CGPoint(x: 0.5, y: eagle ? 0.5 : 0.86)
        body.contents = sheet
        body.opacity = 0
        let film = CAKeyframeAnimation(keyPath: "contentsRect")
        film.values = frames.map { NSValue(rect: CGRect(x: Double($0 % 8) / across, y: Double($0 / 8) / down, width: 1 / across, height: 1 / down)) }
        film.calculationMode = .discrete
        film.duration = Double(frames.count) / 34
        film.repeatCount = .infinity
        let path = CGMutablePath(), go = CAKeyframeAnimation(keyPath: "position"), fade = CAKeyframeAnimation(keyPath: "opacity")
        if eagle {
            path.move(to: CGPoint(x: -90, y: 330))
            path.addCurve(to: CGPoint(x: 1540, y: 90), control1: CGPoint(x: 420, y: 170), control2: CGPoint(x: 900, y: 260))
        } else {
            let from = (line?.done ?? 0) * Self.tent < 560 ? 880.0 : 240
            path.move(to: CGPoint(x: from, y: ridgeY(from) + 1))
            for x in stride(from: from + 6, through: from + 200, by: 6) { path.addLine(to: CGPoint(x: x, y: (ridgeY(x - 8) + ridgeY(x) + ridgeY(x + 8)) / 3 + 1)) }
        }
        go.path = path
        go.calculationMode = .paced
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.08, 0.92, 1]
        let all = CAAnimationGroup()
        go.duration = seconds
        fade.duration = seconds
        all.animations = [film, go, fade]
        all.duration = seconds
        world.addSublayer(body)
        CATransaction.begin()
        CATransaction.setCompletionBlock { body.removeFromSuperlayer() }
        body.add(all, forKey: "visit")
        CATransaction.commit()
    }

    func setFog(_ on: Bool) {
        let next = on && shown?.wall == .mountain && shown?.focus == false
        guard next != foggy else { return }
        foggy = next
        if next {
            for (name, x, y, seconds) in [("cloud1", -700.0, 300.0, 150.0), ("cloud2", -620, 380, 110), ("cloud1", -820, 480, 80)] {
                let bank = CALayer(), edge = CAGradientLayer()
                bank.frame = CGRect(x: x, y: y, width: 2840, height: 560)
                bank.contents = art(name) { Pictures.cloud(name) }
                edge.frame = bank.bounds
                edge.colors = [0, 1, 1, 0].map { CGColor(gray: 0, alpha: $0) }
                edge.locations = [0, 0.38, 0.7, 1]
                bank.mask = edge
                fog.addSublayer(bank)
                if !paused { animate(bank, "position.x", bank.position.x - 260, bank.position.x + 260, seconds, reverses: true) }
            }
        }
        CATransaction.begin()
        CATransaction.setAnimationDuration(paused ? 0 : next ? 2 : 6)
        if !next { CATransaction.setCompletionBlock { [weak self] in if self?.foggy == false { self?.fog.sublayers?.forEach { $0.removeFromSuperlayer() } } } }
        fog.opacity = next ? 0.8 : 0
        CATransaction.commit()
    }

    /// One shooting star, for a task that's done.
    func shoot() {
        guard !paused, near == nil else { return }
        let star = CAGradientLayer(), from = CGPoint(x: 1330, y: 70), to = CGPoint(x: 930, y: 232), turn = atan2(to.y - from.y, to.x - from.x)
        star.bounds = CGRect(x: 0, y: 0, width: 230, height: 2.4)
        star.anchorPoint = CGPoint(x: 1, y: 0.5) // its head
        star.cornerRadius = 1.2
        star.colors = [cgColor("#ffffff", 0), cgColor("#cfe0ff", 0.5), cgColor("#ffffff")]
        star.locations = [0, 0.7, 1]
        star.startPoint = CGPoint(x: 0, y: 0.5)
        star.endPoint = CGPoint(x: 1, y: 0.5)
        star.shadowColor = cgColor("#dfeaff")
        star.shadowOpacity = 1
        star.shadowRadius = 7
        star.shadowOffset = .zero
        star.position = to
        star.opacity = 0
        star.setAffineTransform(CGAffineTransform(rotationAngle: turn))
        world.insertSublayer(star, above: sheet)
        let go = CABasicAnimation(keyPath: "position"), glow = CAKeyframeAnimation(keyPath: "opacity"), both = CAAnimationGroup()
        go.fromValue = from
        go.toValue = to
        go.timingFunction = CAMediaTimingFunction(name: .easeIn)
        glow.values = [0, 1, 1, 0]
        glow.keyTimes = [0, 0.15, 0.7, 1]
        both.animations = [go, glow]
        both.duration = 1.25
        CATransaction.begin()
        CATransaction.setCompletionBlock { star.removeFromSuperlayer() }
        star.add(both, forKey: "shoot")
        CATransaction.commit()
    }

    func feed(flare: Bool) { camp.feed(flare: flare); near?.feed(flare: flare) }
    /// A place on the 1440 by 900 picture, in the window's own points.
    func place(_ frame: CGRect) -> CGRect { world.convert(frame, to: root) }
    var climber: CGRect? { camp.climber }

    func fill(_ size: CGSize, scale: CGFloat, fromTop: Bool = false) {
        let zoom = max(size.width / Self.size.width, size.height / Self.size.height)
        sharpness = zoom * scale
        camp.sharpness = sharpness
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.frame = CGRect(origin: .zero, size: size)
        world.position = CGPoint(x: size.width / 2, y: fromTop ? size.height - Self.size.height * zoom / 2 : size.height / 2)
        world.setAffineTransform(CGAffineTransform(scaleX: zoom, y: zoom))
        CATransaction.commit()
    }

    // MARK: Scenery

    /// A new sky blends in over the old one, over as many seconds as asked. A window that has just opened doesn't wait.
    func show(_ next: Scenery, fade: Bool = true, over seconds: Double = 1.2) {
        guard next != shown else { return }
        // Dragging a slider changes only these, many times a second, so they don't fade.
        var before = shown, after = next
        before?.clock = nil; before?.snow = 0; before?.rain = 0; after.clock = nil; after.snow = 0; after.rain = 0
        let fade = fade && before != after
        let old = sheet, seconds = shown == nil ? 1.2 : seconds
        shown = next
        clock = nil
        date = nil
        scene = CALayer()
        scene.frame = world.bounds
        (night, sunlit) = (nil, nil)
        build(next)
        sheet = CALayer()
        sheet.frame = world.bounds
        sheet.addSublayer(scene)
        world.insertSublayer(sheet, below: ridge)
        ridge.isHidden = next.wall != .mountain
        camp.layer.isHidden = ridge.isHidden
        if let line { camp.show(line, sky: next.focus ? .night : next.sky, rain: next.rain > 0, snow: next.snow > 0, over: fade ? seconds : 0) }
        near?.weather(storm: storm)
        if paused { freeze(scene) }
        guard fade else { return old.removeFromSuperlayer() }
        let appear = CABasicAnimation(keyPath: "opacity")
        appear.fromValue = 0
        appear.toValue = 1
        appear.duration = seconds
        appear.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        CATransaction.begin()
        CATransaction.setCompletionBlock { old.removeFromSuperlayer() }
        sheet.add(appear, forKey: "appear")
        CATransaction.commit()
    }

    private func build(_ s: Scenery) {
        switch s.wall {
        case .mountain: mountain(s)
        case .photo:
            picture("photo \(s.photoVersion) \(s.peak)") { Pictures.loadOwnPhoto() ?? Pictures.mountain(s.peak) }
            if s.mist { mist(CGRect(x: -300, y: 330, width: 1500, height: 220), 0.26, seconds: 90, reach: 420) }
            addClock(s.clock)
        case .ridges:
            gradient([(0, cgColor("#1c2838")), (0.62, cgColor("#46566a")), (1, cgColor("#5d6b7c"))])
            addClock(s.clock)
            for (seed, base, amp, color, seconds) in [
                (1.2, 520.0, 70.0, "#3c4b5e", 400.0), (2.9, 610, 80, "#283546", 280), (4.4, 710, 70, "#16202d", 190), (0.4, 810, 55, "#080d14", 130),
            ] { animate(drawnRidge(seed, base, amp, color), "position.x", 0, -1440, seconds, reverses: false) }
        case .stars:
            gradient([(0, cgColor("#05080f")), (1, cgColor("#101a29"))])
            animate(starfield(count: 800, in: 3400, centeredAt: CGPoint(x: 720, y: 300)), "transform.rotation.z", 0, 2 * .pi, 900, reverses: false)
            addClock(s.clock)
            _ = drawnRidge(0.4, 800, 45, "#030508")
        case .drift:
            gradient([(0, cgColor("#0a0f17")), (1, cgColor("#0a0f17"))])
            wander(glow("#2c4058", 1, CGRect(x: -200, y: -300, width: 1300, height: 1000)), 70)
            wander(glow("#3b3f52", 1, CGRect(x: 600, y: 50, width: 1200, height: 1000)), -95)
            addClock(s.clock)
        }
        if s.snow > 0 { snow(s.snow) }
        if s.rain > 0 { rain(s.rain) }
    }

    private func mountain(_ s: Scenery) {
        picture("mountain \(s.peak)") { Pictures.mountain(s.peak) }
        if s.focus, s.aurora {
            gradient([(0, cgColor("#02060f")), (0.42, cgColor("#061a24")), (0.7, cgColor("#0d3336"))])
            stars(s)
            wander(glow("#1fae7c", 0.42, CGRect(x: -420, y: 60, width: 1600, height: 760)), 58)
            wander(glow("#6b4fd8", 0.34, CGRect(x: 520, y: -260, width: 1300, height: 820)), -74)
            if s.moon {
                let before = scene.sublayers?.count ?? 0
                moon(s.phase)
                scene.sublayers?.dropFirst(before).forEach { $0.opacity = 0.35 } // the lights are the brightest thing up there
            }
            aurora()
        } else if s.focus {
            // The three lights of Podium's own focus screen, behind the peak.
            gradient([(0, cgColor("#0b0d14")), (1, cgColor("#141a2c"))])
            wander(glow("#3b6fe0", 0.95, CGRect(x: -500, y: -430, width: 1500, height: 1100)), 44)
            wander(glow("#8b5cf6", 0.9, CGRect(x: 520, y: -400, width: 1500, height: 1250)), -56)
            wander(glow("#14b8a6", 0.75, CGRect(x: -250, y: 180, width: 1700, height: 820)), 66)
        } else if s.rain > 0 {
            let dark = s.sky == .night
            gradient([(0, cgColor(dark ? "#05080d" : "#10161f")), (0.5, cgColor(dark ? "#10161f" : "#2a3542")), (0.72, cgColor(dark ? "#1b232d" : "#46525f"))])
            if s.storm { lightning() }
            clouds([(CGRect(x: -200, y: -160, width: 1300, height: 420), 0.75), (CGRect(x: 500, y: -190, width: 1300, height: 430), 0.7)], dark: dark)
        } else {
            switch s.sky {
            case .dawn: gradient([(0, cgColor("#26375a")), (0.38, cgColor("#7d7b9c")), (0.66, cgColor("#efb392"))])
            case .day: if s.snow > 0 { gradient([(0, cgColor("#465466", 0.5)), (0.66, cgColor("#96a3b4", 0.6))]) }
            case .dusk: gradient([(0, cgColor("#10162e")), (0.36, cgColor("#46365f")), (0.68, cgColor("#c75f5c"))])
            case .night: gradient(s.aurora || s.season == .patrick ? [(0, cgColor("#03070d")), (0.5, cgColor("#071a20")), (0.7, cgColor("#0c2a2c"))]
                                           : [(0, cgColor("#03060d")), (0.45, cgColor("#0b1528")), (0.7, cgColor("#1d2c48"))])
            }
            if s.sky == .night {
                stars(s)
                if s.aurora || s.season == .patrick { aurora() } else if s.moon, s.season != .halloween { moon(s.phase) }
            }
        }
        if s.mist { mist(CGRect(x: -300, y: 330, width: 1500, height: 220), 0.26, seconds: 90, reach: 420) }
        if let day = s.season, !s.focus {
            if [.newYear, .fourth, .diwali].contains(day), s.sky != .day { fireworks() }
            if day == .halloween ? s.sky != .day : true, let layer = Festive.sky(day, world.bounds) { scene.addSublayer(layer) }
        }
        if s.clock?.behind == true { addClock(s.clock) }
        picture("peak \(s.peak) \(s.focus ? "focus \(s.aurora)" : s.rain > 0 ? "rain" : s.sky.rawValue)") { Pictures.peak(s.peak, for: s.sky, focus: s.focus, aurora: s.focus && s.aurora, rain: s.rain > 0) }
        if s.lastLight, s.sky == .dusk, !s.focus, s.rain == 0, s.snow == 0 {
            let light = LastLight(s.peak, world.bounds)
            scene.addSublayer(light.layer)
            sunlit = light
        }
        if s.rain > 0, !s.focus { clouds([(CGRect(x: 150, y: 130, width: 760, height: 190), 0.6), (CGRect(x: 560, y: 170, width: 820, height: 170), 0.48)], dark: s.sky == .night) }
        if s.clock?.behind == false { addClock(s.clock) }
        if let day = s.season, !s.focus {
            if [.christmas, .diwali].contains(day) ? s.sky != .day : true, let layer = Festive.air(day, world.bounds) { scene.addSublayer(layer) }
            if day == .christmas, s.snow == 0, s.rain == 0 { snow(0.3) }
        }
    }

    private func art(_ key: String, _ make: () -> CGImage?) -> Any? { live ? Pictures.art(key, make) : make() }

    private func stars(_ s: Scenery) {
        guard s.stars else { return }
        guard let spot = s.heaven else { return _ = starfield(count: 230, in: 1440, centeredAt: CGPoint(x: 720, y: 300)) }
        let real = NightSky(spot, clear: s.clear, sharp: sharpness, open: open)
        scene.addSublayer(real.layer)
        night = real
    }

    private func picture(_ key: String, _ make: () -> CGImage?) {
        let layer = CALayer()
        layer.frame = world.bounds
        layer.contents = art(key, make)
        layer.contentsGravity = .resizeAspectFill
        layer.masksToBounds = true
        scene.addSublayer(layer)
    }

    private func gradient(_ stops: [(at: Double, color: CGColor)]) {
        let layer = CAGradientLayer()
        layer.frame = world.bounds
        layer.colors = stops.map(\.color)
        layer.locations = stops.map { NSNumber(value: $0.at) }
        layer.startPoint = CGPoint(x: 0.5, y: 0)
        layer.endPoint = CGPoint(x: 0.5, y: 1)
        scene.addSublayer(layer)
    }

    @discardableResult private func glow(_ color: String, _ alpha: CGFloat, _ frame: CGRect) -> CALayer {
        let layer = CAGradientLayer()
        layer.type = .radial
        layer.colors = [cgColor(color, alpha), cgColor(color, 0)]
        layer.startPoint = CGPoint(x: 0.5, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 1)
        layer.frame = frame
        scene.addSublayer(layer)
        return layer
    }

    private func mist(_ frame: CGRect, _ alpha: CGFloat, seconds: Double, reach: CGFloat) {
        let layer = glow("#aabace", alpha, frame)
        animate(layer, "position.x", frame.midX - reach, frame.midX + reach, seconds, reverses: true)
    }

    /// A slow diagonal drift. Negative seconds start from the other corner.
    private func wander(_ layer: CALayer, _ seconds: Double) {
        let at = layer.position, side: CGFloat = seconds < 0 ? -1 : 1
        animate(layer, "position.x", at.x - 140 * side, at.x + 140 * side, abs(seconds), reverses: true)
        animate(layer, "position.y", at.y - 60 * side, at.y + 60 * side, abs(seconds) * 1.3, reverses: true)
    }

    /// Small, and well clear of the mountain, with a thin veil of cloud passing in front of it.
    private func moon(_ phase: Double) {
        let lit = (1 - cos(phase * 2 * .pi)) / 2, r = 33.0, at = CGPoint(x: 1120, y: 130)
        func around(_ reach: Double) -> CGRect { CGRect(x: at.x - reach, y: at.y - reach, width: reach * 2, height: reach * 2) }
        glow("#c3d2f0", 0.2 * lit, around(330))
        glow("#e6ecfa", 0.34 * lit, around(110))
        let layer = CALayer()
        layer.frame = around(r)
        layer.contents = Pictures.moon(phase)
        layer.minificationFilter = .trilinear
        layer.setAffineTransform(CGAffineTransform(rotationAngle: -0.35)) // how it leans when it's up in the south
        scene.addSublayer(layer)
        // Cloud only shows where the moon lights it.
        let veil = CALayer(), bank = CALayer(), light = CAGradientLayer()
        veil.frame = around(210)
        bank.frame = CGRect(x: -900, y: -40, width: 2300, height: 460)
        bank.contents = art("cloud2") { Pictures.cloud("cloud2") }
        light.type = .radial
        light.colors = [0.42 * lit, 0.2 * lit, 0].map { CGColor(gray: 0, alpha: $0) }
        light.locations = [0, 0.35, 1]
        (light.startPoint, light.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
        light.frame = veil.bounds
        veil.mask = light
        veil.addSublayer(bank)
        scene.addSublayer(veil)
        animate(bank, "position.x", -500, 900, 260, reverses: true)
        animate(layer, "position.y", at.y + 1.5, at.y - 1.5, 90, reverses: true)
    }

    private func clouds(_ banks: [(frame: CGRect, thick: CGFloat)], dark: Bool) {
        for (n, bank) in banks.enumerated() {
            let x = bank.frame.midX
            animate(glow(dark ? "#465263" : "#78869a", bank.thick, bank.frame), "position.x", x - 60, x + 60, 60 + Double(n) * 20, reverses: true)
        }
    }

    /// Three bolts, each lighting up for a moment at its own pace. Unlit in between, and whenever motion is off.
    private func lightning() {
        for (x, seconds, turn) in [(1160.0, 13.0, 1.0), (330, 19, -1), (1300, 29, 0.8)] {
            let path = CGMutablePath()
            path.addLines(between: [(0, 0), (-22, 92), (8, 102), (-36, 200), (-2, 206), (-64, 336)].map { CGPoint(x: x + $0.0 * turn, y: $0.1) })
            path.move(to: CGPoint(x: x + 8 * turn, y: 102))
            path.addLines(between: [(8, 102), (54, 164), (40, 208)].map { CGPoint(x: x + $0.0 * turn, y: $0.1) })
            let bolt = CAShapeLayer()
            bolt.path = path
            bolt.fillColor = nil
            bolt.strokeColor = cgColor("#f3f7ff")
            bolt.lineWidth = 2
            bolt.lineJoin = .round
            bolt.shadowColor = cgColor("#cfe0ff")
            bolt.shadowRadius = 14
            bolt.shadowOpacity = 1
            bolt.shadowOffset = .zero
            bolt.contentsScale = sharpness
            bolt.opacity = 0
            scene.addSublayer(bolt)
            let flash = CAKeyframeAnimation(keyPath: "opacity")
            flash.values = [0, 0, 0.9, 0.25, 0.7, 0, 0]
            flash.keyTimes = [0, 0.93, 0.935, 0.945, 0.952, 0.975, 1]
            flash.duration = seconds
            flash.repeatCount = .infinity
            flash.isRemovedOnCompletion = false
            bolt.add(flash, forKey: "flash")
        }
    }

    /// Two sheets of drops, near and far, each falling its own height over and over.
    private func rain(_ amount: Double) {
        let tall = Pictures.rainTall, lean = Pictures.rainLean
        for (sheet, seconds) in [(art("far rain", Pictures.farRain), 2.3), (art("near rain", Pictures.nearRain), 1.7)] {
            let falling = CALayer()
            falling.opacity = Float(min(1, amount * 2))
            falling.name = "rain"
            falling.position.x = -lean // so the slant never leaves a dry corner
            for n in [0.0, 1] {
                let layer = CALayer()
                layer.frame = CGRect(x: n * lean, y: -n * tall, width: tall, height: tall)
                layer.contents = sheet
                falling.addSublayer(layer)
            }
            scene.addSublayer(falling)
            let fall = CABasicAnimation(keyPath: "position")
            fall.fromValue = falling.position
            fall.toValue = CGPoint(x: -2 * lean, y: tall)
            fall.duration = seconds
            fall.repeatCount = .infinity
            fall.isRemovedOnCompletion = false
            falling.add(fall, forKey: "fall")
        }
    }

    private func aurora() {
        for (frame, seconds, reach) in [(CGRect(x: -160, y: -60, width: 1760, height: 640), 52.0, 90.0), (CGRect(x: -260, y: -110, width: 2000, height: 620), 71, -120)] {
            let layer = CALayer()
            layer.frame = frame
            layer.contents = Pictures.aurora
            layer.opacity = 0.7
            scene.addSublayer(layer)
            animate(layer, "position.x", frame.midX - reach, frame.midX + reach, seconds, reverses: true)
            animate(layer, "opacity", 0.35, 0.85, seconds / 5, reverses: true)
        }
    }

    private func starfield(count: Int, in side: CGFloat, centeredAt center: CGPoint) -> CALayer {
        var random = SplitMix(state: 7)
        let sheet = CALayer()
        sheet.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        sheet.position = center
        for opacity: Float in [0.35, 0.6, 0.9] {
            let path = CGMutablePath()
            for _ in 0..<count / 3 {
                let r = CGFloat.random(in: 0.4...1.3, using: &random)
                path.addEllipse(in: CGRect(x: .random(in: 0...side, using: &random), y: .random(in: 0...side, using: &random), width: r * 2, height: r * 2))
            }
            let layer = CAShapeLayer()
            layer.frame = sheet.bounds
            layer.path = path
            layer.fillColor = cgColor("#e6eefb")
            layer.opacity = opacity
            layer.contentsScale = sharpness
            sheet.addSublayer(layer)
        }
        scene.addSublayer(sheet)
        return sheet
    }

    private func drawnRidge(_ seed: Double, _ base: Double, _ amp: Double, _ color: String) -> CALayer {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 900))
        for x in stride(from: 0.0, through: 2880, by: 6) { path.addLine(to: CGPoint(x: x, y: base - amp * ridgeHeight(x / 1440, seed: seed))) }
        path.addLine(to: CGPoint(x: 2880, y: 900))
        path.closeSubpath()
        let layer = CAShapeLayer()
        layer.anchorPoint = .zero
        layer.path = path
        layer.fillColor = cgColor(color)
        layer.contentsScale = sharpness
        scene.addSublayer(layer)
        return layer
    }

    /// Shells climb from behind the peak, open, and fall slowly as they burn out.
    private func fireworks() {
        let sky = CALayer()
        sky.frame = world.bounds
        scene.addSublayer(sky)
        launch(in: sky)
    }
    /// One after another, for as long as this sky is up.
    private func launch(in sky: CALayer) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 0.6...1.9)) { [weak self, weak sky] in
            guard let self, let sky else { return }
            if !self.paused { self.firework(in: sky) }
            self.launch(in: sky)
        }
    }
    private func firework(in sky: CALayer) {
        let color = cgColor(["#ffd38a", "#ff8f7a", "#9cc8ff", "#c9f2d0", "#ffe9c4"].randomElement()!), climb = 1.1, life = Double.random(in: 1.9...2.5)
        let top = CGPoint(x: .random(in: 260...1180), y: .random(in: 70...230)), size = CGFloat.random(in: 260...400)
        let whole = CALayer(), start = whole.convertTime(CACurrentMediaTime(), from: nil)
        sky.addSublayer(whole)
        func run(_ layer: CALayer, _ begin: Double, _ seconds: Double, _ moves: [(key: String, values: [Any])]) {
            let all = CAAnimationGroup()
            all.animations = moves.map { key, values -> CAAnimation in
                let move = CAKeyframeAnimation(keyPath: key)
                move.values = values
                return move
            }
            all.duration = seconds
            all.beginTime = begin
            layer.opacity = 0
            whole.addSublayer(layer)
            layer.add(all, forKey: "fly")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { whole.removeFromSuperlayer() }
        func spark(_ long: CGFloat, _ thick: CGFloat) -> CALayer {
            let one = CALayer()
            one.bounds = CGRect(x: 0, y: 0, width: long, height: thick)
            one.cornerRadius = thick / 2
            one.backgroundColor = color
            return one
        }
        let shell = spark(3, 12), side = CGFloat.random(in: -50...50)
        let rise = (0...12).map { step -> NSValue in
            let left = 1 - CGFloat(step) / 12
            return NSValue(point: CGPoint(x: top.x + side * left, y: top.y + 460 * left * left))
        }
        run(shell, start, climb, [("position", rise), ("opacity", [0.8, 0.9, 0.2])])
        let light = CAGradientLayer()
        light.type = .radial
        light.colors = [color, color.copy(alpha: 0)!]
        (light.startPoint, light.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
        light.frame = CGRect(x: top.x - 260, y: top.y - 260, width: 520, height: 520)
        run(light, start + climb, 0.9, [("opacity", [0.55, 0.2, 0.05, 0.0])])
        for _ in 0..<90 {
            // Thrown every way in the round, slowed by the air and pulled down.
            let turn = CGFloat.random(in: 0...(2 * .pi)), away = size * sqrt(1 - pow(.random(in: 0...1), 2)) * .random(in: 0.92...1.04)
            let one = spark(8, 2.2)
            one.transform = CATransform3DMakeRotation(turn, 0, 0, 1)
            let path = (0...14).map { step -> NSValue in
                let t = life * Double(step) / 14, out = away * (1 - exp(-1.9 * t)) / 1.9
                return NSValue(point: CGPoint(x: top.x + cos(turn) * out, y: top.y + sin(turn) * out + 16 * t * t))
            }
            run(one, start + climb, life * .random(in: 0.8...1), [("position", path), ("opacity", [1.0, 1.0, 0.9, 0.65, Double.random(in: 0.2...0.7), 0.0]), ("transform.scale", [1.0, 0.9, 0.5])])
        }
        CATransaction.commit()
    }

    private func snow(_ amount: Double) {
        let wind = shown?.wind ?? 0
        let depths = [(500.0, 1.9, 34.0, 0.5), (180, 3.4, 52, 0.7), (44, 5.5, 80, 0.85)].map { (many: Double, size: Double, speed: Double, alpha: Double) -> Flurry.Depth in
            let drift = 5 - wind * (100 + speed * 2) // the wind takes it sideways, the way rain slants
            return Flurry.Depth(count: Int(many * amount), size: Float(size * 1.5), speed: Float(speed), alpha: Float(alpha), drift: Float(drift), sway: 14)
        }
        if let flakes = Flurry([Pictures.flake], depths) { scene.addSublayer(flakes) }
    }

    private func animate(_ layer: CALayer, _ key: String, _ from: CGFloat, _ to: CGFloat, _ seconds: Double, reverses: Bool) {
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = from
        move.toValue = to
        move.duration = seconds
        move.autoreverses = reverses
        move.repeatCount = .infinity
        move.isRemovedOnCompletion = false
        if reverses { move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut) }
        // Slow motion looks the same at 30 frames a second and costs less battery.
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        layer.add(move, forKey: key)
    }

    // MARK: Clock

    private func addClock(_ face: ClockFace?) {
        guard let face else { return }
        let font = face.nsFont, high = face.height - face.size * 0.36 - (face.date ? 58 : 0), down = max(open - high, 0) // the top of what's written, and how far it has to move
        let hours = text("", font: font, color: cgColor(face.color, face.opacity),
                         frame: CGRect(x: -300, y: face.height - face.size * 0.62 + down, width: 2040, height: face.size * 1.3))
        scene.addSublayer(hours)
        clock = hours
        if face.date {
            let day = text("", font: .systemFont(ofSize: 22, weight: .medium), color: cgColor(face.color, face.opacity),
                           frame: CGRect(x: 0, y: high + down, width: 1440, height: 30))
            scene.addSublayer(day)
            date = day
        }
    }

    func setClock(_ time: String, _ day: String) {
        for (layer, words) in [(clock, time), (date, day)] {
            guard let layer, let font = layer.font as? NSFont, (layer.string as? NSAttributedString)?.string != words else { continue }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.string = NSAttributedString(string: words, attributes: [
                .font: font, .foregroundColor: layer.foregroundColor.flatMap(NSColor.init(cgColor:)) ?? .white, .kern: font.pointSize > 60 ? -font.pointSize * 0.03 : 0,
            ])
            CATransaction.commit()
        }
    }

    private func text(_ words: String, font: NSFont, color: CGColor, frame: CGRect) -> CATextLayer {
        let layer = CATextLayer()
        layer.string = words
        layer.font = font
        layer.fontSize = font.pointSize
        layer.foregroundColor = color
        layer.alignmentMode = .center
        layer.contentsScale = min(sharpness, 4)
        layer.frame = frame
        return layer
    }

    // MARK: Ridge

    func setRidge(_ next: RidgeLine?) {
        guard next != line else { return }
        line = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        ridge.sublayers?.forEach { $0.removeFromSuperlayer() }
        camp.show(next, sky: shown?.focus == true ? .night : shown?.sky ?? .night, rain: (shown?.rain ?? 0) > 0, snow: (shown?.snow ?? 0) > 0)
        guard let next else { return }
        func edge(to end: Double, _ color: CGColor, _ width: CGFloat) -> CAShapeLayer {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: ridgeY(0)))
            for x in stride(from: 8.0, to: end, by: 8) { path.addLine(to: CGPoint(x: x, y: ridgeY(x))) }
            path.addLine(to: CGPoint(x: end, y: ridgeY(end)))
            let layer = CAShapeLayer()
            layer.path = path
            layer.fillColor = nil
            layer.strokeColor = color
            layer.lineWidth = width
            layer.lineJoin = .round
            layer.lineCap = .round
            layer.contentsScale = sharpness
            ridge.addSublayer(layer)
            return layer
        }
        func dot(_ x: Double, _ radius: CGFloat, _ color: CGColor) {
            let layer = CALayer()
            layer.frame = CGRect(x: x - radius, y: ridgeY(x) - radius, width: radius * 2, height: radius * 2)
            layer.cornerRadius = radius
            layer.backgroundColor = color
            ridge.addSublayer(layer)
        }
        let reach = next.climber ? Self.tent : Self.size.width // the climber's day ends at the tent
        let here = next.climber ? camp.walked : min(max(next.done, 0), 1) * reach // the footprints end where the climber stands
        if next.trail { _ = edge(to: Self.size.width, CGColor(gray: 1, alpha: next.climber ? 0.16 : 0.26), next.climber ? 1 : 1.5) }
        for mark in next.marks {
            let x = mark.at * reach, y = ridgeY(x), top = y - 78
            let stem = CALayer()
            stem.frame = CGRect(x: x - 0.5, y: top, width: 1, height: 78)
            stem.backgroundColor = CGColor(gray: 1, alpha: 0.4)
            ridge.addSublayer(stem)
            dot(x, 3, .white)
            label(mark.title, mark.time, x: x, above: top)
        }
        if here > 1, next.trail {
            let lit = edge(to: here, cgColor(next.color, next.climber && !next.solid ? 0.8 : 1), 2)
            if next.climber, !next.solid {
                lit.lineDashPattern = [0.1, 7] // footprints
            } else {
                lit.shadowColor = cgColor(next.glow)
                lit.shadowOpacity = 1
                lit.shadowRadius = 7
                lit.shadowOffset = .zero
            }
        }
        if let flag = next.flag {
            let top = ridgeY(summit) - 34
            draw([(0, 34), (0, 0)], at: CGPoint(x: summit, y: top), stroke: .white, width: 1.6)
            fly(at: CGPoint(x: summit - 1, y: top), next.wind)
            if !next.marks.contains(where: { abs($0.at * reach - summit) < 150 }) { label(flag, "Goal reached", x: summit, above: top - 4) }
        }
        guard next.climber else {
            dot(here, 16, cgColor(next.glow, 0.3))
            dot(here, 6, .white)
            return
        }
    }

    /// The flag hangs in still air, and stands out straight and beats faster the harder it blows.
    private func fly(at: CGPoint, _ wind: Double) {
        let cloth = CAShapeLayer(), droop = 1.15 * (1 - min(wind * 2.6, 1)), steps = 24
        func shape(_ time: Double) -> CGPath {
            var top = [CGPoint](), low = [CGPoint](), x = at.x, y = at.y
            for i in 0...10 {
                let s = Double(i) / 10
                top.append(CGPoint(x: x, y: y))
                low.append(CGPoint(x: x + sin(droop) * 3 * (1 - s), y: y + 13 * (1 - s * 0.55)))
                let turn = droop + (0.12 + 0.5 * min(wind * 1.6, 1)) * s * sin(2 * .pi * (time - s * 0.9))
                x -= cos(turn) * 2.3 // to the left, like everything else in the wind
                y += sin(turn) * 2.3
            }
            let path = CGMutablePath()
            path.addLines(between: top + low.reversed())
            path.closeSubpath()
            return path
        }
        cloth.path = shape(0)
        cloth.fillColor = cgColor("#ff6e5c")
        cloth.contentsScale = sharpness
        ridge.addSublayer(cloth)
        guard !paused else { return }
        let beat = CAKeyframeAnimation(keyPath: "path")
        beat.values = (0...steps).map { shape(Double($0) / Double(steps)) }
        beat.duration = 3.2 - 2.5 * min(wind * 1.4, 1)
        beat.repeatCount = .infinity
        cloth.add(beat, forKey: "beat")
    }

    /// Where the tent is: near the right edge, or higher up on a peak that falls away behind the widgets.
    static var tent: Double { stride(from: 1300.0, to: 900, by: -8).first { ridgeY($0 + 16) < 570 } ?? 1300 }

    private func label(_ title: String, _ detail: String, x: Double, above top: Double) {
        for (words, weight, color, down) in [(title, NSFont.Weight.semibold, cgColor("#ffffff"), 44.0), (detail, .regular, cgColor("#d3dae4"), 24)] {
            let label = text(words, font: .monospacedDigitSystemFont(ofSize: 13, weight: weight), color: color,
                             frame: CGRect(x: min(max(x - 80, 8), 1272), y: top - down, width: 160, height: 18))
            label.truncationMode = .end
            label.shadowOpacity = 0.6
            label.shadowRadius = 4
            label.shadowOffset = .zero
            ridge.addSublayer(label)
        }
    }

    /// Lines or a filled shape on the ridge, from points measured from `at`.
    private func draw(_ points: [(Double, Double)], at: CGPoint, stroke: CGColor? = nil, fill: CGColor? = nil, width: CGFloat = 0) {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: at.x + $0.0, y: at.y + $0.1) })
        if fill != nil { path.closeSubpath() }
        let layer = CAShapeLayer()
        layer.path = path
        layer.strokeColor = stroke
        layer.fillColor = fill
        layer.lineWidth = width
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.contentsScale = sharpness
        ridge.addSublayer(layer)
    }

    // MARK: Close up

    private var near: CloseUp?
    var isNear: Bool { near != nil }

    /// A click up close, in the window's own points. False when nothing there answers.
    func poke(_ point: CGPoint) -> Bool { near?.poke(root.convert(point, to: world)) ?? false }
    /// Someone wrote to you.
    func hear() { near?.hear() }
    func drop(by visitor: String) { near?.visit(visitor) }
    /// Enough to send everyone into the tent.
    private var storm: Bool { shown.map { $0.storm || ($0.rain > 0 || $0.snow > 0) && (line?.wind ?? 0) >= 0.6 } ?? false }

    /// Flies in to the tent, or back out.
    func zoom(_ on: Bool, moving: Bool = false, flying: Bool = false) {
        guard on != isNear, shown?.wall == .mountain, let shown else { return }
        let spot = CGPoint(x: Self.tent + 30, y: ridgeY(Self.tent + 16) - 7)
        // The spot stays under the pointer while everything around it grows.
        let far = CATransform3DIdentity, close = CATransform3DTranslate(CATransform3DMakeScale(7, 7, 1), (720 - spot.x) * 0.86, (450 - spot.y) * 0.86 * -1, 0)
        let fly = CABasicAnimation(keyPath: "sublayerTransform"), fade = CABasicAnimation(keyPath: "opacity")
        fly.fromValue = on ? far : close
        fly.toValue = on ? close : far
        fly.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fly.duration = on ? 1.1 : 0.9
        fade.fromValue = on ? 0 : 1
        fade.toValue = on ? 1 : 0
        fade.duration = 0.5
        fade.beginTime = CACurrentMediaTime() + (on ? 0.55 : 0)
        fade.fillMode = .both
        fade.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if on {
            let next = CloseUp(sky: shown.focus ? .night : shown.sky, air: .init(rain: shown.rain > 0, snow: shown.snow > 0, wind: line?.wind ?? 0, cold: line?.cold ?? false), lit: line?.lamp ?? true, home: (line?.done ?? 0) >= 1, flag: line?.flag != nil, still: !moving, wind: line?.wind ?? 0, storm: storm)
            near = next
            next.layer.add(fade, forKey: "fade")
            world.superlayer?.insertSublayer(next.layer, above: world)
            next.layer.bounds = world.bounds
            next.layer.position = world.position
            next.layer.setAffineTransform(world.affineTransform())
        } else if let last = near {
            near = nil
            CATransaction.setCompletionBlock { last.layer.removeFromSuperlayer() }
            last.layer.add(fade, forKey: "fade")
        }
        if flying { world.add(fly, forKey: "fly") }
        CATransaction.commit()
    }

    // MARK: Stillness

    /// Nothing is drawn while the desktop can't be seen, so the climber's pictures can go. They're back in a blink.
    func setAway(_ on: Bool) { camp.away = on }

    /// Freezes the scenery where it is, then carries on from there. The clock and ridge still change.
    func setPaused(_ next: Bool) {
        guard next != paused else { return }
        paused = next
        if paused {
            freeze(scene)
            camp.still = true
        } else {
            let pausedAt = scene.timeOffset
            scene.speed = 1
            scene.timeOffset = 0
            scene.beginTime = 0
            scene.beginTime = scene.convertTime(CACurrentMediaTime(), from: nil) - pausedAt
            camp.still = false
            rest(scene, false)
        }
    }

    /// Drops hanging in the air look broken, so a scene that isn't moving has none.
    private func rest(_ layer: CALayer, _ on: Bool) { layer.sublayers?.filter { $0.name == "rain" }.forEach { $0.isHidden = on }; layer.sublayers?.forEach { ($0 as? Live)?.resting = on } }

    private func freeze(_ layer: CALayer) {
        defer { rest(layer, true) }
        let time = layer.convertTime(CACurrentMediaTime(), from: nil)
        layer.speed = 0
        layer.timeOffset = time
    }

    /// One still picture, without the things that only exist while moving.
    static func still(_ scenery: Scenery, size: CGSize, prepare: (Stage) -> Void = { _ in }) -> CGImage? {
        let stage = Stage(live: false)
        stage.fill(size, scale: 1)
        stage.show(scenery, fade: false)
        prepare(stage)
        stage.root.layoutIfNeeded()
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        stage.root.render(in: context)
        return context.makeImage()
    }
}

/// The same stars every time, on every screen.
private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

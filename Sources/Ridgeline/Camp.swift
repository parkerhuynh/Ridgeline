import AppKit
import RidgelineCore

/// The climber, the rocks on the ridge and the tent. The pictures are cut from sheets: the small one holds every move, the close-up ones hold one each.
final class Camp {
    /// What the weather does to the climber.
    enum Air {
        case calm, windy, cold, rain, snow
        init(rain: Bool, snow: Bool, wind: Double, cold: Bool) { self = snow ? .snow : rain ? .rain : wind >= 0.45 ? .windy : cold ? .cold : .calm }
        /// The hood goes up in the wet, and snow settles on it, so those two have pictures of their own.
        var wear: String { self == .rain ? "-rain" : self == .snow ? "-snow" : "" }
        var step: Clip { self == .calm || self == .cold ? .walk : .storm }
        var stop: Clip { step == .walk ? .halt : .brake }
        /// What the climber does while standing about.
        var wait: Clip { self == .calm ? .stand : self == .windy || self == .rain ? .brace : .shiver }
        /// The moves in the small sheet, in order.
        var sheet: [Clip] { wear.isEmpty ? [.walk, .halt, .stand, .sit, .rest, .drink, .flag, .crawl, .storm, .brake, .brace, .shiver] : [.storm, .brake, self.wait, .crawl] }
    }

    /// Every move but walking and crawling starts and ends standing still, or sitting on a rock. So one runs into the next.
    enum Clip: Int, CaseIterable {
        case walk, halt, stand, sit, rest, drink, wave, flag, star, crawl, storm, brake, brace, shiver
        var frames: Int { [60, 24, 60, 40, 60, 90, 56, 60, 54, 36, 42, 24, 72, 72][rawValue] }
        var seconds: Double { [1.7, 0.95, 5.5, 1.7, 5.5, 5.6, 2.24, 3, 3.2, 1.6, 1.8, 0.95, 4.8, 4.8][rawValue] }
        /// The slow moves have every other picture in the small sheet.
        var skip: Int { [.stand, .rest, .drink, .flag, .brace, .shiver].contains(self) ? 2 : 1 }
        /// How far one round goes, in meters.
        var stride: Double { self == .storm ? 0.8 : 1 }
        /// Where the headlamp is, in meters from the climber's feet.
        var lamp: CGPoint { [.walk: CGPoint(x: 0.32, y: 1.54), .rest: .init(x: -0.12, y: 1.23), .drink: .init(x: -0.12, y: 1.23), .storm: .init(x: 0.45, y: 1.41), .crawl: .init(x: 0.63, y: 0.64), .brace: .init(x: 0.42, y: 1.45), .shiver: .init(x: 0.3, y: 1.54), .flag: .init(x: 0.24, y: 1.65)][self] ?? CGPoint(x: 0.21, y: 1.64) }

        static let area = CGRect(x: -0.95, y: -0.12, width: 2, height: 2.3) // of one picture, in meters around the feet
        /// Which part of the sheet is this picture: 30 across in the small sheet, 8 in the close-up ones.
        func shot(_ frame: Int, in sheet: [Clip]? = nil) -> CGRect {
            let across = sheet == nil ? 8 : 30, skip = sheet == nil ? 1 : skip, all = sheet ?? [self]
            func count(_ clip: Clip) -> Int { clip.frames / (sheet == nil ? 1 : clip.skip) }
            let place = min(frame / skip, count(self) - 1) + all.prefix { $0 != self }.map(count).reduce(0, +)
            let down = (all.map(count).reduce(0, +) + across - 1) / across
            return CGRect(x: Double(place % across) / Double(across), y: Double(place / across) / Double(down), width: 1 / Double(across), height: 1 / Double(down))
        }
        var move: Move { Move(clip: self, frames: Array(0..<frames), seconds: seconds) }
    }

    /// One clip, or part of it, and how far the climber gets meanwhile.
    struct Move {
        let clip: Clip
        var frames: [Int], seconds: Double, times = 1.0, travel = 0.0 // meters
        var easing = false
        var length: Double { seconds * times }
        func times(_ n: Double) -> Move { var next = self; next.times = n; return next }
        var backward: Move { var next = self; next.frames.reverse(); return next }

        /// Turns to you, lifts an arm, waves three times and turns back.
        static let wave: Move = {
            let raise = Array(0..<32), wave = Array(32..<56)
            return Move(clip: .wave, frames: raise + wave + wave + wave + raise.reversed(), seconds: 5.4)
        }()
        /// Sets off, walks and stops with both feet on the ground. `distance` is in meters.
        static func walk(_ air: Air, _ distance: Double) -> [Move] {
            let last = air.step == .walk ? 0.27 : 0.21, first = 0.09, way = max(distance - last - first, 0.1), rounds = max((way / air.step.stride).rounded(), 1)
            var go = air.stop.move.backward, step = air.step.move.times(rounds), stop = air.stop.move
            (go.travel, step.travel, stop.travel, stop.easing, go.easing) = (first, way, last, true, true)
            return [go, step, stop]
        }
        /// How far along this move is, for the feet to stay where they are while it stops.
        func part(_ t: Double) -> Double { easing ? { $0 * $0 * (3 - 2 * $0) }(min(t / 0.7, 1)) : t }
    }

    let layer = CALayer()
    private let fire = Campfire(wide: 17, small: true), tent = CALayer(), glow = CALayer(), halo = CAGradientLayer(), body = CALayer(), lamp = CAGradientLayer(), stones = CALayer()
    private var dog: Beast?, dogLook = "", outfit = Wear()
    private var x: Double?, line: RidgeLine?, sky: Sky?, air = Air.calm, wanted = Air.calm, seated = false, busy: DispatchWorkItem?, drinks = Date()
    private var rocks: [Double] = [] // where the climber's feet are when sitting on one
    private static let meter = 16.26 // points on the picture
    var still = false { didSet { if still != oldValue { idle(); fire.burn(!still) } } }
    var walked: Double { x ?? 0 }
    var climber: CGRect? { body.isHidden || x == nil ? nil : body.frame.insetBy(dx: 5, dy: 3) }
    static var tentFrame: CGRect { CGRect(x: Stage.tent - 16, y: ridgeY(Stage.tent + 16) - 38, width: 98, height: 57) }
    /// Of the rock's picture, in meters from the feet of whoever sits on it.
    static let rock = CGRect(x: -0.9, y: -0.3, width: 1, height: 0.8)

    private let live: Bool
    var sharpness = 2.0

    init(live: Bool = true) {
        self.live = live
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
        [halo, tent, glow, fire.layer, stones, body, lamp].forEach(layer.addSublayer)
        layer.isHidden = true
    }

    func feed(flare: Bool) { fire.feed(flare: flare) }

    /// Puts the tent and the rocks on the mountain's edge. The climber finds the new spot the next time they're shown.
    func settle() {
        tent.frame = Self.tentFrame
        glow.frame = tent.frame
        halo.frame = tent.frame.insetBy(dx: -36, dy: -20)
        fire.layer.position = CGPoint(x: Stage.tent + 6, y: ridgeY(Stage.tent + 6) + 9)
        // About every 80 points, on the flattest ground nearby.
        rocks = stride(from: 50.0, to: Stage.tent - 60, by: 80).map { near in
            stride(from: near - 24, through: near + 24, by: 4).min { abs(y($0) - y($0 - 8)) < abs(y($1) - y($1 - 8)) }!
        }
        stones.sublayers?.forEach { $0.removeFromSuperlayer() }
        let rock = sky.flatMap { Pictures.sprite("rock", $0) }
        for at in rocks {
            let stone = CALayer(), area = Self.rock
            stone.frame = CGRect(x: at + area.minX * Self.meter, y: y(at) - area.maxY * Self.meter, width: area.width * Self.meter, height: area.height * Self.meter)
            stone.contents = rock
            stones.addSublayer(stone)
        }
        line = nil
        x = nil
        seated = false
        dogLook = "" // it finds its new place too
    }

    private var onRock: Bool { rocks.contains { abs($0 - (x ?? -99)) < 0.5 } }

    private func art(_ name: String, _ sky: Sky, scale: Double = 1, _ make: (() -> CGImage?)? = nil) -> Any? {
        let make = make ?? { Pictures.sprite(name, sky, scale: scale) }
        return live ? Pictures.art("\(name) \(sky) \(scale)", make) : make()
    }
    /// Every picture of the climber is 144 across in the file, and about a third of that on a laptop's screen.
    private func dress() {
        guard let sky, !away else { return }
        let shown = body.bounds.width * sharpness * 1.25, scale = min((shown / 2).rounded(.up) * 2 / 144, 1), name = "climber" + air.wear, outfit = outfit
        body.contents = art("\(name) \(outfit)", sky, scale: scale) { Pictures.climber(name, sky, outfit, scale: scale) }
    }
    /// Lets go of the climber's pictures while nobody can see them.
    var away = false { didSet { if away != oldValue { away ? body.contents = nil : dress() } } }

    func show(_ next: RidgeLine?, sky newSky: Sky, rain: Bool, snow: Bool, over seconds: Double = 0) {
        guard let next, next.climber else { layer.isHidden = true; line = nil; x = nil; return }
        layer.isHidden = false
        wanted = Air(rain: rain, snow: snow, wind: next.wind, cold: next.cold)
        if sky != newSky {
            sky = newSky
            let pictures = Dictionary(uniqueKeysWithValues: ["tent_dark", "pit", "tent_lit", "rock"].map { ($0, Pictures.sprite($0, newSky)) }) // small, so they can stay as they are and blend
            for (part, name) in [(tent, "tent_dark"), (fire.pit, "pit"), (glow, "tent_lit")] + (stones.sublayers ?? []).map({ ($0, "rock") }) {
                let blend = CABasicAnimation(keyPath: "contents")
                blend.fromValue = part.contents
                part.contents = pictures[name] ?? nil
                blend.toValue = part.contents
                blend.duration = seconds
                if seconds > 0, blend.fromValue != nil { part.add(blend, forKey: "light") } else { part.removeAnimation(forKey: "light") }
            }
            dress()
        }
        if outfit != .now { outfit = .now; dress() }
        matchDog(newSky)
        glow.isHidden = !next.lamp
        halo.isHidden = !next.lamp
        lamp.isHidden = !next.lamp
        let before = line, target = max(14, min(max(next.done, 0), 1) * Stage.tent)
        line = next
        guard let at = x, before != nil, abs(target - at) < 200, !still else { // just opened, or a new day
            x = rocks.first { abs($0 - target) < 16 } ?? target
            return idle(fresh: true)
        }
        guard busy == nil else { return }
        if next.done >= 1, before!.done < 1 { return goHome() }
        if next.flag != nil, before!.flag == nil, air.wear.isEmpty { return run(standing + [Clip.flag.move.times(2)]) }
        // Real steps, now and then, look better than sliding along a hair at a time. A rock on the way is a place to sit.
        let rock = rocks.first { $0 > at + 14 && $0 <= target + 4 }, whole = air.step.stride * Self.meter, spare = 0.36 * Self.meter
        if rock != nil || target - at >= whole + spare { return walk(to: rock ?? at + spare + whole * ((target - at - spare) / whole).rounded(.down)) }
        if target < at - 24 { x = rocks.first { abs($0 - target) < 16 } ?? target; return idle(fresh: true) }
        if wanted != air { return idle() }
        if seated, Date().timeIntervalSince(drinks) > 240 { drinks = Date(); run([Clip.drink.move]) }
    }

    // The dog trots behind the climber, sits down when they stop, and sleeps by the fire once they're in the tent.
    private var dogSpot: Double { (line?.done ?? 0) >= 1 ? Stage.tent - 22 : max((x ?? 0) - 27, 4) }
    private func matchDog(_ sky: Sky) {
        let look = Prefs.on("dog") ? "\(sky) \(Prefs.text("dogBreed")) \(Prefs.text("dogCoat"))" : "none"
        guard look != dogLook else { return }
        dogLook = look
        dog?.layer.removeFromSuperlayer()
        let size = CGSize(width: 240 * Self.meter / 160, height: 180 * Self.meter / 160)
        dog = Prefs.on("dog") ? Beast(Dog.sheet(sky, small: true), across: 12, size: size, feet: CGPoint(x: size.width / 2, y: size.height * 0.85)) { [weak self] in self?.y($0) ?? 0 } : nil
        dog.map { layer.insertSublayer($0.layer, below: body) }
        dog?.put(dogSpot)
        dogRests()
    }
    private func dogRests() { dog?.facing = 1; dog?.play((line?.done ?? 0) >= 1 ? Dog.lie : seated || onRock ? Dog.sit : Dog.stand, still: still) }
    private func dogFollows() {
        guard let dog, !still else { dog?.put(dogSpot); return dogRests() }
        let small = Self.meter / 160
        // As fast as the climber, or a run when it has fallen behind.
        dog.go(dogSpot, Beast.Act(first: Dog.walk.first, count: Dog.walk.count, stride: Dog.walk.stride * small), speed: air.step.stride * Self.meter / air.step.seconds) { [weak self] in self?.dogRests() }
    }

    private func y(_ x: Double) -> Double { (ridgeY(x - 4) + ridgeY(x) + ridgeY(x + 4)) / 3 }
    private func lit(_ clip: Clip, at x: Double) -> CGPoint { CGPoint(x: x + clip.lamp.x * Self.meter, y: y(x) - clip.lamp.y * Self.meter) }

    /// Stands or sits like the last picture of a move, and plays it from there. Returns where that leaves the climber.
    @discardableResult private func play(_ move: Move, from: Double, looping: Bool = false) -> Double {
        let to = from + move.travel * Self.meter, sheet = air.sheet, down = move.clip == .sit ? (move.frames.last == 0 ? (Clip.rest, Clip.stand) : (.stand, .rest)) : (move.clip, move.clip)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        body.contentsRect = move.clip.shot(move.frames.last!, in: sheet)
        body.position = CGPoint(x: to, y: y(to))
        lamp.position = lit(down.1, at: to)
        for part in [body, lamp as CALayer] { part.removeAnimation(forKey: "go") }
        guard !still else { return to }
        let film = CAKeyframeAnimation(keyPath: "contentsRect")
        film.values = stride(from: 0, to: move.frames.count, by: move.clip.skip).map { NSValue(rect: move.clip.shot(move.frames[$0], in: sheet)) }
        film.calculationMode = .discrete
        film.duration = move.seconds
        film.repeatCount = looping ? .infinity : Float(move.times)
        body.add(film, forKey: "film")
        guard move.travel != 0 || down.0 != down.1 else { return to }
        let steps = (0...max(Int(abs(to - from)), 8)).map { Double($0) / Double(max(Int(abs(to - from)), 8)) }
        for (part, places) in [(body, steps.map { t in let x = from + (to - from) * move.part(t); return CGPoint(x: x, y: self.y(x)) }), (lamp as CALayer, steps.map { t -> CGPoint in
            let x = from + (to - from) * move.part(t), a = lit(down.0, at: x), b = lit(down.1, at: x), s = t * t * (3 - 2 * t)
            return CGPoint(x: a.x + (b.x - a.x) * s, y: a.y + (b.y - a.y) * s)
        })] {
            let go = CAKeyframeAnimation(keyPath: "position")
            go.values = places.map { NSValue(point: $0) }
            go.duration = move.length
            part.add(go, forKey: "go")
        }
        return to
    }

    /// One move after the other, and then back to waiting.
    private func run(_ moves: [Move], from: Double? = nil, then: (() -> Void)? = nil) {
        guard !still, let at = from ?? x, let move = moves.first else { return then == nil ? idle() : then!() }
        let to = play(move, from: at)
        if move.clip == .sit { seated = move.frames.last != 0 }
        after(move.length) { [weak self] in self?.run(Array(moves.dropFirst()), from: to, then: then) }
    }

    /// Up from the rock, if that's where the climber is.
    private var standing: [Move] { seated ? [Clip.sit.move.backward] : [] }

    /// Sits down on a rock, or stands and lets the weather decide how. `fresh` is for someone who has just turned up here.
    private func idle(fresh: Bool = false) {
        busy?.cancel()
        busy = nil
        guard let x else { return }
        for part in [body, lamp as CALayer] { part.removeAllAnimations() }
        body.isHidden = (line?.done ?? 0) >= 1 // asleep in the tent
        lamp.isHidden = body.isHidden || line?.lamp != true
        let sits = wanted == .calm && onRock, quick = fresh || still || body.isHidden
        if !quick, seated, !sits { return run(standing) }
        if wanted != air {
            let same = wanted.wear == air.wear
            air = wanted
            if !same {
                dress()
                if !quick { body.add(CATransition(), forKey: "wear") }
            }
        }
        if quick { seated = sits }
        if quick { dog?.put(dogSpot); dogRests() }
        if sits, !seated { return run([Clip.sit.move]) }
        play((seated ? Clip.rest : air.wait).move, from: x, looping: true)
    }

    private func after(_ seconds: Double, _ then: @escaping () -> Void) {
        busy?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.busy = nil
            then()
        }
        busy = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func walk(to target: Double, then: (() -> Void)? = nil) {
        guard let from = x else { return }
        x = target
        dog?.after(0.6) { [weak self] in self?.dogFollows() }
        run(standing + Move.walk(air, (target - from) / Self.meter), from: from) { [weak self] in then == nil ? self?.idle() : then!() }
    }

    /// The last steps of the day: up to the tent, down on hands and knees, and in.
    private func goHome() {
        walk(to: Stage.tent) { [weak self] in
            guard let self, let from = self.x else { return }
            let seconds = 3.2
            self.play(Clip.crawl.move, from: from, looping: true)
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
                go.duration = seconds
                both.duration = seconds
                part.add(both, forKey: "in")
            }
            self.after(seconds - 0.05) { [weak self] in self?.idle() }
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

/// The tent and the climber up close, filling the desktop, with everything that lives there. See Life.swift.
final class CloseUp {
    let layer = CALayer()

    init(sky: Sky, air: Camp.Air, lit: Bool, home: Bool, flag: Bool, still: Bool, wind: Double = 0, storm: Bool = false) {
        (self.sky, self.air, self.lit, self.flag, self.still, self.wind) = (sky, air, lit, flag, still, wind)
        sheltered = storm && !home && !still && Prefs.on("shelter")
        layer.masksToBounds = true
        layer.isGeometryFlipped = true
        layer.backgroundColor = .black
        func add(_ contents: Any?, _ frame: CGRect) -> CALayer {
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
        let green = year.ground, dark = Pictures.sprite(green ?? "close_dark", sky, dim: green == nil ? 1 : 0.62)
        _ = add(dark, ground)
        // The same view by firelight, with the lamp in the tent after dark. It flickers with the flames.
        let bright = Pictures.sprite(green ?? (lit ? "close_lit" : "close_fire"), sky, dim: green == nil ? 1 : 0.72), glow = add(bright, ground)
        glow.opacity = lit ? 0.92 : 0.6
        if !still { Campfire.flicker(glow, from: lit ? 0.8 : 0.42, to: lit ? 1 : 0.7) }
        layer.addSublayer(marks)
        if !still { layer.addSublayer(Around.fog(air == .calm || air == .cold ? 0.16 : 0.42, wind: wind)) }
        // The nearest logs and stones again, in front of the flames.
        let near = CALayer(), shape = CALayer(), at = CGPoint(x: 739, y: 748)
        near.bounds = CGRect(origin: .zero, size: ground.size)
        near.anchorPoint = .zero
        near.position = CGPoint(x: ground.minX - at.x, y: ground.minY - at.y)
        shape.frame = near.bounds
        shape.contents = Pictures.cloud(green == nil ? "close-front" : "camp-front")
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
        fire.layer.zPosition = 1 // you walk behind it on the way to the tent
        fire.burn(!still)
        layer.addSublayer(fire.layer)

        for (key, name, frame, sway) in [("campHammock", "up-hammock", CGRect(x: -8, y: 462, width: 430, height: 0), 0.009), ("campTelescope", "up-telescope", CGRect(x: 1192, y: 556, width: 236, height: 0), 0), ("campRadio", "up-radio", CGRect(x: 846, y: 716, width: 84, height: 0), 0)] where Prefs.on(key) {
            guard let picture = Pictures.sprite(name, sky) else { continue }
            let part = add(picture, CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.width * CGFloat(picture.height) / CGFloat(picture.width)))
            guard sway > 0, !still else { continue }
            let swing = CAKeyframeAnimation(keyPath: "transform.rotation.z"), far = sway * (1 + wind * 4)
            (swing.values, swing.duration, swing.repeatCount, swing.calculationMode) = ([0, far, 0, -far, 0], 5.7, .infinity, .cubic)
            part.add(swing, forKey: "swing")
        }
        if Prefs.on("campLights") { layer.addSublayer(Around.lights(posts: [CGPoint(x: 406, y: 492), CGPoint(x: 925, y: 488), CGPoint(x: 1392, y: 520)], sags: [74, 62], wind: wind, post: !Prefs.on("campHammock"), still: still)) }
        if !still, let falling = Around.air(air, year, dark: lit, wind: wind) { falling.zPosition = 4; layer.addSublayer(falling) }
        if Prefs.on("dog"), !(home && still) {
            dog = Dog(sky, at: 596, ground: { let t = min(max(($0 - 840) / 80, 0), 1); return Self.ground($0) + 54 - 80 * t * t * (3 - 2 * t) }) // up to the door at the end
            dog.map { $0.beast.layer.zPosition = 2; layer.addSublayer($0.beast.layer) }
        }
        door = Pictures.sprite("door", sky).map { add($0, Self.doorway) }
        door?.isHidden = true
        guard !home || !still else { return }

        // The rock is here before the climber is.
        let area = Camp.Clip.area, stone = Camp.rock
        _ = add(Pictures.sprite(year == .winter ? "rock" : year == .autumn ? "rock-autumn" : "rock-moss", sky), CGRect(x: Self.stop.x + stone.minX * Self.meter, y: Self.stop.y - stone.maxY * Self.meter, width: stone.width * Self.meter, height: stone.height * Self.meter))
        let body = add(nil, CGRect(x: 0, y: 0, width: area.width * Self.meter, height: area.height * Self.meter))
        body.anchorPoint = CGPoint(x: -area.minX / area.width, y: area.maxY / area.height)
        body.position = Self.stop
        self.body = body
        if home { // the day is over: down on hands and knees, and into the tent
            crawlIn()
            return
        }
        guard !still else {
            let last: Camp.Clip = air == .calm ? .rest : air.wait
            body.contents = film(last)
            body.contentsRect = last.shot(air == .calm ? 0 : last.frames / 2)
            return
        }
        // In from the left, past the rock, and to a stop with a wave.
        var steps = air.step.move, stop = air.stop.move
        steps.frames = Array(steps.frames[(steps.frames.count / 2)...]) + steps.frames // a round and a half
        (steps.seconds, steps.travel) = (steps.seconds * 2, 1.5 * air.step.stride)
        (stop.travel, stop.easing) = (air.step == .walk ? 0.27 : 0.21, true)
        queue = sheltered ? [steps, stop] : [steps, stop, .wave]
        place = Self.stop.x - (steps.travel + stop.travel) * Self.meter
        dog?.come(from: place - 190)
        next()
        later(.random(in: 14...40)) { [weak self] in self?.visitors() }
    }

    private static let meter = 160.0, stop = CGPoint(x: 470, y: 744), doorstep = 930.0, doorway = CGRect(x: 740, y: 553.33, width: 280, height: 200)
    /// Where the climber stands, for clicking.
    static let climber = CGRect(x: stop.x - 130, y: stop.y - 330, width: 260, height: 350)
    /// The snow under the climber's feet. The way to the tent goes behind the fire.
    private static func ground(_ x: Double) -> Double { 724 + x * 0.052 + 5 * sin(x * 0.011) }
    private static func behind(_ x: Double) -> Double { func ease(_ a: Double, _ b: Double) -> Double { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }; return 40 * ease(500, 640) * (1 - 0.3 * ease(850, 925)) }

    private let sky: Sky, air: Camp.Air, lit: Bool, flag: Bool, still: Bool, wind: Double, year = Year.now, outfit = Wear.now
    private let marks = CALayer()
    private var fire: Campfire?, dog: Dog?, guest: Beast?, door: CALayer?, inside: CALayer?, sheltered: Bool, away = false
    func feed(flare: Bool) { fire?.feed(flare: flare) }
    private var body: CALayer?, now: Camp.Clip?, move = 0, queue: [Camp.Move] = [], seated = false, place = 0.0

    /// Answers a click. False when there's nothing there, which is when you step back.
    func poke(_ at: CGPoint) -> Bool {
        if let dog, abs(at.x - dog.beast.x) < 95, abs(at.y - (Self.ground(dog.beast.x) - 10)) < 80 { dog.pet(); return true }
        if Self.climber.contains(at), !away { return greet() }
        guard at.y > Self.ground(at.x) - 40 else { return false }
        return toss(at)
    }
    /// False when there's nobody to wave.
    private func greet() -> Bool {
        guard now != nil else { return body != nil } // keeping still
        guard isFree else { return true } // still walking in, or waving already
        queue = up + [.wave]
        body?.add(CATransition(), forKey: "turn")
        next()
        return true
    }
    private var isFree: Bool { !away && now.map { ![.walk, .storm, .halt, .brake, .wave, .crawl].contains($0) } == true }
    private var up: [Camp.Move] { seated ? [Camp.Clip.sit.move.backward] : [] }
    /// Someone wrote to you.
    func hear() { if !away { dog?.hear() } }

    // MARK: Throwing

    private var turns = 0
    /// Where the hand is when it lets go.
    private static let hand = CGPoint(x: stop.x - 56, y: stop.y - 296)

    /// The snow: a stick for the dog, or a snowball. They take turns when you have both.
    private func toss(_ at: CGPoint) -> Bool {
        let snow = year == .winter && Prefs.on("snowballs"), fetch = dog.map { !$0.busy } == true
        guard snow || dog != nil else { return false }
        guard isFree, fetch || snow else { return true }
        turns += 1
        let wait = (seated ? Camp.Clip.sit.seconds : 0) + 0.42
        if fetch, !snow || turns % 2 == 1 {
            dog?.watch()
            throwing()
            later(wait) { [weak self] in
                guard let self else { return }
                let stick = CALayer(), x = min(max(at.x, 130), 1330), end = CGPoint(x: x, y: Self.ground(x) + 56), far = abs(x - Self.hand.x)
                stick.contents = Pictures.stick
                stick.bounds = CGRect(x: 0, y: 0, width: 58, height: 18)
                stick.zPosition = 2
                self.layer.addSublayer(stick)
                Around.fly(stick, from: Self.hand, to: end, rise: 40 + far * 0.05, seconds: 0.55 + far / 900, turns: x < Self.hand.x ? -2 : 2) { [weak self] in self?.land(end, 14, 90) }
                self.later(0.22) { [weak self, weak stick] in
                    self?.dog?.fetch(x, taken: { stick?.removeFromSuperlayer() }, dropped: { [weak self] x in
                        guard let self else { return }
                        let left = CALayer()
                        left.contents = Pictures.stick
                        left.frame = CGRect(x: x - 29, y: Self.ground(x) + 50, width: 58, height: 18)
                        self.layer.addSublayer(left)
                        self.later(9) { [weak left] in left?.removeFromSuperlayer() }
                    })
                }
            }
            return true
        }
        // Yours flies in, and one comes back.
        let ball = CALayer(), start = CGPoint(x: at.x + (720 - at.x) * 0.35, y: 980)
        ball.contents = Pictures.snowball
        ball.bounds = CGRect(x: 0, y: 0, width: 108, height: 108)
        ball.zPosition = 3
        layer.addSublayer(ball)
        Around.fly(ball, from: start, to: at, rise: 45, seconds: 0.5, sizes: (1, 0.15), turns: 1) { [weak self, weak ball] in
            ball?.removeFromSuperlayer()
            self?.land(at, 26, 130)
            self?.print(at, paw: false)
        }
        later(0.8) { [weak self] in
            guard let self, self.isFree else { return }
            let wait = (self.seated ? Camp.Clip.sit.seconds : 0) + 0.42
            self.throwing()
            self.later(wait) { [weak self] in
                guard let self else { return }
                let back = CALayer(), hit = CGPoint(x: at.x, y: min(at.y, 700) - 180)
                back.contents = Pictures.snowball
                back.bounds = CGRect(x: 0, y: 0, width: 200, height: 200)
                back.zPosition = 5
                self.layer.addSublayer(back)
                Around.fly(back, from: Self.hand, to: hit, rise: 30, seconds: 0.62, sizes: (0.05, 1), turns: 1) { [weak self, weak back] in
                    back?.removeFromSuperlayer()
                    if let self { Around.splat(self.layer, hit) }
                }
            }
        }
        return true
    }
    /// An arm up and down again, quickly.
    private func throwing() {
        let raise = Array(stride(from: 0, to: 32, by: 2))
        queue = up + [Camp.Move(clip: .wave, frames: raise + raise.reversed(), seconds: 1)]
        next()
    }
    private func land(_ at: CGPoint, _ count: Int, _ force: Double) { if year == .winter { Around.puff(layer, at, count, force) } }
    private func print(_ at: CGPoint, paw: Bool) { if year == .winter, Prefs.on("prints") { Around.print(marks, at, paw: paw, wind: wind, snowing: air == .snow) } }
    /// One mark for each step on the way.
    private func track(from: Double, to: Double, seconds: Double, every: Double = 40) {
        let steps = Int(abs(to - from) / every)
        for n in 0..<steps {
            later(seconds * Double(n) / Double(max(steps, 1))) { [weak self] in
                let x = from + (to - from) * Double(n) / Double(steps)
                self?.print(CGPoint(x: x, y: Self.ground(x) - Self.behind(x) + (n % 2 == 0 ? 3 : -5)), paw: false)
            }
        }
    }

    // MARK: Into the tent and out

    private func opens(_ on: Bool) {
        guard let door else { return }
        let count = 16
        func shot(_ n: Int) -> CGRect { CGRect(x: Double(n % 8) / 8, y: Double(n / 8) / 2, width: 1 / 8.0, height: 0.5) }
        let film = CAKeyframeAnimation(keyPath: "contentsRect"), order = on ? Array(0..<count) : (0..<count).reversed()
        film.values = order.map { NSValue(rect: shot($0)) }
        (film.calculationMode, film.duration) = (.discrete, on ? 1.3 : 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        door.isHidden = false
        door.contentsRect = shot(order.last!)
        door.add(film, forKey: "zip")
        CATransaction.commit()
        if !on { later(1) { [weak door] in if door?.contentsRect.origin == .zero { door?.isHidden = true } } }
    }

    private func crawlIn(_ done: @escaping () -> Void = {}) {
        guard let body else { return }
        opens(true)
        let from = CGPoint(x: 800, y: 752 - (away ? 28 : 0)), to = CGPoint(x: Self.doorstep - 5, y: 738), seconds = 4.2
        play(Camp.Clip.crawl.move.times(.infinity))
        let go = CABasicAnimation(keyPath: "position"), fade = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
        (go.fromValue, go.toValue, go.duration) = (from, to, seconds)
        (fade.fromValue, fade.toValue, fade.beginTime, fade.duration, fade.fillMode) = (1, 0, 3, 1.2, .both)
        both.animations = [go, fade]
        both.duration = seconds
        body.opacity = 0
        body.add(both, forKey: "in")
        now = away ? .crawl : nil
        let ends = !away
        later(seconds) { [weak self] in
            self?.opens(false)
            if ends { self?.body?.removeFromSuperlayer(); self?.body = nil }
            done()
        }
    }

    /// Both of them go in, the door closes, and the lamp shows their shapes on the cloth.
    private func takeShelter() {
        guard body != nil, !away else { return }
        away = true
        move += 1
        (queue, seated) = ([], false)
        later(0.4) { [weak self] in self?.dog?.shelter(Self.doorstep) }
        travel(to: 800, .storm) { [weak self] in
            self?.crawlIn { [weak self] in
                guard let self, self.sheltered else { return self?.comeOut() ?? () }
                let shapes = CALayer()
                shapes.frame = CGRect(x: 850, y: 440, width: 320, height: 288)
                shapes.masksToBounds = true
                shapes.opacity = 0
                for (picture, part, frame, flipped) in [(Pictures.sprite("close-rest", self.sky), Camp.Clip.rest.shot(0), CGRect(x: 6, y: 44, width: 186, height: 214), false),
                                                        (Dog.sheet(self.sky), CGRect(x: 10 / 12.0, y: 4 / 6.0, width: 1 / 12.0, height: 1 / 6.0), CGRect(x: 118, y: 124, width: 180, height: 135), true)] where !flipped || self.dog != nil {
                    // The picture's outline, filled with shadow.
                    let shape = CALayer(), outline = CALayer()
                    shape.frame = frame
                    shape.backgroundColor = cgColor("#1a0a04")
                    outline.frame = shape.bounds
                    outline.contents = picture
                    outline.contentsRect = part
                    shape.mask = outline
                    if flipped { shape.transform = CATransform3DMakeScale(-1, 1, 1) }
                    shapes.addSublayer(shape)
                }
                shapes.shouldRasterize = true
                shapes.rasterizationScale = 0.35 // soft, the way shadows on cloth are
                self.layer.addSublayer(shapes)
                self.inside = shapes
                CATransaction.begin()
                CATransaction.setAnimationDuration(1.4)
                shapes.opacity = self.lit ? 0.42 : 0.2
                CATransaction.commit()
            }
        }
    }

    /// The storm began, or is over.
    func weather(storm: Bool) {
        let next = storm && Prefs.on("shelter")
        guard next != sheltered, now != nil else { return }
        sheltered = next
        if next { if isFree { queue = up; self.next() } } else if inside != nil { comeOut() } // still on the way in, they come out from there
    }
    private func comeOut() {
        guard let body else { return }
        inside?.removeFromSuperlayer()
        inside = nil
        opens(true)
        later(0.6) { [weak self] in self?.dog?.out(Self.doorstep) }
        later(1.4) { [weak self] in
            guard let self else { return }
            body.removeAnimation(forKey: "in")
            body.opacity = 1
            self.place = Self.doorstep
            self.travel(to: Self.stop.x, .walk) { [weak self] in
                guard let self else { return }
                self.plainly { body.transform = CATransform3DIdentity; body.position = Self.stop }
                self.away = false
                self.queue = [Camp.Clip.halt.move]
                self.next()
                if self.sheltered { self.takeShelter() }
            }
            self.later(1.6) { [weak self] in self?.opens(false) }
        }
    }
    private func plainly(_ change: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); change(); CATransaction.commit() }

    /// A longer way, over the snow and behind the fire.
    private func travel(to: Double, _ clip: Camp.Clip, then done: @escaping () -> Void) {
        guard let body else { return }
        let from = place, way = abs(to - from), rounds = way / (clip.stride * Self.meter), seconds = rounds * clip.seconds
        now = clip
        play(clip.move.times(rounds))
        place = to
        let go = CAKeyframeAnimation(keyPath: "position")
        go.values = (0...60).map { let x = from + (to - from) * Double($0) / 60; return NSValue(point: CGPoint(x: x, y: Self.ground(x) - Self.behind(x))) }
        go.duration = seconds
        plainly {
            body.transform = CATransform3DMakeScale(to < from ? -1 : 1, 1, 1)
            body.position = CGPoint(x: to, y: Self.ground(to) - Self.behind(to))
            body.add(go, forKey: "go")
        }
        track(from: from, to: to, seconds: seconds)
        later(seconds, done)
    }

    // MARK: Visitors

    /// At night one of them comes by now and then.
    private func visitors() {
        if lit, !away, air == .calm || air == .cold, Prefs.on("visitors") { visit(["fox", "owl", "deer"].randomElement()!) }
        later(.random(in: 90...220)) { [weak self] in self?.visitors() }
    }
    func visit(_ name: String) {
        guard guest == nil else { return }
        let sheet = Pictures.sprite(name, sky), look: Beast.Act
        let beast: Beast?
        switch name {
        case "fox": (look, beast) = (.init(first: 16, count: 12, seconds: 3), Beast(sheet, across: 14, size: CGSize(width: 158, height: 119), feet: CGPoint(x: 79, y: 101), shadow: CGSize(width: 130, height: 16)) { Self.ground($0) + 64 })
        case "deer": (look, beast) = (.init(first: 16, count: 12, seconds: 3.4), Beast(sheet, across: 7, size: CGSize(width: 432, height: 324), feet: CGPoint(x: 216, y: 280), shadow: CGSize(width: 260, height: 26)) { 606 + $0 * 0.17 })
        default: return owl(sheet)
        }
        guard let beast else { return }
        let deer = name == "deer", start = deer ? -210.0 : 1520, stop = deer ? 150.0 : 1090, step = Beast.Act(first: 0, count: 16, stride: deer ? 126 : 48), speed = deer ? 92.0 : 86
        if deer, let stone = marks.superlayer.map({ _ in marks }) { layer.insertSublayer(beast.layer, above: stone) } else { beast.layer.zPosition = 2; layer.addSublayer(beast.layer) }
        guest = beast
        beast.put(start)
        // In, a pause to look around, and out again.
        beast.go(stop, step, speed: speed) { [weak beast] in
            beast?.play(look)
            self.later(deer ? 6.5 : 5.5) { beast?.go(start, step, speed: speed) { [weak self, weak beast] in beast?.layer.removeFromSuperlayer(); self?.guest = nil } }
        }
    }
    /// Lands on top of the tent, looks around and blinks, then flies off over the snow.
    private func owl(_ sheet: CGImage?) {
        guard let sheet else { return }
        let body = CALayer(), top = CGPoint(x: 925, y: 499)
        body.contents = sheet
        body.bounds = CGRect(x: 0, y: 0, width: 160, height: 160)
        layer.addSublayer(body)
        func shot(_ n: Int) -> NSValue { NSValue(rect: CGRect(x: Double(n % 9) / 9, y: Double(n / 9) / 2, width: 1 / 9.0, height: 0.5)) }
        func fly(_ values: [CGPoint], _ seconds: Double, _ size: CGFloat) {
            let go = CAKeyframeAnimation(keyPath: "position"), film = CAKeyframeAnimation(keyPath: "contentsRect")
            (go.values, go.duration) = (values.map { NSValue(point: $0) }, seconds)
            (film.values, film.duration, film.repeatCount, film.calculationMode) = ((10...17).map(shot), 0.6, .infinity, .discrete)
            plainly {
                body.anchorPoint = CGPoint(x: 0.5, y: 0.65)
                body.transform = CATransform3DMakeScale(-size, size, 1)
                body.position = values.last!
                body.add(go, forKey: "go")
                body.add(film, forKey: "film")
            }
        }
        let steps = (0...30).map { Double($0) / 30 }
        fly(steps.map { t in let m = 1 - pow(1 - t, 1.7); return CGPoint(x: 1560 + (top.x - 1560) * m, y: 250 + (top.y - 250) * m * m - 60 * sin(m * .pi)) }, 2.6, 1.25)
        later(2.6) { [weak self] in
            // Its head turns one way and the other, with a blink now and then.
            let sit = CAKeyframeAnimation(keyPath: "contentsRect")
            sit.values = (0..<96).map { let t = Double($0) / 12; return shot(t < 0.25 ? 9 : t.truncatingRemainder(dividingBy: 2.7) > 2.5 ? 8 : min(max(Int((3.5 + 3.5 * sin(t * 1.15)).rounded()), 0), 7)) }
            (sit.duration, sit.calculationMode) = (8, .discrete)
            self?.plainly {
                body.anchorPoint = CGPoint(x: 0.5, y: 0.7375)
                body.transform = CATransform3DIdentity
                body.position = top
                body.contentsRect = shot(4).rectValue
                body.add(sit, forKey: "film")
            }
            self?.later(8) { [weak self] in
                fly(steps.map { t in CGPoint(x: top.x - 1150 * t * (0.35 + 0.65 * t), y: top.y - 330 * t * t * (3 - 2 * t) - 40 * t) }, 2.6, 1.25)
                self?.later(2.6) { body.removeFromSuperlayer() }
            }
        }
    }

    // MARK: Moves

    /// A rest on the rock with a drink, then a look around. In bad weather there's no sitting down.
    private var round: [Camp.Move] {
        guard air == .calm else { return [air.wait.move] }
        let sit = Camp.Clip.sit.move, rest = Camp.Clip.rest.move
        return (seated ? [] : [sit]) + [rest, Camp.Clip.drink.move, rest.times(2), sit.backward] + (flag ? [Camp.Clip.flag.move.times(2)] : []) + (lit ? [Camp.Clip.star.move] : []) + [Camp.Clip.stand.move]
    }
    private func next() {
        if queue.isEmpty {
            if sheltered { return takeShelter() }
            queue = round
        }
        let one = queue.removeFirst()
        if one.clip == .sit { seated = one.frames.last != 0 }
        now = one.clip
        move += 1
        let mine = move
        if one.travel > 0 { track(from: place, to: place + one.travel * Self.meter, seconds: one.length) }
        play(one)
        later(one.length) { [weak self] in if self?.move == mine { self?.next() } }
        later(one.length - 1.5) { [weak self] in if self?.move == mine { self?.prepare() } }
    }
    private var ahead: (clip: Camp.Clip, picture: CGImage?)?
    /// Opening and dyeing one of these big pictures takes a moment, so the next one is made in the background.
    private func prepare() {
        guard let clip = (queue.first ?? (sheltered ? nil : round.first))?.clip, clip != shown, ahead?.clip != clip else { return }
        let name = "close\(air.wear)-\(clip)", sky = sky, outfit = outfit
        DispatchQueue.global(qos: .userInitiated).async {
            let picture = autoreleasepool { Pictures.climber(name, sky, outfit) }
            DispatchQueue.main.async { [weak self] in self?.ahead = (clip, picture) }
        }
    }
    private func film(_ clip: Camp.Clip) -> Any? {
        let name = "close\(air.wear)-\(clip)", ready = ahead?.clip == clip ? ahead?.picture : nil
        ahead = nil
        let make = { ready ?? Pictures.climber(name, self.sky, self.outfit) }
        return still ? make() : Pictures.art("\(name) \(sky) \(outfit)", make)
    }
    private var shown: Camp.Clip?
    private func play(_ move: Camp.Move) {
        guard let body else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if shown != move.clip { body.contents = film(move.clip); shown = move.clip }
        let shots = move.frames.map { NSValue(rect: move.clip.shot($0)) }
        body.contentsRect = shots.last!.rectValue
        let film = CAKeyframeAnimation(keyPath: "contentsRect")
        film.values = shots
        film.calculationMode = .discrete
        film.duration = move.seconds
        film.repeatCount = Float(move.times)
        body.add(film, forKey: "film")
        guard move.travel > 0 else { return }
        let from = place, go = CAKeyframeAnimation(keyPath: "position.x")
        place += move.travel * Self.meter
        body.position.x = place
        go.values = (0...24).map { from + (place - from) * move.part(Double($0) / 24) }
        go.duration = move.length
        body.add(go, forKey: "come")
    }
    /// Only happens if the close-up is still open by then.
    private func later(_ seconds: Double, _ what: @escaping () -> Void) {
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
            let at = NSEvent.mouseLocation
            if NSApp.currentEvent?.type == .leftMouseDown, wall.stage.poke(CGPoint(x: at.x - wall.frame.minX, y: at.y - wall.frame.minY)) { return }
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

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
    }

    private var onRock: Bool { rocks.contains { abs($0 - (x ?? -99)) < 0.5 } }

    private func art(_ name: String, _ sky: Sky, scale: Double = 1) -> Any? {
        live ? Pictures.art("\(name) \(sky) \(scale)") { Pictures.sprite(name, sky, scale: scale) } : Pictures.sprite(name, sky, scale: scale)
    }
    /// Every picture of the climber is 144 across in the file, and about a third of that on a laptop's screen.
    private func dress() {
        guard let sky, !away else { return }
        let shown = body.bounds.width * sharpness * 1.25
        body.contents = art("climber" + air.wear, sky, scale: min((shown / 2).rounded(.up) * 2 / 144, 1))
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

/// The tent and the climber up close, filling the desktop.
final class CloseUp {
    let layer = CALayer()

    init(sky: Sky, air: Camp.Air, lit: Bool, home: Bool, flag: Bool, still: Bool) {
        (self.sky, self.air, self.lit, self.flag, self.still) = (sky, air, lit, flag, still)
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
        let dark = Pictures.sprite("close_dark", sky)
        _ = add(dark, ground)
        // The same view by firelight, with the lamp in the tent after dark. It flickers with the flames.
        let bright = Pictures.sprite(lit ? "close_lit" : "close_fire", sky), glow = add(bright, ground)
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

        // The rock is here before the climber is.
        let area = Camp.Clip.area, stone = Camp.rock
        _ = add(Pictures.sprite("rock", sky), CGRect(x: Self.stop.x + stone.minX * Self.meter, y: Self.stop.y - stone.maxY * Self.meter, width: stone.width * Self.meter, height: stone.height * Self.meter))
        let body = add(nil, CGRect(x: 0, y: 0, width: area.width * Self.meter, height: area.height * Self.meter))
        body.anchorPoint = CGPoint(x: -area.minX / area.width, y: area.maxY / area.height)
        body.position = Self.stop
        self.body = body
        if home { // the day is over: down on hands and knees, and into the tent
            play(Camp.Clip.crawl.move.times(.infinity))
            let go = CABasicAnimation(keyPath: "position"), fade = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
            (go.fromValue, go.toValue, go.duration) = (CGPoint(x: 800, y: 752), CGPoint(x: 925, y: 738), 4.2)
            (fade.fromValue, fade.toValue, fade.beginTime, fade.duration) = (1, 0, 3, 1.2)
            both.animations = [go, fade]
            both.duration = 4.2
            body.opacity = 0
            body.add(both, forKey: "in")
            self.body = nil
            then(4.2) { [weak body] in body?.removeFromSuperlayer() }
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
        queue = [steps, stop, .wave]
        place = Self.stop.x - (steps.travel + stop.travel) * Self.meter
        next()
    }

    private static let meter = 160.0, stop = CGPoint(x: 470, y: 744)
    /// Where the climber stands, for clicking.
    static let climber = CGRect(x: stop.x - 130, y: stop.y - 330, width: 260, height: 350)
    private let sky: Sky, air: Camp.Air, lit: Bool, flag: Bool, still: Bool
    private var fire: Campfire?
    func feed(flare: Bool) { fire?.feed(flare: flare) }
    private var body: CALayer?, now: Camp.Clip?, move = 0, queue: [Camp.Move] = [], seated = false, place = 0.0

    /// Answers a click. False when there's nobody to wave.
    func greet() -> Bool {
        guard let now else { return body != nil } // keeping still
        guard ![.walk, .storm, .halt, .brake, .wave].contains(now) else { return true } // still walking in, or waving already
        queue = (seated ? [Camp.Clip.sit.move.backward] : []) + [.wave]
        body?.add(CATransition(), forKey: "turn")
        next()
        return true
    }

    /// A rest on the rock with a drink, then a look around. In bad weather there's no sitting down.
    private var round: [Camp.Move] {
        guard air == .calm else { return [air.wait.move] }
        let sit = Camp.Clip.sit.move, rest = Camp.Clip.rest.move
        return (seated ? [] : [sit]) + [rest, Camp.Clip.drink.move, rest.times(2), sit.backward] + (flag ? [Camp.Clip.flag.move.times(2)] : []) + (lit ? [Camp.Clip.star.move] : []) + [Camp.Clip.stand.move]
    }
    private func next() {
        if queue.isEmpty { queue = round }
        let one = queue.removeFirst()
        if one.clip == .sit { seated = one.frames.last != 0 }
        now = one.clip
        move += 1
        let mine = move
        play(one)
        then(one.length) { [weak self] in if self?.move == mine { self?.next() } }
    }
    private func film(_ clip: Camp.Clip) -> Any? {
        let name = "close\(air.wear)-\(clip)"
        return still ? Pictures.sprite(name, sky) : Pictures.art("\(name) \(sky)") { Pictures.sprite(name, sky) }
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

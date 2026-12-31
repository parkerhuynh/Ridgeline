import AppKit
import CoreImage
import RidgelineCore

// MARK: What the climber wears

/// Colors of the jacket and the pack, and a hat. Your own, or the season's.
struct Wear: Equatable {
    static let jackets = ["#b3342c", "#d8702c", "#d9ab3a", "#3d7a4c", "#3b69ad", "#30343b"], packs = ["#2e475e", "#8c3a34", "#5d6b34", "#a98a5e", "#2b2f36"], hats = ["Helmet", "Knitted hat", "Sun hat"]
    var jacket = jackets[0], pack = packs[0], hat = hats[0]

    static var now: Wear {
        guard Prefs.on("outfitSeason") else { return Wear(jacket: Prefs.text("jacket"), pack: Prefs.text("pack"), hat: Prefs.text("hat")) }
        return switch Year.now {
        case .winter: Wear(hat: hats[1])
        case .spring: Wear(jacket: jackets[3], pack: packs[3])
        case .summer: Wear(jacket: jackets[2], pack: packs[2], hat: hats[2])
        case .autumn: Wear(jacket: jackets[1], pack: packs[4], hat: hats[1])
        }
    }

    /// The picture with the cloth dyed and the hat on. The parts and the hats are pictures of their own, laid out the same way.
    func dress(_ name: String, _ picture: CIImage, _ load: (String) -> CGImage?) -> CIImage {
        func fitted(_ part: String) -> CIImage? {
            load(part).map { CIImage(cgImage: $0) }.map { $0.transformed(by: CGAffineTransform(scaleX: picture.extent.width / $0.extent.width, y: picture.extent.height / $0.extent.height)) }
        }
        var next = picture
        let dyes: [(String, String, CIVector, Double, CIVector)] = [ // the shading comes from the channel that shows it best
            (jacket, Self.jackets[0], CIVector(x: 1, y: 0, z: 0, w: 0), 1.5, CIVector(x: 1, y: 0, z: 0, w: 0)),
            (pack, Self.packs[0], CIVector(x: 0.1, y: 0.4, z: 0.5, w: 0), 2.6, CIVector(x: 0, y: 1, z: 0, w: 0)),
        ]
        if dyes.contains(where: { $0.0 != $0.1 }), let parts = fitted("parts-" + name) {
            for (color, plain, shade, gain, part) in dyes where color != plain {
                let dye = NSColor(hex: color)
                func row(_ c: CGFloat) -> CIVector { CIVector(x: shade.x * c * gain, y: shade.y * c * gain, z: shade.z * c * gain, w: 0) }
                next = next.applyingFilter("CIColorMatrix", parameters: ["inputRVector": row(dye.redComponent), "inputGVector": row(dye.greenComponent), "inputBVector": row(dye.blueComponent)])
                    .applyingFilter("CIBlendWithRedMask", parameters: [kCIInputBackgroundImageKey: next, kCIInputMaskImageKey: parts.applyingFilter("CIColorMatrix", parameters: ["inputRVector": part])])
            }
        }
        if hat != Self.hats[0], let worn = fitted((hat == Self.hats[1] ? "beanie-" : "brim-") + name) { next = worn.composited(over: next) }
        return next.cropped(to: picture.extent)
    }
}

extension Year {
    /// The one you picked, or the one outside.
    static var now: Year { Year(rawValue: Prefs.text("campSeason")) ?? Year(Date(), south: Outside.south) }
    /// The camp and its rock in this season's picture.
    var ground: String? { self == .winter ? nil : "camp-\(self)" }
}

// MARK: Animals

/// An animal cut from one sheet of pictures, on the ground at camp or on the ridge.
final class Beast {
    /// Some pictures in a row. `stride` is how far one round goes, so the feet stay where they step.
    struct Act: Equatable { let first: Int, count: Int; var seconds = 1.0, stride = 0.0 }

    let layer = CALayer(), body = CALayer()
    private let across: Double, down: Double, ground: (Double) -> Double
    private(set) var x = 0.0
    private var act: Act?, turn = 0
    var facing = 1.0 { didSet { if facing != oldValue { plainly { body.transform = CATransform3DMakeScale(facing, 1, 1) } } } }

    /// `feet` is the point of one picture that touches the ground.
    init?(_ sheet: CGImage?, across: Int, size: CGSize, feet: CGPoint, shadow: CGSize? = nil, ground: @escaping (Double) -> Double) {
        guard let sheet else { return nil }
        (self.across, self.ground) = (Double(across), ground)
        down = (Double(sheet.height) / (Double(sheet.width) / Double(across) * size.height / size.width)).rounded()
        if let shadow {
            let dark = CAGradientLayer()
            dark.type = .radial
            dark.colors = [cgColor("#040812", 0.55), cgColor("#040812", 0)]
            (dark.startPoint, dark.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
            dark.frame = CGRect(x: -shadow.width / 2, y: -shadow.height / 2, width: shadow.width, height: shadow.height)
            layer.addSublayer(dark)
        }
        body.bounds = CGRect(origin: .zero, size: size)
        body.anchorPoint = CGPoint(x: feet.x / size.width, y: feet.y / size.height)
        body.contents = sheet
        body.contentsRect = shot(0)
        layer.addSublayer(body)
    }

    private func plainly(_ change: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); change(); CATransaction.commit() }
    private func shot(_ n: Int) -> CGRect { CGRect(x: Double(n % Int(across)) / across, y: Double(n / Int(across)) / down, width: 1 / across, height: 1 / down) }

    func put(_ x: Double) { self.x = x; plainly { layer.removeAnimation(forKey: "go"); layer.position = CGPoint(x: x, y: ground(x)) } }

    func play(_ next: Act, rate: Double = 1, soft: Bool = true, still: Bool = false) {
        if soft, act != nil, act != next { let blend = CATransition(); blend.duration = 0.2; body.add(blend, forKey: "blend") }
        act = next
        plainly { body.contentsRect = shot(next.first) }
        body.removeAnimation(forKey: "film")
        guard !still, next.count > 1 else { return }
        let film = CAKeyframeAnimation(keyPath: "contentsRect")
        film.values = (next.first..<next.first + next.count).map { NSValue(rect: shot($0)) }
        film.calculationMode = .discrete
        film.duration = next.seconds / rate
        film.repeatCount = .infinity
        body.add(film, forKey: "film")
    }

    /// Walks or runs there, from wherever it is right now.
    func go(_ to: Double, _ step: Act, speed: Double, then: @escaping () -> Void = {}) {
        let from = (layer.animation(forKey: "go") != nil ? layer.presentation()?.position.x : nil).map(Double.init) ?? x, way = abs(to - from)
        turn += 1
        let mine = turn
        guard way > 4 else { put(to); return then() }
        facing = to < from ? -1 : 1
        var step = step
        step.seconds = step.stride / speed
        if act != step { play(step) }
        put(to)
        let go = CAKeyframeAnimation(keyPath: "position"), steps = max(Int(way / 8), 2)
        go.values = (0...steps).map { let at = from + (to - from) * Double($0) / Double(steps); return NSValue(point: CGPoint(x: at, y: ground(at))) }
        go.duration = way / speed
        layer.add(go, forKey: "go")
        after(way / speed) { [weak self] in if self?.turn == mine { then() } }
    }

    /// Only happens while it's still there.
    func after(_ seconds: Double, _ what: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak layer] in if layer?.superlayer != nil { what() } } }

    func fade(_ to: Float, _ seconds: Double) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(seconds)
        layer.opacity = to
        CATransaction.commit()
    }
}

/// Your dog, up close. It sleeps by the fire, wants to be petted, and brings back what's thrown.
final class Dog {
    static let breeds: [(name: String, file: String, coats: [(name: String, dye: [Double])])] = [
        ("Husky", "husky", [("Gray", []), ("Red", [0.739, 0.62, 0.056, 0.202, 0.776, 0.138, 0.223, 0.157, 0.479]), ("Black", [0.55, 0, 0, 0, 0.55, 0, 0, 0, 0.55])]),
        ("Golden retriever", "golden", [("Gold", []), ("Cream", [0.822, 0.57, 0.057, 0.17, 1.223, 0.057, 0.17, 0.57, 0.71]), ("Dark red", [0.886, 0.019, -0.185, -0.061, 0.739, 0.041, 0.113, -0.248, 0.855])]),
        ("Border collie", "collie", [("Black and white", []), ("Brown and white", [0.854, 0.873, 0.15, 0.33, 1.019, 0.187, 0.291, 0.374, 0.511]), ("Blue merle", [1.522, -0.217, 0.145, -0.005, 1.512, -0.057, -0.16, 0.022, 1.588])]),
    ]
    static let stand = Beast.Act(first: 0, count: 12, seconds: 2.2), walk = Beast.Act(first: 12, count: 16, stride: 72), run = Beast.Act(first: 28, count: 12, stride: 222),
               sit = Beast.Act(first: 40, count: 18, seconds: 3), lie = Beast.Act(first: 58, count: 12, seconds: 4.2), beg = Beast.Act(first: 70, count: 1)

    /// The sheet for the breed and coat you picked, or its small one for the ridge.
    static func sheet(_ sky: Sky, small: Bool = false) -> CGImage? {
        let breed = breeds.first { $0.name == Prefs.text("dogBreed") } ?? breeds[0], coat = breed.coats.first { $0.name == Prefs.text("dogCoat") } ?? breed.coats[0]
        return Pictures.sprite("dog-\(breed.file)\(small ? "-small" : "")", sky, keep: false) { _, picture in
            guard coat.dye.count == 9 else { return picture }
            let rows = [0, 3, 6].map { CIVector(x: coat.dye[$0], y: coat.dye[$0 + 1], z: coat.dye[$0 + 2], w: 0) }
            return picture.applyingFilter("CIColorMatrix", parameters: ["inputRVector": rows[0], "inputGVector": rows[1], "inputBVector": rows[2]])
        }
    }

    let beast: Beast
    private(set) var busy = false
    private let home: Double, stick = CALayer(), tag = CATextLayer()
    private var round = 0

    init?(_ sky: Sky, at home: Double, ground: @escaping (Double) -> Double) {
        guard let beast = Beast(Self.sheet(sky), across: 12, size: CGSize(width: 240, height: 180), feet: CGPoint(x: 120, y: 153), shadow: CGSize(width: 210, height: 24), ground: ground) else { return nil }
        (self.beast, self.home) = (beast, home)
        stick.contents = Pictures.stick
        stick.frame = CGRect(x: 120 + 77 - 29, y: 153 - 101 - 9, width: 58, height: 18) // in its mouth
        stick.isHidden = true
        beast.body.addSublayer(stick)
        tag.string = NSAttributedString(string: Prefs.text("dogName"), attributes: [.font: NSFont.systemFont(ofSize: 17, weight: .medium), .foregroundColor: NSColor.white])
        (tag.alignmentMode, tag.contentsScale, tag.opacity) = (.center, 4, 0)
        tag.frame = CGRect(x: -120, y: -172, width: 240, height: 24)
        (tag.shadowOpacity, tag.shadowRadius, tag.shadowOffset) = (0.7, 5, .zero)
        beast.layer.addSublayer(tag)
        beast.put(home)
        beast.play(Self.lie)
    }

    /// What it does next only happens if nothing else came up meanwhile.
    private func later(_ seconds: Double, _ what: @escaping () -> Void) {
        round += 1
        let mine = round
        beast.after(seconds) { [weak self] in if self?.round == mine { what() } }
    }
    func settle() {
        busy = false
        lean(0)
        beast.facing = 1
        beast.play(Self.sit)
        later(11) { [weak self] in self?.beast.play(Self.lie) }
    }
    private func lean(_ degrees: Double) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        beast.layer.transform = CATransform3DMakeRotation(degrees * .pi / 180, 0, 0, 1)
        CATransaction.commit()
    }
    func pet() {
        guard !busy else { return }
        introduce()
        beast.play(Self.beg)
        lean(-4 * beast.facing)
        let wag = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        wag.values = [0, 0.025, -0.02, 0.025, -0.015, 0]
        wag.duration = 0.5
        wag.repeatCount = 3
        beast.body.add(wag, forKey: "wag")
        later(1.5) { [weak self] in
            self?.lean(0)
            self?.beast.play(Self.sit, rate: 2.5)
            self?.later(2.5) { self?.settle() }
        }
    }
    /// Its name, for a moment.
    private func introduce() {
        let show = CAKeyframeAnimation(keyPath: "opacity")
        (show.values, show.keyTimes, show.duration) = ([0, 1, 1, 0], [0, 0.12, 0.75, 1], 3)
        tag.add(show, forKey: "show")
    }
    /// Someone wrote to you.
    func hear() {
        guard !busy else { return }
        beast.play(Self.stand, rate: 3)
        later(4.2) { [weak self] in self?.settle() }
    }
    func come(from: Double) {
        busy = true
        beast.put(from)
        beast.go(home, Self.run, speed: 300) { [weak self] in self?.settle(); self?.introduce() }
    }
    func watch() { busy = true; round += 1; beast.play(Self.stand, rate: 2.4) }
    /// After it, and back with it. `taken` is when it leaves the ground.
    func fetch(_ to: Double, taken: @escaping () -> Void, dropped: @escaping (Double) -> Void) {
        beast.go(to - 74 * (to < beast.x ? -1 : 1), Self.run, speed: 470) { [weak self] in
            self?.beast.play(Self.stand)
            self?.lean(13 * (self?.beast.facing ?? 1))
            self?.beast.after(0.34) {
                taken()
                self?.stick.isHidden = false
                self?.lean(0)
                self?.beast.after(0.22) {
                    guard let self else { return }
                    self.beast.go(self.home - 24, Self.run, speed: 470) {
                        self.beast.facing = 1
                        self.beast.play(Self.stand)
                        self.beast.after(0.4) { self.stick.isHidden = true; dropped(self.home + 44); self.settle() }
                    }
                }
            }
        }
    }
    func shelter(_ door: Double) {
        busy = true
        stick.isHidden = true
        beast.go(door, Self.run, speed: 330) { [weak self] in self?.beast.fade(0, 0.35) }
    }
    func out(_ door: Double) {
        beast.put(door)
        beast.fade(1, 0.3)
        beast.go(home, Self.run, speed: 330) { [weak self] in self?.settle() }
    }
}

// MARK: Around the camp

/// The things you can add to the camp, and what the season and the weather bring.
enum Around {
    /// A cord with bulbs. A hanging cord swings in a few steady waves, and adding those up gives the same shapes as working out the whole cord each frame, for no work at all.
    static func lights(posts: [CGPoint], sags: [Double], wind: Double, post: Bool, still: Bool) -> CALayer {
        let whole = CALayer(), round = 12.0, frames = 72
        func cord(_ a: CGPoint, _ b: CGPoint, _ sag: Double, _ t: Double) -> [CGPoint] {
            let n = 24, push = 2.2 + wind * 13
            return (0...n).map { i in
                let s = Double(i) / Double(n), arch = 4 * s * (1 - s), w = 2 * Double.pi * t
                let swing = sin(.pi * s) * (sin(3 * w + a.x) + 0.45 * sin(5 * w)) + 0.4 * sin(2 * .pi * s) * sin(7 * w + 1) + 0.2 * sin(3 * .pi * s) * sin(11 * w)
                return CGPoint(x: a.x + (b.x - a.x) * s + swing * push + arch * wind * 9, y: a.y + (b.y - a.y) * s + arch * sag - abs(swing) * push * 0.22)
            }
        }
        func line(_ points: [CGPoint]) -> CGPath { let path = CGMutablePath(); path.addLines(between: points); return path }
        func loop(_ layer: CALayer, _ key: String, _ values: [Any]) {
            guard !still else { return }
            let film = CAKeyframeAnimation(keyPath: key)
            (film.values, film.duration, film.repeatCount) = (values, round, .infinity)
            film.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            layer.add(film, forKey: "swing")
        }
        for (at, bottom) in post ? [(posts[0], 706.0), (posts[2], 792)] : [(posts[2], 792)] {
            let wood = CAGradientLayer()
            wood.frame = CGRect(x: at.x - 2.5, y: at.y - 5, width: 5, height: bottom - at.y + 5)
            wood.colors = [cgColor("#2c2119"), cgColor("#7a5434")]
            (wood.startPoint, wood.endPoint, wood.cornerRadius) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5), 2)
            whole.addSublayer(wood)
        }
        var lit = 0
        for n in 0..<2 {
            let wire = CAShapeLayer(), shapes = (0...frames).map { cord(posts[n], posts[n + 1], sags[n], Double($0) / Double(frames)) }
            wire.path = line(shapes[0])
            (wire.fillColor, wire.strokeColor, wire.lineWidth) = (nil, cgColor("#141214", 0.95), 1.6)
            loop(wire, "path", shapes.map(line))
            whole.addSublayer(wire)
            for i in stride(from: 2, to: 24, by: 3) {
                let bulb = CALayer()
                bulb.bounds = CGRect(x: 0, y: 0, width: 92, height: 92)
                bulb.contents = Pictures.bulb
                bulb.position = CGPoint(x: shapes[0][i].x, y: shapes[0][i].y + 9)
                loop(bulb, "position", shapes.map { NSValue(point: CGPoint(x: $0[i].x, y: $0[i].y + 9)) })
                let on = CABasicAnimation(keyPath: "opacity") // one after the other
                (on.fromValue, on.duration, on.beginTime, on.fillMode) = (0, 0.25, CACurrentMediaTime() + 1 + Double(lit) * 0.05, .backwards)
                if !still { bulb.add(on, forKey: "on") }
                lit += 1
                whole.addSublayer(bulb)
            }
        }
        return whole
    }

    /// Fog that lies low: thick at the ground, gone a little above it, and on its way with the wind.
    static func fog(_ thick: Double, wind: Double) -> CALayer {
        let whole = CALayer(), edge = CAGradientLayer()
        whole.frame = CGRect(x: 0, y: 470, width: 1440, height: 330)
        edge.frame = whole.bounds
        edge.colors = [0, 0.12, 0.45, 1, 0.5].map { CGColor(gray: 0, alpha: $0) } // the way air thins with height
        edge.locations = [0, 0.3, 0.55, 0.85, 1]
        whole.mask = edge
        whole.opacity = Float(thick)
        for n in 0..<3 {
            let bank = CALayer()
            bank.frame = CGRect(x: Double(n) * 1400, y: 40, width: 1400, height: 290)
            bank.contents = Pictures.cloud("cloud2")
            let go = CABasicAnimation(keyPath: "position.x")
            (go.byValue, go.duration, go.repeatCount) = (-1400, 1400 / (9 + wind * 150), .infinity)
            go.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            bank.add(go, forKey: "go")
            whole.addSublayer(bank)
        }
        return whole
    }

    /// What's in the air: snow or rain when it falls, or the season's own.
    static func air(_ air: Camp.Air, _ year: Year, dark: Bool, wind: Double) -> CALayer? {
        let gust = Float(wind)
        switch air {
        case .snow: return Flurry([Pictures.flake], [.init(count: 420, size: 5, speed: 70 + gust * 90, alpha: 0.75, drift: 14 + gust * 330, sway: 12), .init(count: 110, size: 10, speed: 130 + gust * 120, alpha: 0.9, drift: 24 + gust * 520, sway: 18)])
        case .rain: return Flurry([Pictures.streak], [.init(count: 260, size: 2, speed: 1150, alpha: 0.3, drift: 0, sway: 0), .init(count: 90, size: 3, speed: 1500, alpha: 0.42, drift: 0, sway: 0)])
        default: break
        }
        let all = CGRect(origin: .zero, size: Stage.size)
        switch year {
        case .winter: return nil
        case .spring: return Festive.air(.spring, all)
        case .autumn: return Festive.air(.thanksgiving, all)
        case .summer:
            guard dark else { return nil }
            let whole = CALayer()
            for _ in 0..<26 {
                let fly = CALayer(), x = Double.random(in: 40...1400), y = Double.random(in: 560...840), path = CGMutablePath(), far = Double.random(in: 30...70), high = Double.random(in: 10...26)
                fly.bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
                fly.contents = Pictures.firefly
                fly.opacity = 0
                path.move(to: CGPoint(x: x, y: y))
                path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x + far, y: y - high * 2), control2: CGPoint(x: x - far, y: y - high))
                let roam = CAKeyframeAnimation(keyPath: "position"), glow = CAKeyframeAnimation(keyPath: "opacity")
                (roam.path, roam.duration, roam.repeatCount) = (path, .random(in: 9...18), .infinity)
                (glow.values, glow.keyTimes, glow.duration, glow.repeatCount) = ([0, 0, 1, 0, 0], [0, 0.3, 0.42, 0.6, 1], .random(in: 3...6.5), .infinity)
                for film in [roam, glow] { film.timeOffset = .random(in: 0...9); film.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30) }
                fly.add(roam, forKey: "roam")
                fly.add(glow, forKey: "glow")
                whole.addSublayer(fly)
            }
            return whole
        }
    }

    /// A little snow thrown up where something lands or a paw digs in.
    static func puff(_ on: CALayer, _ at: CGPoint, _ count: Int, _ force: Double) {
        for _ in 0..<count {
            let bit = CALayer(), size = Double.random(in: 2...6), turn = -Double.pi * .random(in: 0.05...0.95), hard = force * .random(in: 0.35...1.3), seconds = Double.random(in: 0.5...1)
            bit.frame = CGRect(x: at.x - size / 2, y: at.y - size / 2, width: size, height: size)
            bit.contents = Pictures.flake
            bit.opacity = 0
            bit.zPosition = 3
            on.addSublayer(bit)
            let go = CAKeyframeAnimation(keyPath: "position"), fade = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
            go.values = (0...10).map { let t = Double($0) / 10 * seconds; return NSValue(point: CGPoint(x: at.x + cos(turn) * hard * t, y: at.y + sin(turn) * hard * 1.1 * t + 210 * t * t)) }
            (fade.fromValue, fade.toValue) = (0.9, 0)
            (both.animations, both.duration) = ([go, fade], seconds)
            for film in [go, fade] { film.duration = seconds }
            bit.add(both, forKey: "puff")
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { bit.removeFromSuperlayer() }
        }
    }

    /// Something thrown: along an arc, turning, growing or shrinking on the way.
    static func fly(_ thing: CALayer, from: CGPoint, to: CGPoint, rise: Double, seconds: Double, sizes: (Double, Double) = (1, 1), turns: Double = 0, then: @escaping () -> Void) {
        let steps = 24, go = CAKeyframeAnimation(keyPath: "position"), grow = CAKeyframeAnimation(keyPath: "transform"), both = CAAnimationGroup(), parts = (0...steps).map { Double($0) / Double(steps) }
        go.values = parts.map { u in NSValue(point: CGPoint(x: from.x + (to.x - from.x) * u, y: from.y + (to.y - from.y) * u * u - u * (1 - u) * rise * 4)) }
        grow.values = parts.map { u in
            let size = sizes.0 + (sizes.1 - sizes.0) * u * u
            return NSValue(caTransform3D: CATransform3DRotate(CATransform3DMakeScale(size, size, 1), turns * 2 * .pi * u, 0, 0, 1))
        }
        for film in [go, grow] { film.duration = seconds }
        (both.animations, both.duration) = ([go, grow], seconds)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        thing.position = to
        thing.transform = CATransform3DMakeScale(sizes.1, sizes.1, 1)
        thing.add(both, forKey: "fly")
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak thing] in if thing?.superlayer != nil { then() } }
    }

    /// Snow on the glass. It sticks for a moment and slides down.
    static func splat(_ on: CALayer, _ at: CGPoint) {
        let snow = CALayer()
        snow.bounds = CGRect(x: 0, y: 0, width: 340, height: 340)
        snow.position = at
        snow.contents = Pictures.splat()
        snow.opacity = 0
        snow.zPosition = 5
        on.addSublayer(snow)
        let hit = CABasicAnimation(keyPath: "transform.scale"), fade = CAKeyframeAnimation(keyPath: "opacity"), slide = CAKeyframeAnimation(keyPath: "position.y"), all = CAAnimationGroup()
        (hit.fromValue, hit.toValue, hit.duration) = (0.6, 1, 0.07)
        (fade.values, fade.keyTimes, fade.duration) = ([1, 1, 0], [0, 0.55, 1], 3.6)
        slide.values = (0...18).map { at.y + pow(max(Double($0) / 5 - 0.4, 0), 1.7) * 13 }
        slide.duration = 3.6
        (all.animations, all.duration) = ([hit, fade, slide], 3.6)
        snow.add(all, forKey: "slide")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) { snow.removeFromSuperlayer() }
    }

    /// Footprints. Wind and new snow cover them.
    static func print(_ on: CALayer, _ at: CGPoint, paw: Bool, wind: Double, snowing: Bool) {
        let mark = CALayer(), size = paw ? 0.45 : 1.0, fade = CABasicAnimation(keyPath: "opacity"), seconds = 1 / (0.004 + wind * 0.05 + (snowing ? 0.05 : 0))
        mark.bounds = CGRect(x: 0, y: 0, width: 40 * size, height: 16 * size)
        mark.position = at
        mark.contents = Pictures.footprint
        mark.opacity = 0
        on.addSublayer(mark)
        (fade.fromValue, fade.toValue, fade.duration) = (0.95, 0, seconds)
        mark.add(fade, forKey: "cover")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak mark] in mark?.removeFromSuperlayer() }
    }
}

// MARK: Small pictures

extension Pictures {
    private static func draw(_ wide: Int, _ high: Int, _ paint: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        paint(c)
        return c.makeImage()
    }
    private static func soft(_ c: CGContext, _ at: CGPoint, _ far: Double, _ stops: [(Double, CGColor)]) {
        guard let light = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) }) else { return }
        c.drawRadialGradient(light, startCenter: at, startRadius: 0, endCenter: at, endRadius: far, options: [])
    }
    static let bulb = draw(184, 184) { c in
        soft(c, CGPoint(x: 92, y: 92), 92, [(0, cgColor("#ffc46e", 0.55)), (0.16, cgColor("#ffaa50", 0.2)), (1, cgColor("#ff963c", 0))])
        c.setFillColor(cgColor("#ffeccb"))
        c.fillEllipse(in: CGRect(x: 85, y: 82, width: 14, height: 20))
    }
    static let firefly = draw(44, 44) { c in soft(c, CGPoint(x: 22, y: 22), 22, [(0, cgColor("#f4ffb8")), (0.2, cgColor("#c8f05a", 0.5)), (1, cgColor("#b4e646", 0))]) }
    static let streak = draw(6, 100) { c in
        guard let light = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [cgColor("#dde8f5", 0.9), cgColor("#dde8f5", 0)] as CFArray, locations: nil) else { return }
        c.drawLinearGradient(light, start: .zero, end: CGPoint(x: 0, y: 100), options: [])
    }
    static let snowball = draw(216, 216) { c in
        c.addEllipse(in: CGRect(x: 6, y: 6, width: 204, height: 204))
        c.clip()
        c.setFillColor(cgColor("#7f91b2"))
        c.fill(CGRect(x: 0, y: 0, width: 216, height: 216))
        soft(c, CGPoint(x: 74, y: 148), 150, [(0, cgColor("#fbfdff")), (0.55, cgColor("#cfdaec")), (1, cgColor("#7f91b2"))])
        for _ in 0..<500 {
            c.setFillColor(Bool.random() ? cgColor("#ffffff", 0.22) : cgColor("#6f82a6", 0.16))
            let size = Double.random(in: 2...9)
            c.fillEllipse(in: CGRect(x: .random(in: 0...210), y: .random(in: 0...210), width: size, height: size))
        }
    }
    static let stick = draw(116, 36) { c in
        c.setLineCap(.round)
        for (color, wide, down) in [("#4a3019", 9.0, 0.0), ("#b78a58", 4.5, 1.8)] {
            c.setStrokeColor(cgColor(color))
            c.setLineWidth(wide)
            c.move(to: CGPoint(x: 12, y: 14 + down))
            c.addQuadCurve(to: CGPoint(x: 104, y: 16 + down), control: CGPoint(x: 58, y: 22 + down))
            c.strokePath()
            c.setLineWidth(wide * 0.6)
            c.move(to: CGPoint(x: 70, y: 18 + down))
            c.addLine(to: CGPoint(x: 84, y: 31))
            c.strokePath()
        }
    }
    static let footprint = draw(120, 48) { c in
        c.translateBy(x: 0, y: 48)
        c.scaleBy(x: 3, y: -3)
        for (color, area) in [(cgColor("#cedcf4", 0.2), CGRect(x: 8, y: 9.6, width: 27, height: 4)), (cgColor("#0c1428", 0.5), CGRect(x: 7, y: 4, width: 26, height: 7.4)), (cgColor("#0c1428", 0.4), CGRect(x: 4, y: 4.6, width: 10, height: 6.4))] {
            c.setFillColor(color)
            c.fillEllipse(in: area)
        }
    }
    /// Never the same twice.
    static func splat() -> CGImage? {
        draw(340, 340) { c in
            let lobes = Double.random(in: 0...6)
            func bits(_ count: Int, _ color: (Double) -> CGColor, _ sizes: ClosedRange<Double>, _ press: Double) {
                for _ in 0..<count {
                    let turn = Double.random(in: 0...(2 * .pi)), far = pow(.random(in: 0...1), press), reach = 1 + 0.35 * sin(turn * 5 + lobes) + 0.2 * sin(turn * 11), size = Double.random(in: sizes) * (1 - 0.75 * far)
                    c.setFillColor(color(far))
                    c.fillEllipse(in: CGRect(x: 170 + cos(turn) * far * 118 * reach - size, y: 170 + sin(turn) * far * 100 * reach - size, width: size * 2, height: size * 2 * .random(in: 0.7...1.1)))
                }
            }
            bits(150, { _ in cgColor("#8ca0c4", 0.5) }, 6...26, 0.9)
            bits(330, { cgColor("#ecf3fc", 0.75 - 0.3 * $0) }, 6...22, 1.15)
            bits(420, { _ in cgColor("#ffffff", .random(in: 0.25...0.85)) }, 1.4...5, 0.75)
            bits(160, { _ in cgColor("#96aacc", 0.35) }, 1...4, 1)
        }
    }
}

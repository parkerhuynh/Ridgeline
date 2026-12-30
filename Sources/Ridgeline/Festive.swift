import AppKit
import RidgelineCore

/// What the mountain wears on its special days. Core Animation copies one small drawing on the graphics chip for every petal, leaf and light.
enum Festive {
    /// In the sky, so the peak stands in front of it.
    static func sky(_ season: Season, _ frame: CGRect) -> CALayer? {
        let whole = CALayer()
        whole.frame = frame
        switch season {
        case .lunar:
            // Paper lanterns let go from the valley, the near ones larger and faster.
            for (rate, size, speed) in [(0.5, 0.2, 13.0), (0.28, 0.36, 19), (0.12, 0.62, 27)] {
                let cell = CAEmitterCell()
                cell.contents = lantern
                cell.birthRate = Float(rate)
                cell.lifetime = Float(820 / speed)
                cell.velocity = speed
                cell.velocityRange = speed * 0.25
                cell.emissionLongitude = -.pi / 2
                cell.emissionRange = 0.3
                cell.xAcceleration = 0.12
                cell.scale = size
                cell.scaleRange = size * 0.25
                cell.scaleSpeed = -size * speed / 2600
                cell.alphaSpeed = Float(-speed / 1100)
                whole.addSublayer(cloud([cell], from: CGPoint(x: 720, y: 700), wide: 1300))
            }
        case .halloween:
            let moon = CALayer()
            moon.frame = CGRect(x: 760, y: 90, width: 236, height: 236)
            moon.contents = orangeMoon
            whole.addSublayer(moon)
            for n in 0..<9 { whole.addSublayer(bat(n)) }
        default: return nil
        }
        return whole
    }

    /// In front of everything.
    static func air(_ season: Season, _ frame: CGRect) -> CALayer? {
        func fall(_ pictures: [CGImage?], _ rate: Double, _ size: Double, _ speed: Double, drift: Double) -> CALayer {
            let cells = pictures.flatMap { picture in
                [(1.0, 1.0), (0.45, 1.7)].map { much, near -> CAEmitterCell in
                    let cell = CAEmitterCell()
                    cell.contents = picture
                    cell.birthRate = Float(rate * much)
                    cell.lifetime = Float(1300 / (speed * near))
                    cell.velocity = speed * near
                    cell.velocityRange = speed * 0.4
                    cell.emissionLongitude = .pi / 2 - 0.5
                    cell.emissionRange = 0.5
                    cell.xAcceleration = drift
                    cell.spin = 0.7
                    cell.spinRange = 2.4
                    cell.scale = size * near
                    cell.scaleRange = size * 0.5
                    cell.alphaRange = 0.25
                    return cell
                }
            }
            return cloud(cells, from: CGPoint(x: 560, y: -40), wide: 1900)
        }
        switch season {
        case .valentine: return fall([petal("#d6374a", "#7c0f22"), petal("#e8707c", "#a02a3d")], 0.8, 0.3, 42, drift: 1.4)
        case .spring: return fall([petal("#fbe6ec", "#e4a9bb"), petal("#fff6f7", "#f0c9d3")], 1.5, 0.2, 34, drift: 1.6)
        case .thanksgiving: return fall([leaf("#c8662a", "#7c3212"), leaf("#d89a34", "#8f5716"), leaf("#a83a24", "#5c1a10")], 0.55, 0.36, 48, drift: 2)
        case .christmas, .diwali:
            let whole = CALayer()
            whole.frame = frame
            string(on: whole, colors: season == .diwali ? ["#ffb347"] : ["#ff5e4d", "#ffd27a", "#6fd38a", "#7db4ff", "#ffe9c4"], every: season == .diwali ? 34 : 24, lamps: season == .diwali)
            return whole
        default: return nil
        }
    }

    private static func cloud(_ cells: [CAEmitterCell], from: CGPoint, wide: Double) -> CAEmitterLayer {
        let all = CAEmitterLayer()
        all.frame = CGRect(origin: .zero, size: Stage.size)
        all.emitterShape = .line
        all.emitterPosition = from
        all.emitterSize = CGSize(width: wide, height: 1)
        all.emitterCells = cells
        all.beginTime = CACurrentMediaTime() - 30 // it began a while ago
        return all
    }

    /// Small bulbs on a wire that sags between posts, or clay lamps standing in the snow.
    private static func string(on whole: CALayer, colors: [String], every: Double, lamps: Bool) {
        let wire = CGMutablePath(), post = 144.0
        var n = 0
        for x in stride(from: 0.0, through: Double(Stage.size.width), by: 4) {
            let along = x.truncatingRemainder(dividingBy: post) / post, start = x - along * post
            let y = lamps ? ridgeY(x) : ridgeY(start) + (ridgeY(min(start + post, 1440)) - ridgeY(start)) * along - 13 + 26 * along * (1 - along)
            if !lamps { x == 0 ? wire.move(to: CGPoint(x: x, y: y)) : wire.addLine(to: CGPoint(x: x, y: y)) }
            guard x.truncatingRemainder(dividingBy: every) < 4, x > 4 else { continue }
            let color = colors[n % colors.count], light = CALayer()
            n += 1
            light.frame = CGRect(x: x - 15, y: y - 15, width: 30, height: 30)
            light.contents = glow(color)
            whole.addSublayer(light)
            let flicker = CAKeyframeAnimation(keyPath: "opacity")
            flicker.values = lamps ? [0.9, 0.65, 1, 0.75, 0.95, 0.9] : [1, 1, 0.45, 1]
            flicker.duration = lamps ? .random(in: 1.1...1.9) : .random(in: 3...7)
            flicker.repeatCount = .infinity
            flicker.beginTime = CACurrentMediaTime() - .random(in: 0...5)
            light.add(flicker, forKey: "flicker")
        }
        guard !lamps else { return }
        let line = CAShapeLayer()
        line.path = wire
        line.fillColor = nil
        line.strokeColor = cgColor("#0a0f14", 0.8)
        line.lineWidth = 0.8
        whole.insertSublayer(line, at: 0)
    }

    private static func bat(_ n: Int) -> CALayer {
        let body = CAShapeLayer(), size = Double.random(in: 0.5...1.25)
        func wings(_ lift: Double) -> CGPath {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: -3))
            for side in [1.0, -1.0] {
                p.move(to: CGPoint(x: 0, y: -3))
                p.addQuadCurve(to: CGPoint(x: side * 11, y: -4 - lift), control: CGPoint(x: side * 5, y: -6 - lift * 0.3))
                p.addQuadCurve(to: CGPoint(x: side * 24, y: 1 - lift * 1.5), control: CGPoint(x: side * 19, y: -7 - lift * 1.5))
                p.addQuadCurve(to: CGPoint(x: side * 15, y: 4 - lift * 0.8), control: CGPoint(x: side * 18, y: -lift))
                p.addQuadCurve(to: CGPoint(x: side * 7, y: 5 - lift * 0.4), control: CGPoint(x: side * 10, y: 1 - lift * 0.5))
                p.addQuadCurve(to: CGPoint(x: 0, y: 6), control: CGPoint(x: side * 3, y: 2))
                p.closeSubpath()
            }
            p.addEllipse(in: CGRect(x: -2.4, y: -6, width: 4.8, height: 12))
            p.addLines(between: [CGPoint(x: -2.2, y: -4), CGPoint(x: -1.8, y: -8.5), CGPoint(x: 0, y: -5.5), CGPoint(x: 1.8, y: -8.5), CGPoint(x: 2.2, y: -4)])
            return p
        }
        body.fillColor = cgColor("#07080c")
        body.path = wings(0)
        body.transform = CATransform3DMakeScale(size, size, 1)
        let flap = CAKeyframeAnimation(keyPath: "path")
        flap.values = [wings(9), wings(2), wings(-7), wings(2), wings(9)]
        flap.duration = .random(in: 0.26...0.4)
        flap.repeatCount = .infinity
        body.add(flap, forKey: "flap")
        // Each wanders its own way across, and a while passes before it comes back.
        let left = n % 2 == 0, path = CGMutablePath(), high = Double.random(in: 90...330)
        path.move(to: CGPoint(x: left ? -60 : 1500, y: high))
        path.addCurve(to: CGPoint(x: left ? 1500 : -60, y: high - .random(in: 20...90)), control1: CGPoint(x: left ? 420 : 1020, y: high + .random(in: -190...120)), control2: CGPoint(x: left ? 980 : 460, y: high + .random(in: -130...190)))
        let go = CAKeyframeAnimation(keyPath: "position")
        go.path = path
        go.calculationMode = .paced
        go.duration = .random(in: 13...22) / size.squareRoot()
        let all = CAAnimationGroup()
        all.animations = [go]
        all.duration = go.duration + .random(in: 2...10)
        all.repeatCount = .infinity
        all.beginTime = CACurrentMediaTime() - .random(in: 0...14)
        body.position = CGPoint(x: -100, y: -100)
        body.add(all, forKey: "go")
        return body
    }

    // MARK: Drawings

    private static func draw(_ wide: Int, _ high: Int, _ paint: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        paint(c)
        return c.makeImage()
    }
    private static func shade(_ colors: [CGColor], _ at: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: at)! }

    private static func petal(_ light: String, _ dark: String) -> CGImage? {
        draw(72, 72) { c in
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 36, y: 6))
            p.addCurve(to: CGPoint(x: 31, y: 64), control1: CGPoint(x: 2, y: 20), control2: CGPoint(x: 8, y: 58))
            p.addQuadCurve(to: CGPoint(x: 41, y: 64), control: CGPoint(x: 36, y: 58)) // the notch at its tip
            p.addCurve(to: CGPoint(x: 36, y: 6), control1: CGPoint(x: 66, y: 56), control2: CGPoint(x: 68, y: 20))
            c.addPath(p); c.clip()
            c.drawRadialGradient(shade([cgColor(light), cgColor(dark)], [0.15, 1]), startCenter: CGPoint(x: 28, y: 46), startRadius: 0, endCenter: CGPoint(x: 36, y: 30), endRadius: 46, options: .drawsAfterEndLocation)
            c.setStrokeColor(cgColor(dark, 0.3)); c.setLineWidth(0.8)
            for x in [20.0, 28, 36, 44, 52] { c.move(to: CGPoint(x: 36, y: 6)); c.addQuadCurve(to: CGPoint(x: x, y: 58), control: CGPoint(x: (x + 36) / 2 + (x - 36) * 0.4, y: 26)) }
            c.strokePath()
        }
    }
    private static func leaf(_ light: String, _ dark: String) -> CGImage? {
        draw(96, 96) { c in
            // A maple's five points, one half mirrored.
            let half = [(48.0, 92.0), (54, 74), (62, 80), (60, 62), (80, 72), (77, 60), (92, 54), (72, 42), (76, 30), (56, 34), (49, 26)]
            let p = CGMutablePath()
            p.move(to: CGPoint(x: half[0].0, y: half[0].1))
            for (x, y) in half.dropFirst() { p.addLine(to: CGPoint(x: x, y: y)) }
            for (x, y) in half.dropFirst().reversed() { p.addLine(to: CGPoint(x: 96 - x, y: y)) }
            p.closeSubpath()
            c.saveGState(); c.addPath(p); c.clip()
            c.drawLinearGradient(shade([cgColor(light), cgColor(dark)], [0, 1]), start: CGPoint(x: 30, y: 88), end: CGPoint(x: 66, y: 24), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
            c.setStrokeColor(cgColor(dark, 0.7)); c.setLineWidth(1.2)
            for (x, y) in [(48.0, 88.0), (76, 68), (88, 54), (20, 68), (8, 54), (70, 34), (26, 34)] { c.move(to: CGPoint(x: 48, y: 28)); c.addLine(to: CGPoint(x: x, y: y)) }
            c.strokePath(); c.restoreGState()
            c.setStrokeColor(cgColor(dark)); c.setLineWidth(2)
            c.move(to: CGPoint(x: 48, y: 30)); c.addQuadCurve(to: CGPoint(x: 42, y: 4), control: CGPoint(x: 48, y: 14)); c.strokePath()
        }
    }
    private static let lantern: CGImage? = draw(120, 140) { c in
        let warm = [cgColor("#ff9a3c", 0.5), cgColor("#ff7a2c", 0.14), cgColor("#ff6a20", 0)]
        c.drawRadialGradient(shade(warm, [0, 0.5, 1]), startCenter: CGPoint(x: 60, y: 66), startRadius: 0, endCenter: CGPoint(x: 60, y: 66), endRadius: 60, options: [])
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 46, y: 42))
        p.addCurve(to: CGPoint(x: 60, y: 102), control1: CGPoint(x: 26, y: 78), control2: CGPoint(x: 38, y: 102))
        p.addCurve(to: CGPoint(x: 74, y: 42), control1: CGPoint(x: 82, y: 102), control2: CGPoint(x: 94, y: 78))
        p.closeSubpath()
        c.saveGState(); c.addPath(p); c.clip()
        c.drawLinearGradient(shade([cgColor("#fff0c0"), cgColor("#ffab4a"), cgColor("#d8481e"), cgColor("#8c2413")], [0, 0.25, 0.7, 1]), start: CGPoint(x: 60, y: 40), end: CGPoint(x: 60, y: 102), options: [])
        c.setStrokeColor(cgColor("#7a2010", 0.35)); c.setLineWidth(1)
        for x in [44.0, 52, 60, 68, 76] { c.move(to: CGPoint(x: 60 + (x - 60) * 0.7, y: 42)); c.addQuadCurve(to: CGPoint(x: 60, y: 102), control: CGPoint(x: 60 + (x - 60) * 1.8, y: 80)) }
        c.strokePath(); c.restoreGState()
    }
    private static func glow(_ color: String) -> CGImage? {
        draw(60, 60) { c in
            c.drawRadialGradient(shade([.white, cgColor(color), cgColor(color, 0.28), cgColor(color, 0)], [0, 0.09, 0.2, 1]), startCenter: CGPoint(x: 30, y: 30), startRadius: 0, endCenter: CGPoint(x: 30, y: 30), endRadius: 30, options: [])
        }
    }
    private static let orangeMoon: CGImage? = draw(472, 472) { c in
        let mid = CGPoint(x: 236, y: 236)
        c.drawRadialGradient(shade([cgColor("#ff9a4a", 0.5), cgColor("#ff8a3a", 0.12), cgColor("#ff7a2a", 0)], [0.55, 0.7, 1]), startCenter: mid, startRadius: 0, endCenter: mid, endRadius: 236, options: [])
        c.addEllipse(in: CGRect(x: 100, y: 100, width: 272, height: 272)); c.clip()
        c.drawRadialGradient(shade([cgColor("#ffd9a0"), cgColor("#f2a35a"), cgColor("#b85f28")], [0, 0.65, 1]), startCenter: CGPoint(x: 205, y: 268), startRadius: 0, endCenter: mid, endRadius: 140, options: .drawsAfterEndLocation)
        for (x, y, r, a) in [(190.0, 280.0, 46.0, 0.22), (250, 300, 34, 0.18), (280, 230, 52, 0.2), (210, 210, 30, 0.14), (250, 170, 40, 0.16), (165, 225, 24, 0.12), (310, 290, 20, 0.12)] {
            c.drawRadialGradient(shade([cgColor("#7a3c16", a), cgColor("#7a3c16", a * 0.7), cgColor("#7a3c16", 0)], [0, 0.6, 1]), startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
        }
    }
}

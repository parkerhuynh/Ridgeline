import AppKit
import Metal
import RidgelineCore
import SwiftUI

/// What the real world outside is doing to the mountain, kept up by the app and read by everything drawn on it.
enum Outside {
    /// 0 is still air, 1 is a gale.
    static var wind = 0.0
    /// Cold enough to shiver.
    static var cold = false
    /// Below the equator, where the seasons are the other way around.
    static var south = false
    /// The color of the sun as it goes down, while it does.
    static var evening: NSColor?
    /// What's left of the battery, for the fire. 1 on a Mac without one.
    static var fuel = 1.0

    /// `part` runs from an hour before sunset to when the light leaves the summit.
    static func color(_ part: Double) -> NSColor {
        let c = blend([(0, [255, 240, 214]), (0.45, [255, 214, 158]), (0.8, [255, 178, 134]), (1, [232, 178, 190])], part)
        return NSColor(srgbRed: c[0] / 255, green: c[1] / 255, blue: c[2] / 255, alpha: 1)
    }
    /// The accent color, or the evening's while there is one.
    static func accent(_ hex: String) -> Color { Color(nsColor: evening ?? NSColor(hex: hex)) }
}

/// The sky tonight, drawn once a minute from the real places of 3,000 stars.
final class NightSky {
    struct Spot: Equatable { var lat = 40.0, lon = 0.0 }
    static let heavens = Heavens((try? String(contentsOf: Pictures.folder.appendingPathComponent("stars.txt"), encoding: .utf8)) ?? "")
    static let size = CGSize(width: 1440, height: 680)
    let layer = CALayer()
    private let stars = CALayer(), lines = CAShapeLayer(), name = CATextLayer(), spot: Spot, sharp: CGFloat, open: Double
    private var minute = -1, turn = 0.0, shown: String?

    init(_ spot: Spot, clear: Double, sharp: CGFloat, open: Double = 0) {
        (self.spot, self.sharp, self.open) = (spot, min(max(sharp, 0.5), 3), open)
        layer.frame = CGRect(origin: .zero, size: Self.size)
        stars.frame = layer.bounds
        stars.opacity = Float(clear)
        lines.frame = layer.bounds
        lines.fillColor = nil
        lines.strokeColor = cgColor("#bed2f5", 0.6)
        lines.lineWidth = 1
        lines.contentsScale = self.sharp
        name.font = NSFont.systemFont(ofSize: 15, weight: .medium)
        name.fontSize = 15
        name.alignmentMode = .center
        name.contentsScale = self.sharp
        name.foregroundColor = cgColor("#e9edf3")
        for part in [lines, name] { part.opacity = 0 }
        [stars, lines, name].forEach(layer.addSublayer)
        turnTo(Date())
    }

    /// Safe to call often.
    func turnTo(_ now: Date) {
        let next = Int(now.timeIntervalSince1970 / 60)
        guard next != minute else { return }
        minute = next
        turn = Heavens.sidereal(now, longitude: spot.lon)
        let wide = Int(Self.size.width * sharp), tall = Int(Self.size.height * sharp)
        guard let pen = CGContext(data: nil, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        pen.translateBy(x: 0, y: CGFloat(tall))
        pen.scaleBy(x: sharp, y: -sharp)
        for star in Self.heavens.stars {
            guard let at = Heavens.place(ra: star.ra, de: star.de, sidereal: turn, latitude: spot.lat), at.x > -20, at.x < 1460, at.y > -20, at.y < 680 else { continue }
            let r = max(0.45, 2.3 - star.bright * 0.38), alpha = min(1, 1.2 - star.bright * 0.17)
            let color = star.tint > 1.2 ? "#ffd6b0" : star.tint > 0.6 ? "#fff0dc" : star.tint < 0 ? "#c4d6ff" : "#ecf2ff"
            if star.bright < 1.6, let glow = CGGradient(colorsSpace: nil, colors: [cgColor(color, 0.32), cgColor(color, 0)] as CFArray, locations: [0, 1]) { pen.drawRadialGradient(glow, startCenter: at, startRadius: 0, endCenter: at, endRadius: r * 6, options: []) }
            pen.setFillColor(cgColor(color, alpha))
            pen.fillEllipse(in: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stars.contents = pen.makeImage()
        CATransaction.commit()
        if let shown { self.shown = nil; draw(shown) }
    }

    /// Joins up the constellation nearest to a point on the picture, and names it.
    func look(_ point: CGPoint?) {
        var best: String?, near = 34.0
        if let point {
            for figure in Self.heavens.figures { for line in figure.lines {
                let dots = line.map { Heavens.place(ra: $0.ra, de: $0.de, sidereal: turn, latitude: spot.lat) }
                for case let (a?, b?) in zip(dots, dots.dropFirst()) {
                    let dx = b.x - a.x, dy = b.y - a.y, t = max(0, min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / max(dx * dx + dy * dy, 1))), far = hypot(a.x + t * dx - point.x, a.y + t * dy - point.y)
                    if far < near { (near, best) = (far, figure.name) }
                }
            } }
        }
        draw(best)
    }

    private func draw(_ next: String?) {
        guard next != shown else { return }
        shown = next
        if let next, let figure = Self.heavens.figures.first(where: { $0.name == next }) {
            let path = CGMutablePath()
            var across = [CGFloat](), low = CGFloat(0)
            for line in figure.lines {
                let dots = line.map { Heavens.place(ra: $0.ra, de: $0.de, sidereal: turn, latitude: spot.lat) }
                across += dots.compactMap { $0?.x }
                low = max(low, dots.compactMap { $0?.y }.max() ?? 0)
                for case let (a?, b?) in zip(dots, dots.dropFirst()) { // each line stops short of its stars
                    let gap = min(0.4, 6 / max(hypot(b.x - a.x, b.y - a.y), 1))
                    path.move(to: CGPoint(x: a.x + (b.x - a.x) * gap, y: a.y + (b.y - a.y) * gap))
                    path.addLine(to: CGPoint(x: b.x - (b.x - a.x) * gap, y: b.y - (b.y - a.y) * gap))
                }
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            lines.path = path
            name.string = next
            name.frame = CGRect(x: min(max(across.reduce(0, +) / CGFloat(max(across.count, 1)), 100), 1340) - 100, y: max(min(low, 560) + 12, open), width: 200, height: 20)
            CATransaction.commit()
        }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.3)
        for part in [lines, name] { part.opacity = next == nil ? 0 : 1 }
        CATransaction.commit()
    }
}

/// The sunlit part of the mountain while the sun goes down. Its lower edge climbs until only the summit is left.
final class LastLight {
    let layer = CALayer()
    private let edge = CAGradientLayer(), peak: Peak, frame: CGRect
    private var step = -1, part = -1.0
    init(_ peak: Peak, _ frame: CGRect) {
        (self.peak, self.frame) = (peak, frame)
        layer.frame = frame
        layer.contentsGravity = .resizeAspectFill
        layer.masksToBounds = true
        edge.colors = [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0)]
        edge.frame = frame
        layer.mask = edge
        layer.opacity = 0
    }
    func climb(_ next: Double?) {
        let next = next ?? 1
        guard abs(next - part) > 0.002 else { return }
        part = next
        let top = peak.edge.min() ?? 200
        let y = blend([(0, [900]), (0.32, [690]), (0.75, [top + (520 - top) * 0.45]), (0.93, [top + 24]), (1, [top - 60])], next)[0]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edge.startPoint = CGPoint(x: 0.5, y: (y - 70) / 900)
        edge.endPoint = CGPoint(x: 0.42, y: (y + 60) / 900)
        layer.opacity = Float(blend([(0, [0.2]), (0.35, [0.85]), (0.9, [1]), (1, [0])], next)[0])
        if Int(next * 6) != step { step = Int(next * 6); let color = Outside.color(next); layer.contents = Pictures.art("sunlit \(peak) \(color)") { Pictures.sunlit(peak, color) } }
        CATransaction.commit()
    }
}

/// A thin column of smoke over the fire that leans with the wind.
final class Smoke: Live {
    private struct Air { var size: SIMD2<Float>, time: Float, wind: Float }
    private static let look = style(source, "puff", "haze")
    init?(wide: CGFloat) {
        guard Self.look != nil else { return nil }
        super.init(CGRect(x: -wide * 9, y: -wide * 13, width: wide * 18, height: wide * 13), sharp: 1)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }
    override func paint(_ brush: MTLRenderCommandEncoder, _ time: Float) {
        guard let look = Self.look else { return }
        var air = Air(size: SIMD2(18, 13), time: time, wind: Float(Outside.wind))
        brush.setRenderPipelineState(look)
        brush.setVertexBytes(&air, length: MemoryLayout<Air>.stride, index: 0)
        brush.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 26)
    }
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Air { float2 size; float time, wind; };
    struct One { float4 at [[position]]; float2 uv; float light; };
    vertex One puff(uint corner [[vertex_id]], uint i [[instance_id]], constant Air &a [[buffer(0)]]) {
        float t = fract(a.time / 7.5 + i / 26.0), luck = fract(sin(i * 12.99) * 43758.5);
        // The wind catches the smoke more the higher it gets.
        float up = 1.2 + t * (10.5 - 6.0 * a.wind), side = -(0.5 + 7.5 * a.wind) * pow(t, 1.4) + sin(a.time * 0.5 + t * 5 + luck * 2) * 0.55 * t;
        One o;
        o.uv = float2(corner & 1, corner >> 1) * 2 - 1;
        float2 p = float2(side + (luck - 0.5) * 0.5, up) + o.uv * (0.45 + 1.9 * t);
        o.at = float4(p.x / a.size.x * 2, p.y / a.size.y * 2 - 1, 0, 1);
        o.light = smoothstep(0.0, 0.12, t) * pow(1 - t, 1.6) * 0.085;
        return o;
    }
    fragment float4 haze(One o [[stage_in]]) {
        float a = pow(saturate(1 - dot(o.uv, o.uv)), 1.5) * o.light;
        return float4(float3(0.62, 0.64, 0.7) * a, a);
    }
    """
}

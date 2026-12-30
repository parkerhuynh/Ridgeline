import CoreGraphics
import Foundation

/// macOS draws dark app icons as a picture on a grey tile. This leaves only the picture.
/// `pixels` are red, green, blue, alpha, multiplied by alpha, `side` to a row. Returns false, changing nothing, when there is no plain dark tile to take away.
public func removeTile(_ pixels: inout [UInt8], side: Int) -> Bool {
    let middle = Double(side - 1) / 2
    /// 0 in the middle, 1 at the picture's edge. Apple's tile ends at 0.8.
    func out(_ i: Int) -> Double { max(abs(Double(i % side) - middle), abs(Double(i / side) - middle)) / middle }
    func bright(_ i: Int) -> Int { Int(max(pixels[i * 4], pixels[i * 4 + 1], pixels[i * 4 + 2])) }
    func grey(_ i: Int) -> Bool { bright(i) - Int(min(pixels[i * 4], pixels[i * 4 + 1], pixels[i * 4 + 2])) < 30 }

    // Just inside the tile's edge there is almost never any picture.
    let rim = (0..<side * side).filter { 0.68...0.76 ~= out($0) }
    let solid = rim.filter { pixels[$0 * 4 + 3] > 200 && grey($0) }.map(bright).sorted()
    guard !solid.isEmpty else { return false }
    let tile = solid[solid.count / 2]
    guard tile < 110, solid.filter({ abs($0 - tile) < 32 }).count * 10 > rim.count * 7 else { return false }

    for i in 0..<side * side {
        let t = min(max(Double(bright(i) - tile - 14) / 90, 0), 1), keep = t * t * (3 - 2 * t) * min(max((0.79 - out(i)) / 0.03, 0), 1)
        for c in 0..<3 { pixels[i * 4 + c] = UInt8(min(Double(pixels[i * 4 + c]) * keep * 1.1, 255 * keep)) }
        pixels[i * 4 + 3] = UInt8(255 * keep)
    }
    return true
}

/// The part of the picture that can be seen, and how much to scale it so that every icon in a row looks the same size.
public func iconFit(_ pixels: [UInt8], side: Int) -> (box: CGRect, scale: Double)? {
    var left = side, right = -1, top = side, bottom = -1
    for y in 0..<side { for x in 0..<side where pixels[(y * side + x) * 4 + 3] > 70 { left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y) } }
    guard right >= left else { return nil }
    let w = Double(right - left + 1), h = Double(bottom - top + 1), n = Double(side)
    return (CGRect(x: Double(left), y: Double(top), width: w, height: h), min(0.72 * n / (w * h).squareRoot(), 0.875 * n / max(w, h)))
}

/// How far an icon rises, 0 to 1, when the pointer is this far from its middle.
public func rise(_ distance: Double, reach: Double = 130) -> Double { abs(distance) < reach ? 0.5 + 0.5 * cos(distance / reach * .pi) : 0 }

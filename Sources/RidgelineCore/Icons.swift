import CoreGraphics
import Foundation

/// Makes an app's icon see-through: the colored tile goes away and the picture on it turns into light glass. An icon without a tile keeps its shape, and `tile: false` says it has none, such as a folder.
/// `pixels` are red, green, blue, alpha, multiplied by alpha, `side` to a row.
public func makeGlass(_ pixels: inout [UInt8], side: Int, tile hasTile: Bool = true) {
    typealias Color = SIMD3<Double>
    let middle = Double(side - 1) / 2, count = side * side
    /// 0 in the middle, 1 at the picture's edge, with rounded corners like Apple's tile, which ends at 0.8.
    let out = (0..<count).map { i -> Double in
        let x = Double(i % side) - middle, y = Double(i / side) - middle
        return (x * x * x * x + y * y * y * y).squareRoot().squareRoot() / middle
    }
    func color(_ i: Int) -> Color { Color(Double(pixels[i * 4]), Double(pixels[i * 4 + 1]), Double(pixels[i * 4 + 2])) }
    func smooth(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }
    func light(_ c: Color) -> Double { 0.3 * c.x + 0.59 * c.y + 0.11 * c.z }
    /// One clean white everywhere. Only how see-through it is changes, so nothing ever looks gray or smudged.
    func paint(_ i: Int, _ alpha: Double) {
        let alpha = min(max(alpha, 0), 1)
        (pixels[i * 4], pixels[i * 4 + 1], pixels[i * 4 + 2], pixels[i * 4 + 3]) = (UInt8(246 * alpha), UInt8(248 * alpha), UInt8(252 * alpha), UInt8(255 * alpha))
    }
    func edge(_ i: Int, _ at: Double) -> Double { min(max((at - out[i]) / 0.012, 0), 1) * Double(pixels[i * 4 + 3]) / 255 }

    // Just inside the tile's edge there is almost never any picture, so that's where its color is read. It can fade from one side to the other.
    let rim = (0..<count).filter { out[$0] >= 0.66 && out[$0] <= 0.75 }, solid = rim.filter { pixels[$0 * 4 + 3] > 200 }
    var tile = [Color](repeating: .zero, count: 3), plain = solid // in the middle, then how much it changes across and down
    func under(_ i: Int) -> Color { tile[0] + tile[1] * (Double(i % side) / middle - 1) + tile[2] * (Double(i / side) / middle - 1) }
    func away(_ i: Int) -> Double { let d = color(i) - under(i); return max(abs(d.x), abs(d.y), abs(d.z)) }
    if hasTile, solid.count * 10 > rim.count * 7 {
        for c in 0..<3 { tile[0][c] = solid.map { Double(pixels[$0 * 4 + c]) }.sorted()[solid.count / 2] }
        for close in [90.0, 50, 32, 26] {
            plain = solid.filter { away($0) < close }
            guard plain.count > 20 else { break }
            let slopes = (0..<3).map { c in fit(plain.map { (Double($0 % side) / middle - 1, Double($0 / side) / middle - 1, Double(pixels[$0 * 4 + c])) }) }
            tile = (0..<3).map { Color(slopes[0][$0], slopes[1][$0], slopes[2][$0]) }
        }
    } else { plain = [] }
    let far = (0..<count).map(away), inside = (0..<count).filter { out[$0] < 0.77 }, reach = inside.map { far[$0] }.sorted(), strong = max(reach[reach.count * 97 / 100], 30)
    if plain.count * 2 > rim.count, reach.filter({ $0 > strong * 0.4 }).count * 60 > inside.count {
        // A picture that runs off the tile's edge, like a page or a face, needs a hint of the tile to make sense.
        let page = solid.filter { far[$0] > strong * 0.4 }.count * 12 > solid.count ? 0.26 : 0
        // Parts inside the picture stay apart by how far their light is from the tile's.
        func apart(_ i: Int) -> Double { abs(light(color(i)) - light(under(i))) }
        let within = inside.filter { far[$0] > strong * 0.3 }.map(apart).sorted(), most = max(within.isEmpty ? 0 : within[within.count * 95 / 100], 40)
        for i in 0..<count {
            let edge = edge(i, 0.772)
            guard edge > 0 else { paint(i, 0); continue }
            let d = far[i] / strong, tone = 0.4 + 0.6 * (0.45 * smooth((d - 0.25) / 0.6) + 0.55 * pow(min(apart(i) / most, 1), 0.8))
            paint(i, max(smooth((d - 0.1) / 0.22) * tone, page) * edge)
        }
        return
    }
    // No tile to take away: the whole icon becomes glass, clearer where it's dark.
    func shine(_ i: Int) -> Double { min(light(color(i)) / max(Double(pixels[i * 4 + 3]) / 255, 0.01), 255) }
    let seen = (0..<count).filter { pixels[$0 * 4 + 3] > 128 }.map(shine).sorted()
    guard !seen.isEmpty else { return }
    let low = seen[seen.count / 50], high = max(seen[seen.count * 49 / 50], low + 40), tiled = hasTile && solid.count * 10 > rim.count * 7
    for i in 0..<count where pixels[i * 4 + 3] > 0 { paint(i, (0.22 + 0.78 * smooth((shine(i) - low) / (high - low))) * (tiled ? edge(i, 0.79) : Double(pixels[i * 4 + 3]) / 255)) }
}

/// The flat slope closest to these values: its height in the middle, then how much it rises across and down.
private func fit(_ points: [(x: Double, y: Double, value: Double)]) -> [Double] {
    var m = [[Double]](repeating: [0, 0, 0, 0], count: 3)
    for p in points {
        let row = [1, p.x, p.y, p.value]
        for i in 0..<3 { for j in 0..<4 { m[i][j] += row[i] * row[j] } }
    }
    for i in 0..<3 {
        guard abs(m[i][i]) > 1e-9 else { return [points.map(\.value).reduce(0, +) / Double(points.count), 0, 0] }
        for k in 0..<3 where k != i {
            let f = m[k][i] / m[i][i]
            for j in 0..<4 { m[k][j] -= f * m[i][j] }
        }
    }
    return (0..<3).map { m[$0][3] / m[$0][$0] }
}

/// The part of the picture that can be seen, and how much to scale it so that every icon in a row looks the same size.
public func iconFit(_ pixels: [UInt8], side: Int) -> (box: CGRect, scale: Double)? {
    var left = side, right = -1, top = side, bottom = -1
    for y in 0..<side { for x in 0..<side where pixels[(y * side + x) * 4 + 3] > 24 { left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y) } }
    guard right >= left else { return nil }
    let w = Double(right - left + 1), h = Double(bottom - top + 1), n = Double(side)
    return (CGRect(x: Double(left), y: Double(top), width: w, height: h), min(0.72 * n / (w * h).squareRoot(), 0.875 * n / max(w, h)))
}

/// How far an icon rises, 0 to 1, when the pointer is this far from its middle.
public func rise(_ distance: Double, reach: Double = 130) -> Double { abs(distance) < reach ? 0.5 + 0.5 * cos(distance / reach * .pi) : 0 }

/// Things in the order they were dragged into. New ones stay after the one they'd normally follow.
public func inOrder(_ ids: [String], saved: [String]) -> [String] {
    var result = saved.filter(ids.contains)
    for (at, id) in ids.enumerated() where !result.contains(id) {
        let before = ids[..<at].last { result.contains($0) }.flatMap { result.firstIndex(of: $0) }
        result.insert(id, at: before.map { $0 + 1 } ?? 0)
    }
    return result
}

import CoreGraphics
import Foundation

/// Makes an app's icon see-through: the colored tile goes away and the picture on it turns into light glass. An icon without a tile keeps its shape.
/// `pixels` are red, green, blue, alpha, multiplied by alpha, `side` to a row.
public func makeGlass(_ pixels: inout [UInt8], side: Int) {
    let middle = Double(side - 1) / 2, count = side * side
    /// 0 in the middle, 1 at the picture's edge, with rounded corners like Apple's tile, which ends at 0.8.
    func out(_ i: Int) -> Double { pow(pow(abs(Double(i % side) - middle), 4) + pow(abs(Double(i / side) - middle), 4), 0.25) / middle }
    func color(_ i: Int) -> [Double] { (0..<3).map { Double(pixels[i * 4 + $0]) } }
    func smooth(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }
    func paint(_ i: Int, _ light: Double, _ alpha: Double) {
        for c in 0..<3 { pixels[i * 4 + c] = UInt8(min(max(light * alpha, 0), 255 * alpha)) }
        pixels[i * 4 + 3] = UInt8(255 * alpha)
    }

    /// Glass you can see through, with a bright line where a shape ends.
    func glaze(_ shape: [Double], _ depth: [Double]) {
        let r = max(side / 29, 1), size = Double((2 * r + 1) * (2 * r + 1))
        var sums = [Double](repeating: 0, count: (side + 1) * (side + 1))
        for y in 0..<side { for x in 0..<side {
            let above = y * (side + 1) + x, here = above + side + 1
            sums[here + 1] = shape[y * side + x] + sums[above + 1] + sums[here] - sums[above]
        } }
        for y in 0..<side { for x in 0..<side {
            let i = y * side + x, a = max(x - r, 0), b = min(x + r + 1, side), top = max(y - r, 0), end = min(y + r + 1, side)
            let first = top * (side + 1), last = end * (side + 1)
            let near = (sums[last + b] - sums[first + b] - sums[last + a] + sums[first + a]) / size
            let line = shape[i] > 0.25 ? min(max((shape[i] - near) * 2.2, 0), 1) : 0, light = 168 + 87 * depth[i]
            paint(i, light + (255 - light) * line, min(shape[i] * (0.35 + 0.25 * depth[i]) + line * 0.5, 1))
        } }
    }

    // Just inside the tile's edge there is almost never any picture, so that's where its color is read. It can fade from one side to the other.
    let rim = (0..<count).filter { 0.66...0.75 ~= out($0) }, solid = rim.filter { pixels[$0 * 4 + 3] > 200 }
    var tile = [[Double]](repeating: [0, 0, 0], count: 3), plain = solid
    func under(_ i: Int) -> [Double] {
        let x = Double(i % side) / middle - 1, y = Double(i / side) / middle - 1
        return tile.map { $0[0] + $0[1] * x + $0[2] * y }
    }
    func far(_ i: Int) -> Double { zip(color(i), under(i)).map { abs($0 - $1) }.max()! }
    if solid.count * 10 > rim.count * 7 {
        for c in 0..<3 { tile[c][0] = solid.map { Double(pixels[$0 * 4 + c]) }.sorted()[solid.count / 2] }
        for close in [90.0, 50, 32, 26] {
            plain = solid.filter { far($0) < close }
            guard plain.count > 20 else { break }
            tile = (0..<3).map { c in fit(plain.map { (Double($0 % side) / middle - 1, Double($0 / side) / middle - 1, Double(pixels[$0 * 4 + c])) }) }
        }
    } else { plain = [] }
    let inside = (0..<count).filter { out($0) < 0.77 }, reach = inside.map(far).sorted(), strong = max(reach[reach.count * 97 / 100], 30)
    if plain.count * 2 > rim.count, reach.filter({ $0 > strong * 0.4 }).count * 60 > inside.count {
        // A picture that runs off the tile's edge, like a page or a face, needs a hint of the tile to make sense.
        let page = solid.filter { far($0) > strong * 0.4 }.count * 12 > solid.count ? 0.3 : 0
        var shape = [Double](repeating: 0, count: count), depth = shape
        for i in 0..<count {
            let d = far(i), edge = min(max((0.785 - out(i)) / 0.025, 0), 1) * pow(Double(pixels[i * 4 + 3]) / 255, 4)
            shape[i] = edge == 0 ? 0 : (page + (1 - page) * smooth((d - 9) / (strong * 0.42))) * edge
            depth[i] = min(d / strong, 1)
        }
        glaze(shape, depth)
        return
    }
    // No tile to take away: the whole icon becomes glass, clearer where it's dark.
    func light(_ i: Int) -> Double { let c = color(i), a = max(Double(pixels[i * 4 + 3]) / 255, 0.01); return min((0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]) / a, 255) }
    let seen = (0..<count).filter { pixels[$0 * 4 + 3] > 128 }.map(light).sorted()
    guard !seen.isEmpty else { return }
    let low = seen[seen.count / 50], high = max(seen[seen.count * 49 / 50], low + 40)
    var shape = [Double](repeating: 0, count: count), depth = shape
    for i in 0..<count where pixels[i * 4 + 3] > 0 {
        let t = min(max((light(i) - low) / (high - low), 0), 1)
        shape[i] = (0.5 + 0.5 * t) * Double(pixels[i * 4 + 3]) / 255
        depth[i] = t
    }
    glaze(shape, depth)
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

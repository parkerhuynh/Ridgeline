import CoreGraphics

/// Which edges a drag near them takes hold of: -1 for the left or top, 1 for the right or bottom. Neither means the whole box.
public func grip(_ box: CGRect, at point: CGPoint, within near: CGFloat) -> (x: Int, y: Int) {
    func edge(_ at: CGFloat, _ low: CGFloat, _ high: CGFloat) -> Int { min(abs(at - low), abs(at - high)) > near ? 0 : abs(at - low) < abs(at - high) ? -1 : 1 }
    return (edge(point.x, box.minX, box.maxX), edge(point.y, box.minY, box.maxY))
}

/// A crop box, in parts of the picture, after a drag. It stays inside the picture and never closes up.
public func cropped(_ box: CGRect, _ hold: (x: Int, y: Int), by move: CGSize, least: CGFloat = 0.02) -> CGRect {
    func side(_ low: CGFloat, _ high: CGFloat, _ hold: Int, _ by: CGFloat) -> (CGFloat, CGFloat) {
        hold < 0 ? (min(max(low + by, 0), high - least), high) : (low, max(min(high + by, 1), low + least))
    }
    if hold == (0, 0) { return CGRect(x: min(max(box.minX + move.width, 0), 1 - box.width), y: min(max(box.minY + move.height, 0), 1 - box.height), width: box.width, height: box.height) }
    let x = hold.x == 0 ? (box.minX, box.maxX) : side(box.minX, box.maxX, hold.x, move.width), y = hold.y == 0 ? (box.minY, box.maxY) : side(box.minY, box.maxY, hold.y, move.height)
    return CGRect(x: x.0, y: y.0, width: x.1 - x.0, height: y.1 - y.0)
}

/// The picture's own dots inside a crop box: whole ones, at least one each way.
public func dots(_ box: CGRect, wide: Int, high: Int) -> CGRect {
    let left = min(Int((box.minX * CGFloat(wide)).rounded()), wide - 1), top = min(Int((box.minY * CGFloat(high)).rounded()), high - 1)
    return CGRect(x: left, y: top, width: max(min(Int((box.maxX * CGFloat(wide)).rounded()), wide) - left, 1), height: max(min(Int((box.maxY * CGFloat(high)).rounded()), high) - top, 1))
}

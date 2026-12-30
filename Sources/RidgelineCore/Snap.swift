import CoreGraphics
import Foundation

/// Where a window can go. The names, sizes and repeats follow Rectangle's defaults.
/// All frames here measure down from the top left of the main screen, the way macOS reports other apps' windows.
public enum Snap: String, CaseIterable, Sendable {
    case leftHalf = "Left half", rightHalf = "Right half", topHalf = "Top half", bottomHalf = "Bottom half"
    case topLeft = "Top left", topRight = "Top right", bottomLeft = "Bottom left", bottomRight = "Bottom right"
    case firstThird = "First third", centerThird = "Center third", lastThird = "Last third"
    case firstTwoThirds = "First two thirds", centerTwoThirds = "Center two thirds", lastTwoThirds = "Last two thirds"
    case maximize = "Maximize", maximizeHeight = "Maximize height", center = "Center", larger = "Larger", smaller = "Smaller"
    case restore = "Restore", previousDisplay = "Previous display", nextDisplay = "Next display"

    /// `step` counts repeats of the same shortcut: halves and corners go 1/2, 2/3, 1/3, and the outer thirds walk across the screen.
    /// nil for the ones that need more than one screen or a memory.
    public func frame(for window: CGRect, in area: CGRect, step: Int = 0) -> CGRect? {
        let size = [1.0 / 2, 2.0 / 3, 1.0 / 3][step % 3]
        func part(x: Double = 0, y: Double = 0, w: Double = 1, h: Double = 1) -> CGRect {
            let left = (area.width * x).rounded(), top = (area.height * y).rounded()
            let right = (area.width * (x + w)).rounded(), bottom = (area.height * (y + h)).rounded()
            return CGRect(x: area.minX + left, y: area.minY + top, width: right - left, height: bottom - top)
        }
        /// Along the long side, so a screen standing upright gets rows.
        func along(_ start: Double, _ length: Double) -> CGRect {
            area.width >= area.height ? part(x: start, w: length) : part(y: start, h: length)
        }
        switch self {
        case .leftHalf: return part(w: size)
        case .rightHalf: return part(x: 1 - size, w: size)
        case .topHalf: return part(h: size)
        case .bottomHalf: return part(y: 1 - size, h: size)
        case .topLeft: return part(w: size, h: 0.5)
        case .topRight: return part(x: 1 - size, w: size, h: 0.5)
        case .bottomLeft: return part(y: 0.5, w: size, h: 0.5)
        case .bottomRight: return part(x: 1 - size, y: 0.5, w: size, h: 0.5)
        case .firstThird: return along(Double(step % 3) / 3, 1.0 / 3)
        case .centerThird: return along(1.0 / 3, 1.0 / 3)
        case .lastThird: return along(Double(2 - step % 3) / 3, 1.0 / 3)
        case .firstTwoThirds: return along(step % 2 == 0 ? 0 : 1.0 / 3, 2.0 / 3)
        case .centerTwoThirds: return along(1.0 / 6, 2.0 / 3)
        case .lastTwoThirds: return along(step % 2 == 0 ? 1.0 / 3 : 0, 2.0 / 3)
        case .maximize: return area
        case .maximizeHeight: return CGRect(x: window.minX, y: area.minY, width: window.width, height: area.height)
        case .center:
            let w = min(window.width, area.width), h = min(window.height, area.height)
            return CGRect(x: (area.midX - w / 2).rounded(), y: (area.midY - h / 2).rounded(), width: w, height: h)
        case .larger, .smaller: return resized(window, in: area, by: self == .larger ? 30 : -30)
        case .restore, .previousDisplay, .nextDisplay: return nil
        }
    }
}

/// Edges already touching the side of the screen stay there. A window smaller than a quarter of the screen won't shrink further.
private func resized(_ window: CGRect, in area: CGRect, by change: Double) -> CGRect {
    func side(_ low: Double, _ high: Double, _ start: Double, _ end: Double, free: Bool) -> (Double, Double) {
        let atStart = abs(low - start) <= 5, atEnd = abs(high - end) <= 5
        if atStart, atEnd, !free { return (low, high - low) }
        let length = min(high - low + change, end - start)
        if atStart != atEnd { return (atStart ? low : high - length, length) }
        return (change > 0 ? min(max(low - change / 2, start), end - length) : low - change / 2, length)
    }
    let full = abs(window.width - area.width) <= 10 && abs(window.height - area.height) <= 10
    let (x, w) = side(window.minX, window.maxX, area.minX, area.maxX, free: full && change < 0)
    let (y, h) = side(window.minY, window.maxY, area.minY, area.maxY, free: full && change < 0)
    if change < 0, w < area.width / 4 || h < area.height / 4 { return window }
    return CGRect(x: x, y: y, width: w, height: h)
}

/// What letting go of a window at `point` would do. `before` is what the last point would have done: sliding from an outer third to the middle takes both.
/// shortcut: a screen standing upright uses the same edges as a wide one, add Rectangle's upright layout when someone has such a screen.
public func snapArea(at point: CGPoint, on screen: CGRect, before: Snap? = nil) -> Snap? {
    guard screen.insetBy(dx: -1, dy: -1).contains(point) else { return nil }
    let edge = 5.0, corner = 25.0, short = 150.0
    let left = point.x - screen.minX, right = screen.maxX - point.x, top = point.y - screen.minY, bottom = screen.maxY - point.y
    if top <= corner, left <= corner { return .topLeft }
    if top <= corner, right <= corner { return .topRight }
    if bottom <= corner, left <= corner { return .bottomLeft }
    if bottom <= corner, right <= corner { return .bottomRight }
    if left <= edge || right <= edge { return top <= short ? .topHalf : bottom <= short ? .bottomHalf : left <= edge ? .leftHalf : .rightHalf }
    if top <= edge { return .maximize }
    guard bottom <= edge else { return nil }
    if left <= screen.width / 3 { return .firstThird }
    if right <= screen.width / 3 { return .lastThird }
    switch before {
    case .firstThird, .firstTwoThirds: return .firstTwoThirds
    case .lastThird, .lastTwoThirds: return .lastTwoThirds
    default: return .centerThird
    }
}

/// Finder's color tags. Each is saved as its name, a new line and its color's number, and people can rename them.
public let tagNames = ["", "Gray", "Green", "Purple", "Blue", "Yellow", "Red", "Orange"]
/// In the order Finder shows them.
public let tagOrder = [6, 7, 5, 2, 4, 3, 1]

private func color(_ tag: String) -> Int {
    let parts = tag.split(separator: "\n")
    return parts.count > 1 ? Int(parts[1]).flatMap { tagNames.indices.contains($0) ? $0 : nil } ?? 0 : tagNames.dropFirst().firstIndex(of: tag) ?? 0
}
public func tagColors(_ saved: [String]) -> [Int] {
    var seen: Set<Int> = [0]
    return saved.map(color).filter { seen.insert($0).inserted }
}
/// Puts a color on or takes it off, and leaves every other tag as it was.
public func tagged(_ saved: [String], _ number: Int, on: Bool) -> [String] {
    let rest = saved.filter { color($0) != number }
    return on ? rest.count < saved.count ? saved : rest + ["\(tagNames[number])\n\(number)"] : rest
}

import Foundation

/// Words that arrive a few at a time, set in lines that stay put once they're full.
public struct CaptionLines {
    public struct Line: Identifiable, Equatable { public let id: Int, words: String }
    private var full: [Line] = [], next = 0, rest = ""
    /// What may still change.
    public var live = ""
    public init() {}
    public var isEmpty: Bool { full.isEmpty && rest.isEmpty && live.isEmpty }

    public mutating func settle(_ words: String, fits: (String) -> Bool) {
        live = ""
        let all = wrapped(joined(rest, words), fits: fits)
        for line in all.dropLast() { full.append(Line(id: next, words: line)); next += 1 }
        rest = all.last ?? ""
        full = full.suffix(8)
    }

    public func last(_ count: Int, fits: (String) -> Bool) -> [Line] {
        let open = wrapped(joined(rest, live), fits: fits).enumerated().map { Line(id: next + $0, words: $1) }
        return Array((full + open).filter { !$0.words.isEmpty }.suffix(count))
    }
}

/// Two stretches of speech in a row. The second sometimes comes without the space after a full stop.
func joined(_ a: String, _ b: String) -> String {
    guard let end = a.last, let start = b.first, ".,!?…:;".contains(end), !start.isWhitespace else { return a + b }
    return a + " " + b
}

/// Breaks at spaces, or anywhere in languages that don't use them. The last line keeps the space at its end, for what comes next.
func wrapped(_ text: String, fits: (String) -> Bool) -> [String] {
    func bare(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    var lines = [""], words: [String] = []
    for one in text {
        if let last = words.last?.last, !last.isWhitespace || one.isWhitespace { words[words.count - 1].append(one) } else { words.append(String(one)) }
    }
    func put(_ piece: String) {
        let now = lines[lines.count - 1]
        if now.isEmpty { lines[lines.count - 1] = String(piece.drop(while: \.isWhitespace)) } else if fits(bare(now + piece)) { lines[lines.count - 1] += piece } else { lines[lines.count - 1] = bare(now); lines.append(piece) }
    }
    for word in words { if fits(bare(word)) { put(word) } else { word.forEach { put(String($0)) } } }
    return lines
}

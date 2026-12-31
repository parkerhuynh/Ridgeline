import Foundation

/// What was said, without the ums, stumbles and stray spaces. The words themselves stay.
public func tidied(_ said: String) -> String {
    func swap(_ text: String, _ pattern: String, _ with: String) -> String { text.replacingOccurrences(of: pattern, with: with, options: [.regularExpression, .caseInsensitive]) }
    var text = swap(said, #",?\s*\b(?:u+m+|u+h+m*|erm+|h+m+m+)\b,?"#, "")
    text = swap(text, #"\b(the|a|an|i|to|of|in|and|is|it|we|you|my|for|on|at|so|but|if|was|he|she|they|this)(?:,?\s+\1\b)+"#, "$1") // "very very" and "five five" are meant
    text = swap(text, #"[ \t]+"#, " ")
    text = swap(text, #" +([,.!?;:])"#, "$1")
    text = swap(text, #" *\n *"#, "\n")
    text = swap(text, #"^[\s,.]+|\s+$"#, "")
    var next = true // a sentence starts with a capital
    return String(text.flatMap { one -> [Character] in
        defer { if one == "\n" || "!?".contains(one) { next = true } else if !one.isWhitespace { next = false } }
        return next && one.isLowercase ? Array(String(one).uppercased()) : [one]
    })
}

/// Whether a cleaned-up version still says what was said, so a model that answers or invents is never typed.
public func isFaithful(_ clean: String, to said: String) -> Bool {
    func words(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init) }
    func nots(_ all: [String]) -> Int { all.filter { ["not", "never", "cannot"].contains($0) || $0.hasSuffix("n't") }.count }
    let new = words(clean), old = words(said), known = Set(old)
    guard !new.isEmpty, new.count * 2 >= old.count, new.count <= old.count + 1 + old.count / 10, nots(new) == nots(old) else { return false }
    return Double(new.filter(known.contains).count) >= Double(new.count) * 0.85
}

import Foundation

/// Cuts text that is still being written into finished sentences, so speaking can start before the end is known.
public struct SentenceFeed {
    private var used = 0
    public init() {}
    /// `whole` is everything written so far. Returns what became complete since the last call.
    public mutating func take(_ whole: String) -> [String] {
        let letters = Array(whole)
        var out: [String] = [], start = used, i = used
        while i + 1 < letters.count {
            if ".!?".contains(letters[i]), letters[i + 1].isWhitespace {
                let sentence = String(letters[start...i]).trimmingCharacters(in: .whitespacesAndNewlines)
                let last = sentence.split(separator: " ").last?.lowercased() ?? ""
                if !["mr.", "mrs.", "ms.", "dr.", "st.", "vs.", "e.g.", "i.e.", "no."].contains(last) { out.append(sentence); start = i + 1 }
            }
            i += 1
        }
        used = start
        return out.filter { !$0.isEmpty }
    }
    /// What is left once everything has been written.
    public mutating func rest(_ whole: String) -> String? {
        let tail = String(whole.dropFirst(used)).trimmingCharacters(in: .whitespacesAndNewlines)
        used = whole.count
        return tail.isEmpty ? nil : tail
    }
}

/// What the user said over Vantage's own voice, or nil if the microphone only heard Vantage.
/// `heard` is everything recognised so far, `speaking` everything Vantage is saying.
public func interruption(_ heard: String, over speaking: String) -> String? {
    if let called = afterWake(heard), afterWake(speaking) == nil { return called.isEmpty ? "wait" : called }
    let words = heard.split(separator: " ").map(String.init), own = Set(plainWords(speaking))
    /// Recognition spells some of Vantage's words differently, and writes numbers its own way.
    func echo(_ word: String) -> Bool {
        let parts = plainWords(word)
        return parts.allSatisfy { p in own.contains(p) || p.contains(where: \.isNumber) || own.contains { alike($0, p) } }
    }
    let foreign = words.map { !echo($0) }
    let stops: Set<String> = ["stop", "wait", "quiet", "shush", "enough", "cancel"]
    let heardWords = words.map { plainWords($0).joined() }, spokenPairs = Set(zip(plainWords(speaking), plainWords(speaking).dropFirst()).map { $0 + " " + $1 })
    for i in words.indices {
        // Vantage may say "stop" too, but then the word before it is also its own.
        if stops.contains(heardWords[i]), i == 0 ? true : !spokenPairs.contains(heardWords[i - 1] + " " + heardWords[i]) { return words[i...].joined(separator: " ") }
        guard foreign[i] else { continue }
        // One odd word is a mishearing; three out of four are somebody else.
        if foreign[i..<min(i + 4, words.count)].filter({ $0 }).count >= 3 { return words[i...].joined(separator: " ") }
    }
    return nil
}

/// Whether two words are nearly the same, such as "metres" and "meters".
private func alike(_ a: String, _ b: String) -> Bool {
    let a = Array(a), b = Array(b), longest = max(a.count, b.count)
    guard longest > 3, abs(a.count - b.count) <= 2 else { return false }
    var row = Array(0...b.count)
    for i in a.indices {
        var before = row[0]
        row[0] = i + 1
        for j in b.indices { (before, row[j + 1]) = (row[j + 1], min(row[j + 1] + 1, row[j] + 1, before + (a[i] == b[j] ? 0 : 1))) }
    }
    return row[b.count] * 3 <= longest
}

/// Whether these few words carry a conversation on, rather than being a stray sound in the room.
public func isReply(_ heard: String) -> Bool {
    let words = plainWords(heard).joined(separator: " ")
    return ["yes", "yeah", "yep", "yes please", "no", "nope", "no thanks", "sure", "maybe", "why", "why not", "how", "how so", "how come", "really", "like what", "such as", "who", "when", "where", "more", "another", "another one", "go on", "tell me", "shorter", "simpler", "longer"].contains(words)
        || words.hasSuffix(" please")
}

/// The request itself, without the "wait" or "sorry" people start an interruption with. Empty when there is nothing more yet.
public func afterButtingIn(_ said: String) -> String {
    said.replacingOccurrences(of: "^((no|oh|okay|ok|um|wait|hold on|hang on|sorry|excuse me)\\b[,. ]*)+", with: "", options: [.regularExpression, .caseInsensitive])
}

/// Cuts a long first sentence where a speaker would breathe. Making speech takes half as long as hearing it, so a short opening starts much sooner.
public func opening(_ sentence: String) -> [String] {
    guard sentence.count > 40 else { return [sentence] }
    for pattern in [",\\s+", "\\s+(?=(because|but|which|while|when|and|so|with|that|is|are|was|by|in|for|to)\\b)"] {
        var from = sentence.index(sentence.startIndex, offsetBy: 12)
        while let cut = sentence.range(of: pattern, options: .regularExpression, range: from..<sentence.endIndex), sentence.distance(from: sentence.startIndex, to: cut.lowerBound) <= 45 {
            let rest = String(sentence[cut.upperBound...])
            if rest.count > 8 { return [sentence[..<cut.lowerBound] + (pattern.hasPrefix(",") ? "," : ""), rest] }
            from = cut.upperBound
        }
    }
    return [sentence]
}

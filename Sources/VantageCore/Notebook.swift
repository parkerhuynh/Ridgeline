import Foundation

/// What to play, as said.
public enum Song: Equatable {
    case track(String), artist(String), playlist(String)
    public var words: String { switch self { case .track(let s), .artist(let s), .playlist(let s): s } }

    /// Whether this is what was asked for, so a wrong guess is not remembered.
    public func fits(title: String, artist: String) -> Bool {
        let has = plainWords(title + " " + artist), wanted = plainWords(words).filter { !["by", "the", "a"].contains($0) }
        return !wanted.isEmpty && wanted.allSatisfy(has.contains)
    }
}

/// Lowercase words without accents or punctuation.
func plainWords(_ s: String) -> [String] {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).replacingOccurrences(of: "['’]", with: "", options: .regularExpression)
        .split { !$0.isLetter && !$0.isNumber }.map(String.init)
}

/// What Vantage has been told or taught. Kept on this Mac only.
public struct Notebook: Codable, Equatable {
    public private(set) var facts: [String] = []
    /// What is said, and what it does.
    public private(set) var routines: [String: String] = [:]
    /// Requests and the Spotify track each one turned out to be.
    public private(set) var songs: [String: String] = [:]
    public init() {}
    public var isEmpty: Bool { facts.isEmpty && routines.isEmpty && songs.isEmpty }
    static func key(_ s: String) -> String { plainWords(s).joined(separator: " ") }

    public mutating func remember(_ fact: String) {
        facts.removeAll { Self.key($0) == Self.key(fact) }
        facts.append(String(fact.prefix(200)))
        if facts.count > 60 { facts.removeFirst() } // more would not fit in the language model's view
    }
    public mutating func teach(_ phrase: String, _ doing: String) { if !Self.key(phrase).isEmpty { routines[Self.key(phrase)] = doing } }
    public func routine(_ said: String) -> String? { routines[Self.key(said)] }
    public mutating func learn(_ song: Song, id: String) {
        guard case .track(let words) = song, id.hasPrefix("spotify:track:"), id.dropFirst(14).allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return }
        songs[Self.key(words)] = id
    }
    public func track(_ song: Song) -> String? { if case .track(let words) = song { songs[Self.key(words)] } else { nil } }

    /// Forgets what mentions these words. Returns how many things went.
    public mutating func forget(_ about: String) -> Int {
        let before = facts.count + routines.count + songs.count
        if ["everything", "all", "everything you know", "everything about me"].contains(Self.key(about)) { self = Notebook(); return before }
        let words = Set(plainWords(about)).subtracting(["my", "the", "a", "that", "is", "about", "your"])
        guard !words.isEmpty else { return 0 }
        func mentions(_ s: String) -> Bool { words.isSubset(of: plainWords(s)) }
        facts.removeAll(where: mentions)
        routines = routines.filter { !mentions($0.key) }
        songs = songs.filter { !mentions($0.key) }
        return before - facts.count - routines.count - songs.count
    }
    /// What the user said that a question seems to be about, best first.
    public func facts(about question: String) -> [String] {
        let words = Set(plainWords(question)).subtracting(["my", "i", "me", "is", "are", "the", "a", "what", "whats", "who", "whos", "when", "whens", "where", "wheres", "why", "how", "do", "does", "did", "that", "to", "of", "in", "on", "for", "and", "it", "name", "you", "have", "with", "about"])
        let scored = facts.map { fact in (fact, words.intersection(plainWords(fact)).count) }
        guard let most = scored.map(\.1).max(), most > 0 else { return [] }
        return scored.filter { $0.1 == most }.map(\.0)
    }
}

/// How long a silence ends a request. Finished commands are carried out at once; half sentences get more time.
public func patience(_ heard: String) -> Double {
    let words = plainWords(heard)
    guard let last = words.last else { return 1.1 }
    if ["and", "then", "to", "the", "a", "an", "by", "for", "with", "my", "in", "on", "of", "that", "is", "say"].contains(last) { return 1.9 }
    if let first = words.first, ["type", "write", "transcribe", "remember", "when", "whenever"].contains(first) { return 1.7 }
    // Could still go on: "play" may become "play some jazz".
    if words.count == 1, ["play", "open", "search", "find", "type", "time", "click", "press", "close", "forget", "draw", "date", "hold"].contains(words[0]) { return 1.2 }
    return isFixed(heard) ? 0.55 : 1.1
}

/// One spoken stretch while dictating.
public enum Dictated: Equatable {
    case text(String), newLine, scratch, stop
    public init(_ heard: String) {
        switch plainWords(heard).joined(separator: " ") {
        case "new line", "next line", "new paragraph", "press enter": self = .newLine
        case "scratch that", "undo that", "delete that": self = .scratch
        case "stop dictating", "stop dictation", "end dictation", "stop typing", "done dictating", "stop transcribing", "stop transcription", "done transcribing": self = .stop
        default: self = .text(heard.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

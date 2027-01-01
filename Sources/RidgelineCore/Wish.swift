import Foundation

/// What a plain sentence asks for, such as "the pdf Maya sent last week".
public struct Wish: Equatable {
    public enum Kind: String { case pdf = "PDF", photo = "photos", shot = "screenshots", video = "videos", sound = "recordings", document = "documents", slides = "slides", sheet = "spreadsheets", folder = "folders", zip = "zip files", message = "messages", note = "notes", mail = "email" }
    public var kind: Kind?, who = "", mine = false // you sent it to them
    public var when: DateInterval?, whenWords = "", place = "", changed = false // changed by you
    public var words: [String] = []

    /// What was understood, in a few words each.
    public var chips: [String] {
        [kind?.rawValue ?? (changed ? "files" : nil), who.isEmpty ? nil : (mine ? "to " : "from ") + who, changed ? "changed by you" : nil].compactMap { $0 } + words + [whenWords, place.isEmpty ? "" : "in " + place].filter { !$0.isEmpty }
    }
}

private let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
private let monthNames = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
private let filler: Set<String> = ["the", "a", "an", "of", "in", "on", "at", "my", "me", "i", "we", "us", "that", "which", "with", "for", "and", "or", "to", "is", "was", "were", "it", "this", "some", "any", "all", "find", "show", "open", "where", "what", "who", "when", "did", "do", "get", "file", "files", "one", "ones", "thing", "things", "from", "by", "sent", "got", "about", "called", "named", "have", "had", "has", "there", "last", "taken", "took", "made", "saved", "downloaded", "please", "s"]
private let notNames: Set<String> = filler.union(["he", "she", "they", "you", "him", "her", "them", "someone", "somebody", "everyone", "everything", "just", "being", "be", "been", "get", "his", "their", "our", "your", "school", "work", "home", "class", "safari", "chrome"])

/// nil when it's only a name or a word to look for, which the usual search does better.
public func understood(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Wish? {
    var rest = " " + text.replacingOccurrences(of: "’", with: "'") + " ", wish = Wish()
    /// Takes the first match out of the sentence and gives back its groups.
    func take(_ pattern: String) -> [String]? {
        guard let finder = try? NSRegularExpression(pattern: pattern), let hit = finder.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)), let place = Range(hit.range, in: rest) else { return nil }
        let parts = (0..<hit.numberOfRanges).map { Range(hit.range(at: $0), in: rest).map { String(rest[$0]) } ?? "" }
        rest.replaceSubrange(place, with: " ")
        return parts
    }

    // First, or the "on" of "working on yesterday" would go with the day.
    if let hit = take(#"(?i)\b(?:i\s+(?:was|am|have\s+been)|i'm|i've\s+been|was\s+i|have\s+i\s+been|did\s+i|i)\s+(?:last\s+)?(writ(?:ing|e)|wrote|typing|typed|working\s+on|worked\s+on|edit(?:ing|ed)?|chang(?:ing|ed?))\b"#) {
        wish.changed = true
        if let first = hit[1].lowercased().first, first == "w" && !hit[1].lowercased().hasPrefix("work") || first == "t" { wish.kind = .document }
    }
    if let found = moment(take, now: now, calendar: calendar) { (wish.when, wish.whenWords) = (found.span, found.words) }
    if let hit = take(#"(?i)\b(?:on|in|from|inside|under)\s+(?:my\s+|the\s+)?(desktop|downloads|documents|dropbox|icloud(?: drive)?|pictures|movies|music)(?:\s+folder)?\b"#) {
        wish.place = hit[1].lowercased() == "icloud" || hit[1].lowercased() == "icloud drive" ? "iCloud Drive" : hit[1].prefix(1).uppercased() + hit[1].dropFirst().lowercased()
    }

    // A second name only counts when both are written like names.
    let name = #"(\p{Lu}[\p{L}'-]+\s\p{Lu}[\p{L}'-]+|[\p{L}'-]+)"#, sent = #"(?i:sent|shared|gave|emailed|texted|messaged|airdropped)"#
    func person(_ word: String) -> Bool {
        guard !notNames.contains(word.lowercased()) else { return false }
        wish.who = word.contains(where: \.isUppercase) ? word : word.prefix(1).uppercased() + word.dropFirst()
        return true
    }
    let before = rest
    if take("\\b(?i:i)\\s+\(sent)\\b") != nil {
        if let to = take("\\b(?i:to)\\s+\(name)"), person(to[1]) { wish.mine = true } else { rest = before }
    } else if let hit = take("\\b\(sent)\\s+(?i:to\\s+(?:me|us)\\s+)?(?i:by)\\s+\(name)") ?? take("\(name)\\s+(?i:has\\s+|had\\s+)?\(sent)\\b(?:\\s+(?i:to\\s+)?(?i:me|us)\\b)?") ?? take("\\b(?i:from)\\s+\(name)"), !person(hit[1]) { rest = before }

    let kinds: [(Wish.Kind, String)] = [(.pdf, "pdfs?"), (.shot, "screenshots?|screen\\s+shots?"), (.photo, "photos?|pictures?|pics?|images?|selfies?"), (.video, "videos?|movies?|clips?"), (.sound, "recordings?|voice\\s+memos?|audio"), (.slides, "slides?|slideshows?|presentations?|powerpoints?|keynotes?|decks?"), (.sheet, "spreadsheets?|excel"),
                                        (.folder, "folders?"), (.zip, "zips?|zip\\s+files?"), (.message, "messages?|texts|imessages?"), (.mail, "e-?mails?"), (.note, "notes?"), (.document, "documents?|docs?|word\\s+docs?|google\\s+docs?")]
    if wish.kind == nil || wish.changed { for (kind, words) in kinds where take("(?i)\\b(?:\(words))\\b") != nil { wish.kind = kind; break } }
    if wish.who.isEmpty, wish.kind == .message || wish.kind == .mail, let hit = take("\\b(?i:to|with)\\s+\(name)"), person(hit[1]) { wish.mine = hit[0].lowercased().hasPrefix("to") }

    var seen = Set<String>()
    wish.words = rest.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !filler.contains($0) && seen.insert($0).inserted }
    let signs = [wish.kind != nil, !wish.who.isEmpty, wish.when != nil, !wish.place.isEmpty, wish.changed].filter { $0 }.count
    return signs + (wish.words.isEmpty ? 0 : 1) > 1 && signs > 0 ? wish : nil
}

private func moment(_ take: (String) -> [String]?, now: Date, calendar: Calendar) -> (span: DateInterval, words: String)? {
    let today = calendar.startOfDay(for: now), lead = #"(?i)\b(?:(?:from|on|in|during|since)\s+)?(?:the\s+)?"#
    func day(_ back: Int) -> DateInterval { let start = calendar.date(byAdding: .day, value: -back, to: today)!; return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start)!) }
    func whole(_ unit: Calendar.Component, _ back: Int) -> DateInterval? { calendar.date(byAdding: unit, value: -back, to: now).flatMap { calendar.dateInterval(of: unit, for: $0) } }

    if take(lead + #"(?:today|this\s+morning|this\s+afternoon|tonight)\b"#) != nil { return (day(0), "today") }
    if take(lead + #"(?:yesterday|last\s+night)\b"#) != nil { return (day(1), "yesterday") }
    if let hit = take(lead + #"(this|last|past)\s+(week|month|year|weekend)\b"#) {
        let back = hit[1].lowercased() == "this" ? 0 : 1, unit = hit[2].lowercased(), words = "\(back == 0 ? "this" : "last") \(unit)"
        if unit == "weekend" {
            let since = (calendar.component(.weekday, from: now) + 7 - 7) % 7 // days since Saturday
            let saturday = calendar.date(byAdding: .day, value: -since - (back == 1 && since < 2 ? 7 : 0), to: today)!
            return (DateInterval(start: saturday, end: calendar.date(byAdding: .day, value: 2, to: saturday)!), words)
        }
        return whole(unit == "week" ? .weekOfYear : unit == "month" ? .month : .year, back).map { ($0, words) }
    }
    if let hit = take(lead + #"(a|an|one|two|three|four|five|six|\d{1,2})\s+(day|week|month|year)s?\s+ago\b"#) {
        let count = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6][hit[1].lowercased()] ?? Int(hit[1])!, unit = hit[2].lowercased()
        let span = unit == "day" ? day(count) : whole(unit == "week" ? .weekOfYear : unit == "month" ? .month : .year, count)
        return span.map { ($0, "\(count) \(unit)\(count == 1 ? "" : "s") ago") }
    }
    if let hit = take(lead + #"(?:last\s+|this\s+)?(sun|mon|tues|wednes|thurs|fri|satur)day\b"#), let at = weekdays.firstIndex(where: { $0.hasPrefix(hit[1].lowercased()) }) {
        let back = (calendar.component(.weekday, from: now) - 1 - at + 7) % 7
        return (day(back == 0 ? 7 : back), weekdays[at].capitalized) // said on a Monday, "Monday" is a week ago
    }
    // "May" and "march" are words too, so a month needs a number after it or a word before it.
    let month = "(\(monthNames.map { $0.prefix(3) + "(?:" + $0.dropFirst(3) + ")?" }.joined(separator: "|")))"
    if let hit = take("(?i)\\b(?:(?:from|on|since)\\s+)?\(month)\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b(?:,?\\s+(20\\d\\d)\\b)?") ?? take("(?i)\\b(?:(?:from|in|since)\\s+)?\(month)()\\s+(20\\d\\d)\\b") ?? take("(?i)\\b(?:from|in|during|since|last)\\s+\(month)()()\\b"),
       let at = monthNames.firstIndex(where: { $0.hasPrefix(hit[1].lowercased()) }) {
        let this = calendar.component(.year, from: now)
        func start(_ year: Int) -> Date? { calendar.date(from: DateComponents(year: year, month: at + 1, day: Int(hit[2]) ?? 1)) }
        guard var date = start(Int(hit[3]) ?? this) else { return nil }
        if hit[3].isEmpty, date > now { date = start(this - 1) ?? date }
        return calendar.dateInterval(of: hit[2].isEmpty ? .month : .day, for: date).map { ($0, ([monthNames[at].capitalized, hit[2]].filter { !$0.isEmpty }.joined(separator: " ") + (hit[3].isEmpty ? "" : hit[2].isEmpty ? " " + hit[3] : ", " + hit[3]))) }
    }
    if let hit = take(#"(?i)\b(?:from|in|during)\s+(20\d\d)\b"#), let date = calendar.date(from: DateComponents(year: Int(hit[1])!, month: 6)) { return calendar.dateInterval(of: .year, for: date).map { ($0, hit[1]) } }
    return nil
}

/// Whether someone's full name has every word of the one you typed.
public func isNamed(_ full: String, _ typed: String) -> Bool {
    func words(_ text: String) -> [String] { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    let all = words(full), asked = words(typed)
    return !asked.isEmpty && asked.allSatisfy(all.contains)
}

/// "today", "Thursday", "last Thursday" or "December 21".
public func dayWords(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    if days == 0 { return "today" }
    if days == 1 { return "yesterday" }
    if (2..<14).contains(days) { return (days < 7 ? "" : "last ") + weekdays[calendar.component(.weekday, from: date) - 1].capitalized }
    let same = calendar.component(.year, from: date) == calendar.component(.year, from: now)
    return monthNames[calendar.component(.month, from: date) - 1].capitalized + " \(calendar.component(.day, from: date))" + (same ? "" : ", \(calendar.component(.year, from: date))")
}

/// What picture recognition calls a word, or nil when it has no name for it.
public func pictureLabel(_ word: String, in known: Set<String>) -> String? {
    let ends = word.hasSuffix("ies") ? [String(word.dropLast(3)) + "y"] : word.hasSuffix("es") ? [String(word.dropLast()), String(word.dropLast(2))] : word.hasSuffix("s") ? [String(word.dropLast())] : []
    return ([word] + ends).first(where: known.contains)
}

/// The same wish in the words Gmail's own search takes.
public func mailSearch(_ wish: Wish, calendar: Calendar = .current) -> String {
    func day(_ date: Date) -> String { let d = calendar.dateComponents([.year, .month, .day], from: date); return "\(d.year!)/\(d.month!)/\(d.day!)" }
    let file: [Wish.Kind: String] = [.pdf: "filename:pdf", .photo: "{filename:jpg filename:png filename:heic}", .document: "{filename:doc filename:docx has:document}", .slides: "{filename:ppt filename:pptx has:presentation}", .sheet: "{filename:xls filename:xlsx has:spreadsheet}", .zip: "filename:zip", .video: "{filename:mov filename:mp4}"]
    return ([wish.who.isEmpty ? "" : (wish.mine ? "to:" : "from:") + (wish.who.contains(" ") ? "(\(wish.who))" : wish.who), wish.kind.flatMap { file[$0] } ?? ""] + wish.words + (wish.when.map { ["after:" + day($0.start), "before:" + day($0.end)] } ?? [])).filter { !$0.isEmpty }.joined(separator: " ")
}

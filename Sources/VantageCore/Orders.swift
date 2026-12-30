import Foundation

public enum Chat { case hello, thanks, howAreYou, whoAreYou, joke, bye, praise }

/// Everything Vantage can be told to do.
public enum Order: Equatable {
    public enum Place { case left, right, full, minimized, closed }
    public enum Media { case playPause, next, previous }
    case openApp(String), quitApp(String), openSite(String), search(String), ask(String), readSelection
    case identify, launcher, chat(Chat), tell(String)
    case click, doubleClick, rightClick, hold, letGo, press(String), move(Double, Double), scroll(Double)
    case window(Place), key(String), type(String)
    case volume(Int), volumeBy(Int), mute(Bool), media(Media)
    case time, date, battery, cpu, nextEvent, timer(Int), cancelTimers
    case weather, nowPlaying, readScreen(String), draw(Bool), clearDrawing, practice
    case debate(Bool), speech(Int), prep(aff: Bool), pauseClock
    case play(Song), remember(String), recall, forget(String), teach(String, String), correct(String), remind(String, Int)
    case center(Bool), keyboard(Bool), dictate(Bool)
    /// Writes down what is said from now on, starting with these words if there are any.
    case transcribe(String?), email
    case holograms(Bool), notices(Bool), clearNotices, hud(Bool), mouse(Bool), help, nevermind
}

private let phrases: [String: Order] = {
    let groups: [(Order, [String])] = [
        (.click, ["click", "click here", "click that", "click this", "left click"]),
        (.doubleClick, ["double click", "double-click"]), (.rightClick, ["right click", "right-click"]),
        (.hold, ["hold", "hold it", "grab", "grab it", "start dragging"]), (.letGo, ["let go", "release", "drop it", "drop"]),
        (.scroll(1), ["scroll down", "page down"]), (.scroll(-1), ["scroll up", "page up"]),
        (.move(0, -150), ["move up", "mouse up"]), (.move(0, 150), ["move down", "mouse down"]),
        (.move(-150, 0), ["move left", "mouse left"]), (.move(150, 0), ["move right", "mouse right"]),
        (.window(.left), ["window left", "move window left", "left half", "snap left"]),
        (.window(.right), ["window right", "move window right", "right half", "snap right"]),
        (.window(.full), ["maximize", "full size", "fill the screen", "make it bigger", "maximize window"]),
        (.window(.minimized), ["minimize", "minimize window", "minimize this", "minimize the window"]),
        (.window(.closed), ["close window", "close this", "close the window", "close this window"]),
        (.key("enter"), ["enter", "submit"]), (.key("escape"), ["escape", "cancel that"]),
        (.key("copy"), ["copy", "copy that", "copy this"]), (.key("paste"), ["paste", "paste that", "paste it"]), (.key("cut"), ["cut", "cut that"]),
        (.key("undo"), ["undo", "undo that"]), (.key("redo"), ["redo"]), (.key("select all"), ["select all", "select everything"]),
        (.key("save"), ["save", "save it", "save this"]), (.key("find"), ["find"]), (.key("new tab"), ["new tab", "open a new tab", "open new tab"]),
        (.key("close tab"), ["close tab", "close this tab", "close the tab"]), (.key("go back"), ["go back", "back"]), (.key("go forward"), ["go forward"]),
        (.key("zoom in"), ["zoom in"]), (.key("zoom out"), ["zoom out"]),
        (.key("refresh"), ["refresh", "reload", "refresh the page"]), (.key("switch app"), ["switch app", "switch apps", "last app"]),
        (.volumeBy(10), ["volume up", "louder", "turn it up", "turn up the volume", "turn the volume up"]),
        (.volumeBy(-10), ["volume down", "quieter", "turn it down", "turn down the volume", "turn the volume down"]),
        (.mute(true), ["mute", "mute it"]), (.mute(false), ["unmute"]),
        (.media(.playPause), ["play", "pause", "play music", "pause music", "pause the music", "play the music", "resume", "press play", "hit play", "press pause", "hit pause"]),
        (.media(.next), ["next song", "skip", "skip this song", "next track", "skip song"]),
        (.media(.previous), ["previous song", "last song", "previous track", "play it again", "play that again"]),
        (.recall, ["what do you remember", "what do you know about me", "what have you learned", "what did i tell you"]),
        (.center(true), ["command center", "open command center", "open the command center", "show command center", "show the command center"]),
        (.center(false), ["close command center", "close the command center", "hide command center", "hide the command center"]),
        (.keyboard(true), ["keyboard", "open keyboard", "open the keyboard", "show keyboard", "show the keyboard", "air keyboard"]),
        (.keyboard(false), ["close keyboard", "close the keyboard", "hide keyboard", "hide the keyboard"]),
        (.dictate(true), ["dictate", "start dictating", "start dictation", "take dictation", "let me dictate"]), (.dictate(false), ["stop dictating", "stop dictation", "stop transcribing", "stop transcription"]),
        (.time, ["what time is it", "what's the time", "what is the time", "time"]),
        (.date, ["what day is it", "what's the date", "what is the date", "what's today's date", "what is today's date", "what day is today", "date"]),
        (.battery, ["battery", "how's my battery", "how is my battery", "what's my battery", "what's my battery at", "battery level"]),
        (.cpu, ["cpu", "how's my cpu", "how's my computer doing", "system status", "status report", "status"]),
        (.nextEvent, ["what's next", "what's next on my calendar", "what is next on my calendar", "next event", "what's my next event", "what's on my calendar"]),
        (.cancelTimers, ["cancel timer", "cancel the timer", "cancel my timer", "stop the timer", "cancel all timers"]),
        (.holograms(false), ["hide holograms", "hide the holograms", "hide everything", "close everything", "go away", "close holograms"]),
        (.holograms(true), ["show holograms", "show the holograms", "show everything", "pop up", "bring up the holograms", "bring everything up"]),
        (.notices(true), ["notifications on", "turn on notifications", "show notifications"]),
        (.notices(false), ["notifications off", "turn off notifications", "hide notifications"]),
        (.clearNotices, ["dismiss", "dismiss that", "clear notifications", "dismiss notifications"]),
        (.hud(true), ["show hud", "show the hud", "show my hud"]), (.hud(false), ["hide hud", "hide the hud", "hide my hud"]),
        (.mouse(true), ["mouse on", "turn on mouse control", "hand control on", "start mouse control"]),
        (.mouse(false), ["mouse off", "turn off mouse control", "hand control off", "stop mouse control"]),
        (.weather, ["weather", "what's the weather", "what is the weather", "how's the weather", "what's the weather like", "what's the weather today", "what's it like outside", "will it rain today", "is it going to rain today"]),
        (.nowPlaying, ["what's playing", "what is playing", "what song is this", "what's this song", "what is this song"]),
        (.draw(true), ["draw", "start drawing", "draw on the screen", "draw on my screen", "let me draw", "air drawing", "scribble on my screen", "write on my screen"]),
        (.draw(false), ["stop drawing", "done drawing", "finish drawing"]),
        (.clearDrawing, ["clear drawing", "clear the drawing", "erase the drawing", "erase my drawing", "clear my drawing"]),
        (.practice, ["practice", "practice mode", "start practice", "let me practice", "practice clicking"]),
        (.debate(true), ["debate timer", "speech timer", "open debate timer", "open the debate timer", "show the debate timer", "show debate timer"]),
        (.debate(false), ["hide debate timer", "hide the debate timer", "close the debate timer", "close debate timer"]),
        (.prep(aff: true), ["aff prep", "start aff prep", "affirmative prep", "start affirmative prep"]),
        (.prep(aff: false), ["neg prep", "start neg prep", "negative prep", "start negative prep"]),
        (.pauseClock, ["stop prep", "end prep", "pause the clock", "stop the clock", "pause clock", "stop clock"]),
        (.identify, ["what is this", "what's this", "what am i holding", "identify this", "identify", "what is that", "what's that", "scan this", "scan", "what do you see"]),
        (.launcher, ["open launcher", "open the launcher", "show my apps", "app launcher", "launcher"]),
        (.chat(.hello), ["hello", "hi", "hello there", "good morning", "good afternoon", "good evening", "are you there", "you there", "wake up"]),
        (.chat(.thanks), ["thank you", "thanks", "thank you very much", "thanks a lot", "cheers"]),
        (.chat(.howAreYou), ["how are you", "how are you doing", "how's it going"]),
        (.chat(.whoAreYou), ["who are you", "what are you", "what's your name", "introduce yourself"]),
        (.chat(.joke), ["tell me a joke", "say something funny", "make me laugh", "another joke"]),
        (.chat(.bye), ["goodbye", "bye", "good night", "that's all", "that will be all", "see you later"]),
        (.chat(.praise), ["good job", "nice", "nice work", "well done", "you're the best", "awesome", "great"]),
        (.readSelection, ["read this", "read that", "read it", "read the selection", "read it to me", "read this to me"]),
        (.help, ["help", "what can you do", "what can i say"]),
        (.nevermind, ["never mind", "nevermind", "stop", "nothing", "forget it", "be quiet"]),
    ]
    return Dictionary(uniqueKeysWithValues: groups.flatMap { order, words in words.map { ($0, order) } })
}()

/// Splits "open Safari and scroll down" into its orders. Empty when some part makes no sense.
public func understandAll(_ said: String) -> [Order] {
    let whole = understand(said)
    if case .teach = whole { return [whole!] }
    switch whole {
    case .type, .search, .ask, .timer, .remember, .forget, .correct, .remind, .transcribe: return [whole!] // "and" belongs to the text or the length
    default: break
    }
    for joint in [" and then ", " then ", " and "] {
        let parts = said.components(separatedBy: joint)
        guard parts.count > 1 else { continue }
        let orders = parts.map { understandAll($0) }
        if !orders.contains(where: \.isEmpty) { return orders.flatMap { $0 } }
    }
    return whole.map { [$0] } ?? []
}

/// Matches loosely worded requests, such as "turn the volume up a bit", to the closest fixed phrase.
private func closest(_ words: String) -> Order? {
    let filler: Set<String> = ["the", "my", "a", "an", "just", "now", "right", "for", "me", "to", "bit", "little", "of", "that", "this", "it", "some", "please", "again", "go", "ahead", "and", "is", "i", "want", "you", "would", "like"]
    func core(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)).subtracting(filler) }
    let said = core(words)
    // "Don't close the window" must never close it.
    guard said.count > 1, said.isDisjoint(with: ["not", "don't", "never", "dont", "without"]) else { return nil }
    let scored = phrases.map { phrase, order -> (Double, Order) in
        let p = core(phrase)
        return (p.count > 1 ? Double(p.intersection(said).count) / Double(p.union(said).count) : 0, order)
    }
    guard let best = scored.max(by: { $0.0 < $1.0 }), best.0 >= 0.66, !scored.contains(where: { $0.0 == best.0 && $0.1 != best.1 }) else { return nil }
    return best.1
}

/// Matches what was said to an order. nil when nothing fits.
public func understand(_ said: String) -> Order? {
    var original = said.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".?!,")))
        .replacingOccurrences(of: "’", with: "'")
    func drop(_ pattern: String) {
        while let r = original.range(of: pattern, options: [.regularExpression, .caseInsensitive]), !r.isEmpty { original.removeSubrange(r) }
    }
    drop("^(hey|okay|ok|vantage|advantage|please|can you|could you|would you|will you)[, ]+")
    // "Press play on Yellow" and "I want to hear Yellow" are "play Yellow".
    let asksSong = "^((press|hit|click|push) play on|(start|begin) playing|((i want to|i wanna|i'd like to|let me|let's) )?(listen to|hear)(?= (?!(me|it|you|your|about|what|how|why|this|that|a joke|a story)\\b))|throw on) +"
    if let r = original.range(of: asksSong, options: [.regularExpression, .caseInsensitive]) { original.replaceSubrange(r, with: "play ") }
    if original.lowercased().hasPrefix("play ") { drop(" (on|in|from|using) (spotify|apple music)$") }
    // Dictated text keeps its own "please".
    func rest(_ pattern: String) -> String? {
        guard let r = original.range(of: "^(\(pattern)) +", options: [.regularExpression, .caseInsensitive]) else { return nil }
        let tail = original[r.upperBound...].trimmingCharacters(in: .whitespaces)
        return tail.isEmpty ? nil : tail
    }
    if let order = transcription(original) { return order }
    if original.range(of: "^(i (need|want|have) to )?(write|send|compose) (an|a new|my) e-?mail$", options: [.regularExpression, .caseInsensitive]) != nil { return .email }
    if let text = rest("type out|type|write") { return .type(text) }
    if let lesson = rest("when i say|whenever i say|if i say") {
        return lessonParts(lesson).map { .teach($0, $1) } ?? .tell("I can learn that once the second half is something I can do. For example: when I say movie time, open Netflix and volume forty.")
    }
    if let fact = rest("remember that|remember") { return .remember(fact) }
    if let meant = rest("no i meant|no,? i said|no,? i meant|i meant|actually i meant|i said") { return .correct(meant) }
    if let (what, seconds) = reminder(original) { return .remind(what, seconds) }
    drop("[, ]+(please|vantage|for me)$")
    let words = original.lowercased()
    if let fixed = phrases[words] { return fixed }

    if let sum = arithmetic(words) { return .tell(sum) }
    let asksScreen = "^(what (does|do) (this|that|it|the screen|my screen) (say|mean)|(what's|what is) on (my|the) screen|read (me )?(the|my) screen"
        + "|(summarize|sum up|explain|translate) (this|that|it|the screen|my screen|this page|the page)|help me with (this|the screen|my screen|this page))( to me| for me| mean)?$"
        + "|^(what|who|where|when|why|how|which|is|are|does|do)('s|'re)? .*on (my|the) screen$"
    if words.range(of: asksScreen, options: .regularExpression) != nil { return .readScreen(original) }
    if words.range(of: "^(stop|pause|end) (the |my )?(speech|constructive|rebuttal|cross|cx)", options: .regularExpression) != nil { return .pauseClock }
    // High school policy lengths, unless another one is given.
    if words.range(of: "^(start|begin|time|set) .*(speech|constructive|rebuttal|cross|cx)", options: .regularExpression) != nil {
        return .speech(duration(words) ?? (words.contains("rebuttal") ? 300 : words.contains("cross") || words.contains("cx") ? 180 : 480))
    }
    if words.hasPrefix("do not ") || words.hasPrefix("don't ") || words.hasPrefix("never ") { return nil }
    if words.range(of: "^((open( up)?|go( in)?to|go to|switch to|check|show me|pull up|bring up|take me to|get) )?(my |the )?(e-?mails?|inbox|e-?mail inbox)$", options: .regularExpression) != nil { return .email }
    if let near = closest(words) { return near }
    if words.contains("timer"), let seconds = duration(words) { return .timer(seconds) }
    if words.contains("volume"), let n = words.split(whereSeparator: { !$0.isNumber }).first.flatMap({ Int($0) }) { return .volume(min(n, 100)) }
    if let label = rest("click on the|click on|click the|click|press the") { return .press(label) }
    if let key = rest("press|hit")?.lowercased() {
        let known = ["enter", "return", "escape", "tab", "space", "delete", "backspace", "up", "down", "left", "right"]
        return known.contains(key) ? .key(key) : .press(key)
    }
    if let query = rest("search google for|google search for|google search|google|search up|search for|search|look up") { return .search(query) }
    if let what = rest("forget about|forget that|forget") { return .forget(what) }
    if let song = rest("play me|play|put on") { return .play(songRequest(song)) }
    if words.hasPrefix("put "), words.hasSuffix(" on"), !["it", "that", "this"].contains(words.dropFirst(4).dropLast(3)) { return .play(songRequest(String(original.dropFirst(4).dropLast(3)))) }
    if let query = rest("tell me about") { return .ask("what is " + query) }
    if let name = rest("quit|close|exit") { return .quitApp(name.lowercased()) }
    if let name = rest("open up|open|launch|start|go to|switch to|show me|take me to|pull up")?.lowercased().replacingOccurrences(of: " dot ", with: ".") {
        if let site = ["google": "google.com", "gmail": "mail.google.com", "my gmail": "mail.google.com", "youtube": "youtube.com"][name] { return .openSite(site) }
        return !name.contains(" ") && name.contains(".") ? .openSite(name) : .openApp(name)
    }
    if words.range(of: "^(who|what|where|when|why|how|which|is|are|does|did|do)('s|'re)? ", options: .regularExpression) != nil { return .ask(original) }
    return nil
}

/// What follows the last "hey Vantage", or nil if it was not said. Speech recognition often hears a similar word.
public func afterWake(_ heard: String) -> String? {
    let call = "\\b(hey|hay|hi|okay|ok),? (vantage|van tage|advantage|vintage|vantages|vanity)\\b[,.!? ]*"
    var rest = heard[...], found = false
    while let r = rest.range(of: call, options: [.regularExpression, .caseInsensitive]) { rest = rest[r.upperBound...]; found = true }
    return found ? String(rest) : nil
}

/// Pieces to speak one after another, so the first is ready quickly.
public func spokenPieces(_ text: String) -> [String] {
    func split(_ s: String, _ pattern: String) -> [String] {
        s.replacingOccurrences(of: pattern, with: "$1\u{0}", options: .regularExpression).split(separator: "\u{0}").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    return split(text, "([.!?:;])\\s+|\\n+").flatMap { $0.count > 120 ? split($0, "(,)\\s+") : [$0] }.filter { $0.contains { $0.isLetter || $0.isNumber } }
}

/// "what is 17 times 24" or "15% of 80". nil for anything else.
func arithmetic(_ words: String) -> String? {
    let n = #"(-?[\d,]*\.?\d+)"#
    let pattern = "^(?:what's |what is |how much is |calculate )?\(n) ?(%? of|percent of|plus|minus|times|multiplied by|divided by|over|to the power of|[+\\-−x×*/÷^]) ?\(n)$"
    guard let m = try? NSRegularExpression(pattern: pattern).firstMatch(in: words, range: NSRange(words.startIndex..., in: words)) else { return nil }
    func part(_ i: Int) -> String { Range(m.range(at: i), in: words).map { String(words[$0]) } ?? "" }
    guard let a = Double(part(1).replacingOccurrences(of: ",", with: "")), let b = Double(part(3).replacingOccurrences(of: ",", with: "")) else { return nil }
    let result: Double
    switch part(2) {
    case "% of", "percent of": result = a / 100 * b
    case "plus", "+": result = a + b
    case "minus", "-", "−": result = a - b
    case "times", "multiplied by", "x", "×", "*": result = a * b
    case "divided by", "over", "/", "÷": result = a / b
    case "to the power of", "^": result = pow(a, b)
    default: return nil
    }
    guard result.isFinite else { return "That has no answer. Dividing by zero never ends well." }
    return "That's \(result.formatted(.number.precision(.fractionLength(0...4)).locale(Locale(identifier: "en_US"))))."
}

/// Orders the language model may give. It can mishear, so nothing that types, presses, deletes, closes or quits.
public func harmless(_ order: Order) -> Bool {
    switch order {
    case .openApp, .openSite, .volume, .volumeBy, .mute, .media, .scroll, .timer, .cancelTimers, .battery, .cpu, .time, .date, .nextEvent,
         .weather, .nowPlaying, .play, .email, .center, .keyboard(true), .draw, .practice, .debate, .speech, .prep, .pauseClock, .key("zoom in"), .key("zoom out"),
         .holograms, .hud, .notices, .clearNotices, .launcher, .identify, .window(.left), .window(.right), .window(.full), .window(.minimized),
         .key("new tab"), .key("go back"), .key("go forward"), .key("refresh"): true
    default: false
    }
}

/// Seconds in a phrase such as "10 minutes" or "an hour and 5 minutes".
private func duration(_ words: String) -> Int? {
    let names = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
                 "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "sixty": 60, "ninety": 90]
    var total = 0
    let parts = words.replacingOccurrences(of: "half an hour", with: "30 minutes").replacingOccurrences(of: "-", with: " ").split(separator: " ").map(String.init)
    for (amount, unit) in zip(parts, parts.dropFirst()) {
        guard let n = Int(amount) ?? names[amount] else { continue }
        for (name, size) in [("second", 1), ("minute", 60), ("hour", 3600)] where unit.hasPrefix(name) { total += min(n, 1000) * size }
    }
    return total > 0 && total <= 86400 ? total : nil
}

/// Short answers from Wikipedia. Goes online only when the user asks Vantage something.
public enum Knowledge {
    public static func answer(_ question: String, sentences: Int = 2) async throws -> String? {
        var url = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        url.queryItems = ["action": "query", "format": "json", "generator": "search", "gsrsearch": topic(question), "gsrlimit": "1",
                          "prop": "extracts", "exintro": "1", "explaintext": "1", "exsentences": String(sentences)].map { URLQueryItem(name: $0, value: $1) }
        var request = URLRequest(url: url.url!, timeoutInterval: 8)
        request.setValue("Vantage", forHTTPHeaderField: "User-Agent")
        return parse(try await URLSession(configuration: .ephemeral).data(for: request).0, limit: sentences * 300)
    }

    /// "who is Ada Lovelace" searches better as "Ada Lovelace".
    public static func topic(_ question: String) -> String {
        question.replacingOccurrences(of: "^(who|what|where|when)('s| is| are| was| were) (an? |the )?", with: "", options: [.regularExpression, .caseInsensitive])
    }

    public static func parse(_ data: Data, limit: Int = 600) -> String? {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let pages = (json?["query"] as? [String: Any])?["pages"] as? [String: [String: Any]]
        // Pronunciations and dates in brackets sound terrible read aloud.
        let text = (pages?.values.first?["extract"] as? String)?
            .replacingOccurrences(of: " ?\\([^()]*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? String(text!.prefix(limit)) : nil
    }
}

/// Vantage's ways of saying things, so it does not sound like a recording.
public enum Lines {
    public static let wake = ["At your service.", "I'm listening.", "Go ahead.", "Yes?", "Ready when you are."]
    public static let yes = ["Right away.", "Certainly.", "On it.", "Consider it done.", "Of course.", "As you wish."]
    public static let done = ["Done.", "All set.", "There we are.", "Complete."]
    public static let confused = ["I didn't quite follow that.", "That one's beyond me, I'm afraid.", "I'm not sure what you mean. Try saying help.", "Could you put that another way?"]
    public static let searching = ["Let me look into that.", "One moment.", "Searching now.", "Consulting the archives."]
    public static let onScreen = ["The results are on your screen.", "I've put what I found on your screen.", "Have a look at your screen."]
    public static let unseen = ["I can't make it out. Hold it closer to the camera.", "I'm not certain. Try turning it towards the light."]

    public static func reply(_ chat: Chat) -> [String] {
        switch chat {
        case .hello: ["Hello. All systems are ready.", "Good to see you.", "Hello there. What shall we do?", "Always here."]
        case .thanks: ["You're most welcome.", "My pleasure.", "Any time.", "Happy to help."]
        case .howAreYou: ["Running smoothly, thank you.", "All systems normal.", "Never better. My circuits are positively glowing."]
        case .whoAreYou: ["I'm Vantage. I live entirely on this Mac."]
        case .joke: ["I would tell you a joke about U D P, but you might not get it.", "Why did the computer catch a cold? It left its windows open.",
                     "There are ten kinds of people: those who understand binary, and those who don't.", "I tried to make a belt out of watches. It was a waist of time."]
        case .bye: ["Goodbye for now.", "I'll be right here.", "Until next time."]
        case .praise: ["You're too kind.", "I do try.", "Much appreciated."]
        }
    }
}

/// Whether this is, word for word, a complete fixed command.
func isFixed(_ said: String) -> Bool { phrases[said.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".?!,"))).replacingOccurrences(of: "’", with: "'")] != nil }

/// "movie time, open Netflix and volume 40" becomes the phrase and what it does. Without a comma, the first split that makes sense counts.
private func lessonParts(_ s: String) -> (String, String)? {
    func clean(_ s: some StringProtocol) -> String { s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "^(then |you should |i want you to |do )", with: "", options: [.regularExpression, .caseInsensitive]) }
    func works(_ s: String) -> Bool { let orders = understandAll(s); return !orders.isEmpty && !orders.contains { if case .ask = $0 { true } else if case .teach = $0 { true } else { false } } }
    if let comma = s.firstIndex(of: ","), comma > s.startIndex {
        let doing = clean(s[s.index(after: comma)...])
        if works(doing) { return (String(s[..<comma]), doing) }
    }
    let words = s.split(separator: " ")
    for i in 1..<max(words.count, 1) {
        let doing = clean(words[i...].joined(separator: " "))
        // Loose matching would find an order in almost any tail, so it has to begin like one.
        let first = words[i].lowercased()
        guard ["open", "play", "put", "set", "volume", "mute", "turn", "show", "hide", "close", "quit", "search", "google", "scroll", "window", "maximize", "minimize", "start", "stop", "press", "click", "type", "pop", "go", "launch", "remind", "then", "pause", "command"].contains(first) else { continue }
        if works(doing) { return (words[..<i].joined(separator: " ").trimmingCharacters(in: .punctuationCharacters), doing) }
    }
    return nil
}

/// "remind me to stretch in 10 minutes", or the other way round.
private func reminder(_ s: String) -> (String, Int)? {
    for (pattern, what, when) in [("^remind me to (.+) in (.+)$", 1, 2), ("^remind me in (.+?) to (.+)$", 2, 1)] {
        guard let m = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive).firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let a = Range(m.range(at: what), in: s), let b = Range(m.range(at: when), in: s), let seconds = duration(s[b].lowercased()) else { continue }
        return (String(s[a]), seconds)
    }
    return nil
}

/// "transcribe this", "write down what I say", or "transcribe dear Sam, I'm running late".
private func transcription(_ s: String) -> Order? {
    let s = s.replacingOccurrences(of: "^(i (need|want) you to|i'd like you to|start|begin) (?=transcri)", with: "", options: [.regularExpression, .caseInsensitive])
    let me = "what(ever)? i('m| am)? ?(say|saying|about to say|tell you)( to you)?"
    func whole(_ pattern: String) -> Bool { s.range(of: "^(\(pattern))$", options: [.regularExpression, .caseInsensitive]) != nil }
    if whole("(write|type|take|jot|note) down \(me)|(write|type|take|jot|note) (this|that|something) down") || whole("transcri(be|bing|ption)( (this|that|something|stuff|some stuff|for me|me|my voice|my words|\(me)))*") { return .transcribe(nil) }
    guard let r = s.range(of: "^transcribe[,:]? +", options: [.regularExpression, .caseInsensitive]) else { return nil }
    let text = String(s[r.upperBound...])
    if text.range(of: "^(this|that|the|my|a) ([a-z]+ )?(video|audio|meeting|call|song|podcast|lecture|recording|voice memo|file|clip)$", options: [.regularExpression, .caseInsensitive]) != nil {
        return .tell("I can only write down what you say to me, not sound from the Mac. Say transcribe this, then start talking.")
    }
    return .transcribe(text)
}

private func songRequest(_ s: String) -> Song {
    func part(_ pattern: String) -> String? {
        guard let m = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive).firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }
    if let list = part("^(?:my |the )?(.+) playlist$") ?? part("^(?:my |the )?playlist (?:called )?(.+)$") { return .playlist(list) }
    if let artist = part("^(?:some |any |more |a )?(?:music|songs?|track|something|anything|stuff) (?:by|from) (.+)$") ?? part("^(?:some|more) (.+)$") { return .artist(artist) }
    return .track(part("^(?:the |a )?song (?:called )?(.+)$") ?? s)
}

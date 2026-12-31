import Carbon.HIToolbox
import EventKit
import RidgelineCore
import SwiftUI

/// Types words into whatever you're using. macOS allows it with the Accessibility permission.
@MainActor enum Typist {
    static let mark: Int64 = 0x52494447 // on every key Ridgeline presses, so it never answers its own
    static func type(_ words: String, erasing count: Int = 0) {
        let source = CGEventSource(stateID: .privateState)
        func press(_ key: CGKeyCode, _ text: [UniChar]) {
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
                event.flags = []
                if !text.isEmpty { event.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text) }
                event.setIntegerValueField(.eventSourceUserData, value: mark)
                event.post(tap: .cghidEventTap)
            }
        }
        for _ in 0..<count { press(CGKeyCode(kVK_Delete), []) }
        for one in words { one == "\n" ? press(CGKeyCode(kVK_Return), []) : press(0, Array(String(one).utf16)) } // a whole emoji at a time
    }
}

// MARK: Emoji and symbols

@MainActor final class Emoji: ObservableObject {
    struct Sign: Identifiable, Equatable { let sign: String, group: String, name: String, more: String; var id: String { group + sign } }
    @Published var query = "" { didSet { picked = 0 } }
    @Published var group = "" { didSet { picked = 0 } }
    @Published fileprivate(set) var picked = 0
    @Published private(set) var loved = Prefs.store.stringArray(forKey: "emojiLoved") ?? []
    @Published private(set) var recent = Prefs.store.stringArray(forKey: "emojiRecent") ?? []
    var say: (String) -> Void = { _ in }
    static let across = 14
    private static let all: [Sign] = ((try? String(contentsOf: Pictures.folder.appendingPathComponent("emoji.tsv"), encoding: .utf8)) ?? "").split(separator: "\n").compactMap {
        let parts = $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        return parts.count == 4 ? Sign(sign: parts[0], group: parts[1], name: parts[2], more: parts[3]) : nil
    }
    private static let byName = Dictionary(all.map { ($0.sign, $0) }, uniquingKeysWith: { first, _ in first })
    /// Each group, with its first sign to stand for it.
    static let faces = all.reduce(into: [(name: String, face: String)]()) { if $0.last?.name != $1.group { $0.append(($1.group, $1.sign)) } }

    var shown: [Sign] {
        let word = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !word.isEmpty {
            // Names that start with the word come first, then any other match.
            let hits = Self.all.filter { $0.name.contains(word) || $0.more.contains(word) || $0.sign == word }
            let first = { (one: Sign) in one.name == word ? 0 : self.loved.contains(one.sign) ? 1 : one.name.hasPrefix(word) ? 2 : one.name.contains(word) ? 3 : 4 }
            return hits.enumerated().sorted { (first($0.element), $0.offset) < (first($1.element), $1.offset) }.prefix(140).map(\.element)
        }
        if !group.isEmpty { return Self.all.filter { $0.group == group } }
        let mine = loved + recent.filter { !loved.contains($0) }
        return mine.compactMap { Self.byName[$0] } + Self.all.filter { !mine.contains($0.sign) }.prefix(Self.across * 5)
    }

    func love(_ one: Sign) {
        if loved.contains(one.sign) { loved.removeAll { $0 == one.sign } } else { loved.insert(one.sign, at: 0) }
        Prefs.store.set(loved, forKey: "emojiLoved")
    }

    func use(_ one: Sign) {
        recent = Array(([one.sign] + recent.filter { $0 != one.sign }).prefix(28))
        Prefs.store.set(recent, forKey: "emojiRecent")
        guard Snapper.allowed else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(one.sign, forType: .string)
            return say("\(one.sign) copied. Press ⌘V to paste it")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { Typist.type(one.sign) } // once your app has the keyboard again
    }

    func key(_ event: NSEvent, _ close: () -> Void) -> Bool {
        let all = shown
        switch Int(event.keyCode) {
        case kVK_RightArrow: picked = min(picked + 1, max(all.count - 1, 0))
        case kVK_LeftArrow: picked = max(picked - 1, 0)
        case kVK_DownArrow: picked = min(picked + Self.across, max(all.count - 1, 0))
        case kVK_UpArrow: picked = max(picked - Self.across, 0)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard all.indices.contains(picked) else { return true }
            if event.modifierFlags.contains(.option) { love(all[picked]) } else { close(); use(all[picked]) }
        default: return false
        }
        return true
    }
}

struct EmojiView: View {
    @ObservedObject var emoji: Emoji
    let close: () -> Void
    @FocusState private var typing: Bool
    var body: some View {
        let all = emoji.shown, one = all.indices.contains(emoji.picked) ? all[emoji.picked] : nil
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 18) {
                TextField("Search", text: $emoji.query, prompt: Text("Search emoji and symbols").foregroundColor(quiet)).textFieldStyle(.plain).font(.system(size: 22, weight: .light)).focused($typing)
                Text(one.map { "\($0.name)\(emoji.loved.contains($0.sign) ? ", a favorite" : "")" } ?? "Nothing found").foregroundStyle(quiet).lineLimit(1)
            }
            ScrollViewReader { page in
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: 4), count: Emoji.across), spacing: 4) {
                        ForEach(Array(all.enumerated()), id: \.element.id) { at, one in
                            Button { close(); emoji.use(one) } label: {
                                Text(one.sign).font(.system(size: 28)).frame(width: 50, height: 46).background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(at == emoji.picked ? 0.18 : 0)))
                                    .overlay(alignment: .topTrailing) { if emoji.loved.contains(one.sign) { Circle().fill(warm).frame(width: 5, height: 5).padding(5) } }.contentShape(Rectangle())
                            }
                            .whileHovered { if $0 { emoji.picked = at } }.accessibilityLabel(one.name)
                            .contextMenu { Button(emoji.loved.contains(one.sign) ? "Remove from Favorites" : "Add to Favorites") { emoji.love(one) } }
                            .id(at)
                        }
                    }
                }
                .frame(height: 246).onChange(of: emoji.picked) { _, at in page.scrollTo(at) }
            }
            HStack(spacing: 4) {
                ForEach([(name: "", face: "★")] + Emoji.faces, id: \.name) { name, face in
                    Button { emoji.group = name; emoji.query = "" } label: { Text(face).font(.system(size: 17)).frame(width: 38, height: 32).background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(emoji.group == name ? 0.16 : 0))).contentShape(Rectangle()) }
                        .help(name.isEmpty ? "Yours" : name).accessibilityLabel(name.isEmpty ? "Yours" : name)
                }
            }
            Text("Return types it. Option Return keeps it as a favorite.").foregroundStyle(quiet)
        }
        .frame(width: 756, alignment: .leading).padding(.bottom, 70).onAppear { typing = true; emoji.query = ""; emoji.group = "" }
    }
}

// MARK: Snippets

/// Type a short word such as ;mail and it becomes the long one. Keys are only compared with your own list, a few at a time, and never kept.
@MainActor final class Snippets {
    struct One: Codable, Equatable, Identifiable { var id = UUID(), short: String, long: String }
    static var all: [One] {
        get { Prefs.store.data(forKey: "snippetList").flatMap { try? JSONDecoder().decode([One].self, from: $0) } ?? [] }
        set { Prefs.store.set(try? JSONEncoder().encode(newValue), forKey: "snippetList") }
    }
    private var monitor: Any?, typed = "", list: [One] = []

    func match() {
        list = Self.all.filter { $0.short.count > 1 && !$0.long.isEmpty }
        let on = Prefs.on("snippets") && !list.isEmpty && Snapper.allowed
        if on, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in MainActor.assumeIsolated { self?.pressed(event) } }
        } else if !on, let old = monitor { NSEvent.removeMonitor(old); monitor = nil; typed = "" }
    }

    private func pressed(_ event: NSEvent) {
        guard event.type == .keyDown, !event.modifierFlags.contains(.command), !event.modifierFlags.contains(.control), event.cgEvent?.getIntegerValueField(.eventSourceUserData) != Typist.mark, !IsSecureEventInputEnabled() else { typed = ""; return }
        if event.keyCode == UInt16(kVK_Delete) { _ = typed.popLast(); return }
        guard let more = event.characters, more.count == 1, let one = more.first, !one.isNewline, one != "\t", one != "\u{1B}" else { typed = ""; return }
        typed = String((typed + more).suffix(40))
        guard let hit = list.first(where: { typed.hasSuffix($0.short) }) else { return }
        typed = ""
        let now = Date(), words = hit.long.replacingOccurrences(of: "{date}", with: now.formatted(date: .long, time: .omitted)).replacingOccurrences(of: "{time}", with: now.formatted(date: .omitted, time: .shortened))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { Typist.type(words, erasing: hit.short.count) }
    }
}

// MARK: Quick capture

/// A line you type goes where it belongs: something with a time onto today's calendar and the ridge, anything else into the notch's notes.
@MainActor enum Capture {
    static func keep(_ line: String) async -> String {
        let found = captured(line.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !found.title.isEmpty else { return "Nothing to keep" }
        if let date = found.date {
            guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { note(line); Permissions.ask(.calendar); return "Kept in your notes until Ridgeline can use your calendar" }
            let event = EKEvent(eventStore: Model.calendar)
            event.title = found.title
            event.startDate = date
            event.endDate = date.addingTimeInterval(3600)
            event.calendar = Model.calendar.defaultCalendarForNewEvents
            if event.calendar != nil, (try? Model.calendar.save(event, span: .thisEvent)) != nil {
                return "\(found.title), \(date.formatted(Calendar.current.isDateInToday(date) ? .dateTime.hour().minute() : .dateTime.weekday().hour().minute()))"
            }
            note(line)
            return "Your calendar didn't take it, so it's in your notes"
        }
        note(line)
        return "Kept in your notes"
    }
    private static func note(_ line: String) { Notes.add((Notes.opener ?? "") + line + "\n") }
}

// MARK: The mouse wheel

/// A mouse wheel that turns the other way from the trackpad. macOS has one setting for both.
@MainActor final class WheelWay {
    private var tap: CFMachPort?, source: CFRunLoopSource?
    func match() {
        let on = Prefs.on("wheelFlip") && Snapper.allowed
        if on, tap == nil {
            tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << CGEventType.scrollWheel.rawValue, callback: { _, _, event, _ in
                if event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 { // trackpads and Magic Mouse scroll smoothly and are left alone
                    for field in [CGEventField.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1] { event.setIntegerValueField(field, value: -event.getIntegerValueField(field)) }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: nil)
            guard let tap else { return }
            source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        } else if !on, let old = tap {
            CGEvent.tapEnable(tap: old, enable: false)
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            CFMachPortInvalidate(old)
            (tap, source) = (nil, nil)
        } else if let tap, !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
    }
}

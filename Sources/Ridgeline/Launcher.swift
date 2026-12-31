import Carbon.HIToolbox
import RidgelineCore
import SwiftUI

struct Hit: Identifiable {
    let name: String, url: URL
    var kind = "", detail = "", icon: NSImage?, run: (() -> Void)?
    var help = false // a place left to look, not something found
    var id: String { kind + name + detail + url.absoluteString }
}

@MainActor final class Launcher: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { search() } } } // the text field writes the same words back
    @Published var hits: [Hit] = [] { didSet { sized() } }
    @Published var selected = 0
    @Published private(set) var wish: Wish? // what a sentence was understood to ask for
    @Published private(set) var busy = false { didSet { sized() } }
    var none: Bool { !busy && !query.isEmpty && hits.allSatisfy(\.help) }
    /// Rows there's room for. It doesn't shrink while more may come, so typing doesn't make the notch jump.
    private(set) var rows = 0
    private func sized() { rows = max(min(hits.count, 6), busy ? rows : 0); changed() }
    /// It opens from the notch, unless that or the setting is off.
    var notch: (show: () -> Void, hide: () -> Void) = ({}, {}), changed: () -> Void = {}
    private var hosted = false
    var act: (Act) -> Void = { _ in }, events: () -> [Model.Item] = { [] }
    private var items: [Hit] = [], finding: Task<Void, Never>?, messages: Task<[Library.Message], Never>?
    private var panel: LauncherPanel!

    init() {
        panel = LauncherPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.launcher = self
        panel.isReleasedWhenClosed = false
        panel.level = .modalPanel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: LauncherView(launcher: self))
    }

    func toggle() {
        if panel.isVisible || hosted { return close() }
        items = installedApps()
        query = ""
        if Prefs.on("searchAll") { messages = Task.detached { Library.readMessages(limit: 6000) } }
        if Prefs.on("notch"), Prefs.on("plainFind") { hosted = true; return notch.show() }
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        let size = NSSize(width: 640, height: 520)
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - screen.frame.height * 0.17 - size.height,
                              width: size.width, height: size.height), display: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel.orderOut(nil)
        if hosted { hosted = false; notch.hide() }
        finding?.cancel()
        messages = nil // nothing read for a search outlives it
    }

    func open(_ hit: Hit) {
        close()
        if let run = hit.run { run() } else { NSWorkspace.shared.open(hit.url) }
    }

    /// true when the key was for the list and not for the text.
    func handle(key: Int) -> Bool {
        switch key {
        case kVK_Escape: close()
        case kVK_DownArrow: selected = min(selected + 1, max(hits.count - 1, 0))
        case kVK_UpArrow: selected = max(selected - 1, 0)
        case kVK_Return, kVK_ANSI_KeypadEnter: if hits.indices.contains(selected) { open(hits[selected]) }
        default: return false
        }
        return true
    }

    /// Apps show at once. Everything else follows as it's found, without moving what's already there.
    private func search() {
        finding?.cancel()
        selected = 0
        let word = query.trimmingCharacters(in: .whitespaces)
        busy = word.count > 1 && Prefs.on("searchAll")
        wish = Prefs.on("searchAll") && Prefs.on("plainFind") ? understood(word) : nil
        let acts = Act.allCases
        let mine = rank(word, in: acts.map(\.rawValue)).prefix(2).map { at in Hit(name: acts[at].rawValue, url: URL(fileURLWithPath: "/"), kind: "Ridgeline", icon: NSImage(systemSymbolName: acts[at].icon, accessibilityDescription: nil), run: { [act] in act(acts[at]) }) }
        let apps = rank(word, in: items.map(\.name)).prefix(4).map { items[$0] }
        hits = Array((apps + mine).prefix(5))
        if let sum = answer(word) { hits.insert(Hit(name: sum, url: URL(fileURLWithPath: "/"), kind: "Return copies it", detail: word, icon: NSImage(systemSymbolName: "equal", accessibilityDescription: nil), run: { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(sum, forType: .string) }), at: 0) }
        guard busy else { return }
        let wish = wish
        finding = Task {
            try? await Task.sleep(for: .milliseconds(wish == nil ? 140 : 300)) // until you stop typing
            if let wish, !Task.isCancelled { await look(for: wish) }
            if hits.isEmpty || wish == nil, !Task.isCancelled { await look(for: word) }
            guard !Task.isCancelled else { return }
            if let wish { hits += helps(wish) }
            busy = false
        }
    }

    /// What a sentence asks for. Pictures come in as they're recognized.
    private func look(for wish: Wish) async {
        func add(_ found: [Find.Found]) {
            hits += found.filter { one in one.file == nil || !hits.contains { $0.url == one.file } }.map { one in
                Hit(name: one.name, url: one.file ?? URL(fileURLWithPath: "/" + one.name), detail: one.detail, icon: one.thumb.map { NSImage(cgImage: $0, size: .zero) }, run: one.photo == nil ? nil : { Find.open(one) })
            }
        }
        let files = await Task.detached { Find.files(wish) }.value
        guard !Task.isCancelled else { return }
        add(files)
        let notes = await Task.detached { Find.notes(wish) }.value, texts = Find.messages(wish, in: await messages?.value ?? [])
        guard !Task.isCancelled else { return }
        hits += notes.map { note in Hit(name: note.title, url: URL(fileURLWithPath: "/"), detail: "In Notes, changed \(dayWords(note.date)) at \(note.date.formatted(date: .omitted, time: .shortened))", icon: appIcon("com.apple.Notes"), run: { Library.open(note) }) }
        hits += texts.map { text in Hit(name: text.words, url: URL(fileURLWithPath: "/"), detail: "\(text.mine ? "You to " : "")\(text.who), in Messages, \(dayWords(text.date))", icon: appIcon("com.apple.MobileSMS"), run: { Library.open(text) }) }
        let (found, send) = AsyncStream.makeStream(of: Find.Found.self)
        let looking = Task.detached(priority: .utility) { Find.pictures(wish) { send.yield($0) }; send.finish() }
        await withTaskCancellationHandler {
            for await one in found where !Task.isCancelled { if hits.count < 40 { add([one]) } else { looking.cancel() } }
        } onCancel: { looking.cancel() }
    }

    /// What's left to try, such as a permission that's off or mail, which only Gmail itself can search.
    private func helps(_ wish: Wish) -> [Hit] {
        func row(_ name: String, _ detail: String, _ icon: String, _ run: @escaping () -> Void) -> Hit { Hit(name: name, url: URL(fileURLWithPath: "/"), detail: detail, icon: NSImage(systemSymbolName: icon, accessibilityDescription: nil), run: run, help: true) }
        var rows: [Hit] = []
        if !wish.who.isEmpty || wish.kind == .message || wish.kind == .note, !Library.allowed { rows.append(row("Look in Messages and Notes too", "Needs Full Disk Access. This takes you there", "lock", Library.askForIt)) }
        if [.photo, .shot, .video].contains(wish.kind), wish.who.isEmpty, wish.place.isEmpty, Permissions.photos.state != .on { rows.append(row("Look in Photos too", "Needs your permission. This takes you there", "photo.on.rectangle") { Permissions.ask(.photos) }) }
        if wish.kind == .mail || !wish.who.isEmpty && wish.kind != .message, var link = URLComponents(string: "https://mail.google.com/mail/") {
            link.queryItems = Prefs.text("dueAddress").isEmpty ? nil : [URLQueryItem(name: "authuser", value: Prefs.text("dueAddress"))]
            link.percentEncodedFragment = "search/" + (mailSearch(wish).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
            if let url = link.url { rows.append(row("Look in Gmail", mailSearch(wish), "envelope") { NSWorkspace.shared.open(url) }) }
        }
        return rows
    }

    /// Every place that has the word itself.
    private func look(for word: String) async {
        let days = events(), messages = messages
        let coming = days.filter { $0.title.localizedCaseInsensitiveContains(word) }.prefix(2).map { item in
            Hit(name: item.title, url: URL(fileURLWithPath: "/"), kind: "Calendar", detail: item.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()), icon: appIcon("com.apple.iCal"), run: { openID("com.apple.iCal") })
        }
        hits += coming
        let notes = await Task.detached { Library.readNotes(matching: word, limit: 3) }.value
        let own = Notes.read().filter { ($0.name + $0.text).localizedCaseInsensitiveContains(word) }.prefix(1)
        guard !Task.isCancelled else { return }
        hits += notes.map { note in Hit(name: note.title, url: URL(fileURLWithPath: "/"), kind: "Notes", detail: note.words, icon: appIcon("com.apple.Notes"), run: { Library.open(note) }) }
        hits += own.map { page in Hit(name: page.name, url: URL(fileURLWithPath: "/"), kind: "Notch notes", detail: String(page.text.prefix(80)), icon: NSImage(systemSymbolName: "pencil", accessibilityDescription: nil), run: { [act] in act(.notes) }) }
        let texts = await messages?.value ?? []
        guard !Task.isCancelled else { return }
        hits += texts.lazy.filter { $0.words.localizedCaseInsensitiveContains(word) || $0.who.localizedCaseInsensitiveContains(word) }.prefix(3).map { text in
            Hit(name: text.words, url: URL(fileURLWithPath: "/"), kind: "Messages", detail: (text.mine ? "You to " : "") + text.who + ", " + ago(text.date), icon: appIcon("com.apple.MobileSMS"), run: { Library.open(text) })
        }
        let files = await Task.detached { Self.files(word) }.value
        guard !Task.isCancelled else { return }
        hits += files.map { Hit(name: $0.lastPathComponent, url: $0, kind: "Files", detail: ($0.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath) }
    }

    /// Spotlight's own index, for file names in your home folder.
    private nonisolated static func files(_ word: String) -> [URL] {
        let plain = word.filter { !"\"'\\*".contains($0) }
        guard !plain.isEmpty, let ask = MDQueryCreate(nil, "kMDItemFSName == \"*\(plain)*\"cd && kMDItemContentType != \"com.apple.application-bundle\"" as CFString, nil, [kMDItemLastUsedDate] as CFArray) else { return [] }
        MDQuerySetSearchScope(ask, [FileManager.default.homeDirectoryForCurrentUser.path] as CFArray, 0)
        MDQuerySetMaxCount(ask, 60)
        guard MDQueryExecute(ask, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        let found = (0..<MDQueryGetResultCount(ask)).compactMap { at in MDQueryGetResultAtIndex(ask, at).flatMap { MDItemCopyAttribute(Unmanaged<MDItem>.fromOpaque($0).takeUnretainedValue(), kMDItemPath) as? String } }
        return found.filter { !$0.contains("/Library/") && !$0.contains("/node_modules/") && !$0.contains("/.") }.sorted { $0.count < $1.count }.prefix(4).map { URL(fileURLWithPath: $0) }
    }

    private func installedApps() -> [Hit] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var found: [Hit] = []
        for folder in ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                       "\(home)/Applications", "/System/Library/CoreServices/Finder.app"] {
            let url = URL(fileURLWithPath: folder)
            let inside = url.pathExtension == "app" ? [url]
                : (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            for item in inside {
                if item.pathExtension == "app" {
                    found.append(Hit(name: item.deletingPathExtension().lastPathComponent, url: item))
                } else if folder == "/Applications", item.hasDirectoryPath { // suites such as Adobe's keep apps one folder down
                    let nested = (try? FileManager.default.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)) ?? []
                    found += nested.filter { $0.pathExtension == "app" }
                        .map { Hit(name: $0.deletingPathExtension().lastPathComponent, url: $0) }
                }
            }
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.url.path).inserted }
    }
}

final class LauncherPanel: NSPanel {
    weak var launcher: Launcher?
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        // While an input method is composing text, Return and the arrows belong to it.
        let composing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
        if event.type == .keyDown, !composing, launcher?.handle(key: Int(event.keyCode)) == true { return }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        launcher?.close()
    }
}

private struct LauncherView: View {
    @ObservedObject var launcher: Launcher
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search everything", text: $launcher.query)
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.white)
                .focused($typing)
                .padding(.horizontal, 14)
                .frame(height: 48)
            ForEach(Array(launcher.hits.prefix(12).enumerated()), id: \.element.id) { index, hit in
                Button { launcher.open(hit) } label: {
                    HStack(spacing: 12) {
                        Image(nsImage: hit.icon ?? NSWorkspace.shared.icon(forFile: hit.url.path)).resizable().scaledToFit().frame(width: 22, height: 22).foregroundStyle(bright)
                        Text(hit.name.replacingOccurrences(of: "\n", with: " ")).foregroundStyle(bright).layoutPriority(1)
                        if !hit.detail.isEmpty { Text(hit.detail.replacingOccurrences(of: "\n", with: " ")).foregroundStyle(quiet) }
                        Spacer(minLength: 0)
                        Text(hit.kind).foregroundStyle(quiet).fixedSize()
                    }
                    .lineLimit(1)
                    .font(.system(size: 13))
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(index == launcher.selected ? 0.09 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .whileHovered { if $0 { launcher.selected = index } }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.06, green: 0.09, blue: 0.12).opacity(0.94)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.1)))
        .environment(\.colorScheme, .dark)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { typing = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in typing = true }
    }
}

extension Notification.Name {
    static let powerChanged = Notification.Name("RidgelinePowerChanged")
}

/// The same search, hanging from the notch: big light words, what they were understood to mean, and what was found.
struct FindPanel: View {
    @ObservedObject var launcher: Launcher
    let tint: Color
    @FocusState private var typing: Bool
    fileprivate static let row: CGFloat = 58
    static func height(_ launcher: Launcher) -> CGFloat {
        let line = launcher.query.isEmpty ? 0 : launcher.busy || launcher.none ? CGFloat(34) : 0
        return 64 + (launcher.wish == nil ? 0 : 38) + row * CGFloat(launcher.rows) + line + (launcher.query.isEmpty ? 6 : 22)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Find anything", text: $launcher.query, prompt: Text("Find anything").foregroundColor(quiet)).textFieldStyle(.plain).font(.system(size: 30, weight: .light)).tracking(-0.3).foregroundStyle(.white).focused($typing).frame(height: 60)
            if let wish = launcher.wish {
                HStack(spacing: 18) { ForEach(wish.chips, id: \.self) { Text($0).foregroundStyle(tint) } }.font(.system(size: 15)).lineLimit(1).frame(height: 38, alignment: .top).accessibilityElement(children: .combine).accessibilityLabel("Looking for " + wish.chips.joined(separator: ", "))
            }
            if launcher.none { Text("Nothing found").foregroundStyle(quiet).font(.system(size: 15)).frame(height: 34, alignment: .top) }
            ScrollViewReader { list in
                ScrollView { LazyVStack(spacing: 0) { ForEach(Array(launcher.hits.enumerated()), id: \.element.id) { at, hit in line(at, hit) } } }
                    .scrollIndicators(.never).scrollDisabled(launcher.hits.count <= 6).frame(height: Self.row * CGFloat(min(launcher.hits.count, 6)), alignment: .top)
                    .onChange(of: launcher.selected) { _, at in if launcher.hits.indices.contains(at) { list.scrollTo(launcher.hits[at].id) } }
            }
            if launcher.busy { Text(launcher.wish?.kind == .photo ? "Looking through your pictures" : "Looking").foregroundStyle(quiet).font(.system(size: 15)).frame(height: 34) }
        }
        .onAppear { typing = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in typing = true }
    }

    private func line(_ at: Int, _ hit: Hit) -> some View {
        Button { launcher.open(hit) } label: {
            HStack(spacing: 16) {
                Image(nsImage: hit.icon ?? NSWorkspace.shared.icon(forFile: hit.url.path)).resizable().scaledToFill().frame(width: 38, height: 38).clipShape(RoundedRectangle(cornerRadius: 5)).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(hit.name.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 17)).foregroundStyle(at == launcher.selected ? .white : bright)
                    let second = [hit.kind, hit.detail].filter { !$0.isEmpty }.joined(separator: ", ")
                    if !second.isEmpty { Text(second.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 15)).foregroundStyle(quiet) }
                }
                .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if at == launcher.selected { Image(systemName: "return").foregroundStyle(quiet).accessibilityHidden(true) }
            }
            .frame(height: Self.row).contentShape(Rectangle())
        }
        .buttonStyle(.plain).whileHovered { if $0 { launcher.selected = at } }
        .accessibilityAddTraits(at == launcher.selected ? .isSelected : [])
    }
}

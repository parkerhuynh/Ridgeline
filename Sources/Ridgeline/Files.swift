import QuickLookUI
import RidgelineCore
import SwiftUI

/// Ridgeline's own file windows, in place of Finder's. Finder keeps running underneath, because macOS uses it to draw the desktop.
@MainActor enum Files {
    static var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }
    fileprivate static var windows: [FilesWindow] = []
    static var isOpen: Bool { !windows.isEmpty }
    static let home = FileManager.default.homeDirectoryForCurrentUser, trash = home.appendingPathComponent(".Trash")
    static let icloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
    static let recents = URL(string: "ridgeline:///Recents")! // a place to be, but not a folder
    /// Everything with one color.
    static func tag(_ number: Int) -> URL { URL(string: "ridgeline:///Tags/\(number)")! }

    /// Goes to a folder in the window that's already open, in a tab of its own, or in a new window.
    static func open(_ folder: URL? = nil, picking: [URL] = [], anew: Bool = false) {
        if !anew, let window = windows.last {
            if let folder { window.tabs.visit(folder, picking: picking) }
            return show(window)
        }
        open(Browser(folder ?? recents, picking: picking))
    }
    static func open(_ browser: Browser) {
        let window = FilesWindow(browser)
        window.setFrameAutosaveName("files")
        if let last = windows.last { window.setFrame(last.frame.offsetBy(dx: 28, dy: -28), display: false) }
        windows.append(window)
        show(window)
    }
    static func tab(_ folder: URL) { windows.last?.tabs.add(Browser(folder, picking: [])) }
    private static func show(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Shows files where they are.
    static func reveal(_ files: [URL]) {
        guard Prefs.on("ownFiles"), let first = files.first else { return NSWorkspace.shared.activateFileViewerSelecting(files) }
        let folder = first.deletingLastPathComponent()
        open(folder, picking: files.filter { $0.deletingLastPathComponent() == folder })
    }

    // MARK: Finder

    private static var asking = false, told = false
    private(set) static var theirs = false

    /// When Finder opens a window, whoever asked for it, the same folder opens here and Finder's closes.
    static func match() {
        guard Prefs.on("ownFiles"), !asking else { return }
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first, !Windows.open(of: finder.processIdentifier).isEmpty else { return theirs = false }
        guard !theirs else { return }
        asking = true
        Task {
            var said = "", found = finderWindows("")
            for _ in 0..<4 { // a window that's still being made has no folder yet
                said = await Task.detached { String(decoding: ask("/usr/bin/osascript", ["-e", script]), as: UTF8.self) }.value
                found = finderWindows(said)
                if !found.folders.isEmpty || !said.contains("done") { break }
                try? await Task.sleep(for: .milliseconds(150))
            }
            asking = false
            for folder in found.folders { open(folder, picking: found.picked.filter { $0.deletingLastPathComponent().path == folder.path }) }
            // Anything it says ends with this, so nothing at all means macOS wouldn't let Ridgeline ask.
            if !said.contains("done"), !told {
                told = true
                say("macOS needs your OK to swap Finder's windows", "Open Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }
            }
            if found.folders.isEmpty { theirs = true } // a search or an info window, which stay Finder's
        }
    }
    nonisolated private static let script = """
    tell application "Finder"
        set out to ""
        try
            repeat with one in (get selection)
                set out to out & "S" & tab & (URL of one) & linefeed
            end repeat
        end try
        repeat with one in (get every Finder window)
            try
                set out to out & "W" & tab & (URL of (target of one)) & linefeed
                close one
            end try
        end repeat
        return out & "done"
    end tell
    """

    /// Apple's own Finder, until its windows are closed again.
    static func apple(_ folder: URL) {
        theirs = true
        NSWorkspace.shared.open([folder], withApplicationAt: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), configuration: NSWorkspace.OpenConfiguration())
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { theirs = true }
    }

    /// Finder's own Get Info window.
    static func info(_ files: [URL]) {
        theirs = true
        let words = """
        on run paths
            repeat with one in paths
                set it_ to (POSIX file (one as text)) as alias
                tell application "Finder" to open information window of it_
            end repeat
            tell application "Finder" to activate
        end run
        """, paths = files.prefix(10).map(\.path)
        Task.detached { _ = ask("/usr/bin/osascript", ["-e", words] + paths) }
    }
}

struct Entry: Identifiable, Equatable, Sendable {
    let url: URL, name: String, folder: Bool, size: Int?, changed: Date, kind: String, away: Bool, tags: [String]
    var colors: [Int] { tagColors(tags) }
    var id: URL { url }

    static let keys: Set<URLResourceKey> = [.localizedNameKey, .isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey]
    /// Recents shows when you last used a file in place of when it changed.
    init(_ url: URL, used: Date? = nil) {
        let about = try? url.resourceValues(forKeys: Self.keys)
        self.url = url
        name = about?.localizedName ?? url.lastPathComponent
        folder = about?.isDirectory == true && about?.isPackage != true
        size = about?.isDirectory == true ? nil : about?.fileSize
        changed = used ?? about?.contentModificationDate ?? .distantPast
        kind = about?.localizedTypeDescription ?? ""
        var facts = stat()
        away = lstat(url.path, &facts) == 0 && facts.st_flags & 0x4000_0000 != 0 // SF_DATALESS: still in the cloud
        tags = Self.tags(url)
    }

    // MARK: Color tags

    private static let tagKey = "com.apple.metadata:_kMDItemUserTags"
    /// With their colors, which macOS's own way to ask leaves out.
    static func tags(_ file: URL) -> [String] {
        let long = getxattr(file.path, tagKey, nil, 0, 0, XATTR_NOFOLLOW)
        guard long > 0 else { return [] }
        var saved = Data(count: long)
        guard saved.withUnsafeMutableBytes({ getxattr(file.path, tagKey, $0.baseAddress, long, 0, XATTR_NOFOLLOW) }) == long else { return [] }
        return (try? PropertyListSerialization.propertyList(from: saved, format: nil)) as? [String] ?? []
    }
    static func tag(_ file: URL, _ tags: [String]) throws {
        // macOS's own way keeps Finder up to date but forgets the colors of tags you've renamed, so those are put back after.
        try (file as NSURL).setResourceValue(tags.map { String($0.prefix { $0 != "\n" }) }, forKey: .tagNamesKey)
        guard !tags.isEmpty else { return }
        let saved = try PropertyListSerialization.data(fromPropertyList: tags, format: .binary, options: 0)
        guard saved.withUnsafeBytes({ setxattr(file.path, tagKey, $0.baseAddress, saved.count, 0, XATTR_NOFOLLOW) }) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}

/// A line in the list: a file, and how many opened folders it's inside.
struct Row: Equatable { let entry: Entry, deep: Int }

/// The address as a folder's listing gives it. One made before a folder was there lacks its last slash, and then the two aren't equal.
private func onDisk(_ file: URL) -> URL { URL(fileURLWithPath: file.path).standardizedFileURL }

/// One window's place, and everything it can do to files. Nothing is ever written over, and the Trash is as far as anything goes.
@MainActor final class Browser: ObservableObject {
    enum Order: String, CaseIterable { case name = "Name", changed = "Date", size = "Size", kind = "Kind" }
    @Published private(set) var place: URL
    @Published private(set) var entries: [Entry] = []
    @Published private var unfolded: Set<URL> = [] // folders opened in the list
    @Published private var inside: [URL: [Entry]] = [:]
    /// The folders opened one after another in columns, each inside the one before.
    @Published private(set) var trail: [URL] = [] { didSet { unfolded = Set(trail) } }
    var reaching: Int? // the column an arrow key is on its way to
    @Published var picked: Set<URL> = []
    @Published var typed = ""
    @Published private(set) var said = ""
    private var placed = ""
    @Published private(set) var busy = ""
    @Published var renaming: URL?
    @Published private(set) var closed = false // macOS won't let Ridgeline look in here
    @Published private(set) var back: [URL] = []
    @Published private(set) var ahead: [URL] = []
    let undo = UndoManager()
    var scrolled: (at: CGPoint, list: Bool)? // where you were, for when you come back to this tab
    private var watches: [URL: DispatchSourceFileSystemObject] = [:], soon: DispatchWorkItem?, wanted: Set<URL> = [], turn = 0

    init(_ place: URL, picking: [URL]) {
        self.place = place.standardizedFileURL
        wanted = Set(picking.map(onDisk))
        look()
    }
    deinit { watches.values.forEach { $0.cancel() } }

    var rows: [Row] {
        var all: [Row] = []
        func add(_ some: [Entry], _ deep: Int) {
            for one in some {
                all.append(Row(entry: one, deep: deep))
                if folds, unfolded.contains(one.url), let more = inside[one.url] { add(more, deep + 1) }
            }
        }
        add(entries, 0)
        return all
    }
    var chosen: [Entry] { rows.map(\.entry).filter { picked.contains($0.url) } }
    /// Recents and search show files from all over. Everywhere else is one folder.
    var folds: Bool { place.isFileURL && typed.isEmpty }
    /// The folder you're in: the last one open in columns, or else the place itself.
    var here: URL { folds ? trail.last ?? place : place }
    var name: String {
        if !place.isFileURL { return place == Files.recents ? "Recents" : tagNames[Int(place.lastPathComponent) ?? 0] }
        return Self.name(here)
    }
    static func name(_ place: URL) -> String { place == Files.trash ? "Trash" : place.path == "/" ? "This Mac" : FileManager.default.displayName(atPath: place.path) }

    // MARK: Going places

    func go(_ folder: URL, picking: [URL] = []) {
        let next = folder.standardizedFileURL
        wanted = Set(picking.map(onDisk))
        guard next != place else {
            trail = []
            return look()
        }
        back.append(place)
        ahead = []
        move(next)
    }
    func goBack() { if let last = back.popLast() { ahead.append(place); wanted = [onDisk(place)]; move(last) } }
    func goAhead() { if let next = ahead.popLast() { back.append(place); move(next) } }
    func up() {
        if !trail.isEmpty {
            let to = picked == [trail.last!] ? trail.dropLast().last : trail.last
            trail = Array(trail.prefix { $0 != to && to != nil }) // it opens again, because it's picked
            picked = to.map { [$0] } ?? []
            reaching = trail.count
            return look()
        }
        if place.isFileURL, place.path != "/" { go(place.deletingLastPathComponent(), picking: [place]) }
    }
    private func move(_ next: URL) {
        place = next
        typed = ""
        picked = []
        renaming = nil
        trail = []
        inside = [:]
        scrolled = nil
        look()
    }

    func open(_ items: [Entry], anew: Bool = false) {
        for item in items {
            if let folder = item.folder ? item.url : folderBehind(item.url) { items.count == 1 && !anew ? go(folder) : Files.tab(folder) } else if !NSWorkspace.shared.open(item.url) { said = "No app opens \(item.name)" }
        }
    }

    // MARK: Order

    private var keys: (String, String) { place == Files.recents ? ("recentsOrder", "recentsFlipped") : ("filesOrder", "filesFlipped") }
    var order: Order { Order(rawValue: Prefs.text(keys.0)) ?? .name }
    var flipped: Bool { Prefs.on(keys.1) }
    /// The same one again turns it around.
    func sort(by next: Order) {
        objectWillChange.send()
        Prefs.store.set(next == order && !flipped, forKey: keys.1)
        Prefs.store.set(next.rawValue, forKey: keys.0)
        look()
    }

    // MARK: Folders opened in the list

    func isUnfolded(_ folder: URL) -> Bool { unfolded.contains(folder) }
    func fold(_ folder: URL) {
        if unfolded.remove(folder) == nil { unfolded.insert(folder) }
        look()
    }
    /// Icons only show the folder itself, so nothing further in stays picked out of sight.
    func foldAll() {
        guard !unfolded.isEmpty else { return }
        unfolded = []
        inside = [:]
        picked.formIntersection(entries.map(\.url))
        follow()
    }

    // MARK: Columns

    static var inColumns: Bool { Prefs.text("filesLook") == "Columns" }
    var columns: [(folder: URL, entries: [Entry])] { [(place, entries)] + (folds ? trail.map { ($0, inside[$0] ?? []) } : []) }
    /// Picking a folder in one column opens it in the next. `column` is nil for icons and the list.
    func pick(_ files: Set<URL>, in column: Int?) {
        picked = files
        guard let column else { return }
        let next = Array(trail.prefix(column)) + (folds ? columns[min(column, columns.count - 1)].entries.filter { files.count == 1 && $0.folder && files.contains($0.url) }.map(\.url) : [])
        guard next != trail else { return }
        trail = next
        soon?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.look() } // so running down a column with the arrow keys reads only the folder you stop on
        soon = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }
    /// Left and right go from column to column.
    func reach(_ right: Bool, from column: Int) {
        if right {
            guard column < trail.count, let first = inside[trail[column]]?.first else { return }
            reaching = column + 1
            pick([first.url], in: column + 1)
        } else if column > 0 {
            reaching = column - 1
            pick([trail[column - 1]], in: column - 1)
        }
    }
    /// Icons and the list carry on from the last folder that was open in columns.
    func settle(_ look: String) {
        if look != "Columns", !trail.isEmpty { return go(here, picking: Array(picked)) }
        if look != "List", trail.isEmpty { foldAll() }
        if look == "Columns" { self.look() }
    }

    // MARK: What's here

    func look() {
        turn += 1
        let place = place, tag = place.path.hasPrefix("/Tags/") && !place.isFileURL ? Int(place.lastPathComponent) : nil, elsewhere = !place.isFileURL, home = Files.home, typed = typed.trimmingCharacters(in: .whitespaces), hidden = Prefs.on("filesHidden"), order = order, flipped = flipped, unfolded = unfolded, now = turn
        Task {
            let (found, inside) = await Task.detached { () -> ([Entry]?, [URL: [Entry]]) in
                func list(_ folder: URL) -> [URL]? { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(Entry.keys), options: hidden ? [] : .skipsHiddenFiles))?.map(\.standardizedFileURL) }
                if elsewhere { return (sorted((tag.map { wearing($0, in: home) } ?? lately(in: home)).filter { typed.isEmpty || $0.name.localizedCaseInsensitiveContains(typed) }, by: order, flipped), [:]) }
                guard var urls = list(place) else { return (nil, [:]) }
                if !typed.isEmpty {
                    urls = urls.filter { $0.lastPathComponent.localizedCaseInsensitiveContains(typed) }
                    // Everything further down comes from Spotlight.
                    let deep = lines(ask("/usr/bin/mdfind", ["-onlyin", place.path, "-name", typed])).prefix(400).map { URL(fileURLWithPath: $0).standardizedFileURL }
                    let known = Set(urls)
                    urls += deep.filter { !known.contains($0) && isYours($0.path) }
                }
                var inside: [URL: [Entry]] = [:]
                for folder in unfolded { inside[folder] = list(folder).map { sorted($0.map { Entry($0) }, by: order, flipped) } }
                return (sorted(urls.map { Entry($0) }, by: order, flipped), inside)
            }.value
            guard now == turn else { return } // you've moved on since
            closed = found == nil
            if entries != found ?? [] { entries = found ?? [] }
            if self.inside != inside { self.inside = inside }
            let here = Set(rows.map(\.entry.url))
            picked = wanted.isEmpty ? picked.intersection(here) : wanted.intersection(here)
            wanted = []
            if Self.inColumns, folds {
                // A folder that's gone closes, and one that's picked opens.
                var still: [URL] = [], column = entries
                for folder in trail where still.count == (trail.firstIndex(of: folder) ?? 0) && column.contains(where: { $0.url == folder }) {
                    still.append(folder)
                    column = self.inside[folder] ?? []
                }
                if picked.count == 1, let one = chosen.first, one.folder, !still.contains(one.url) {
                    let parent = one.url.deletingLastPathComponent().path
                    still = Array(still.prefix((still.firstIndex { $0.path == parent } ?? -1) + 1)) + [one.url]
                }
                if still != trail { trail = still; look() }
            }
        }
        follow()
    }

    /// Files come and go here as they do on disk.
    private func follow() {
        let want = unfolded.union([place]).filter(\.isFileURL)
        for (folder, watch) in watches where !want.contains(folder) {
            watch.cancel()
            watches[folder] = nil
        }
        for folder in want where watches[folder] == nil {
            let file = Darwin.open(folder.path, O_EVTONLY)
            guard file >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .delete, .rename], queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.soon?.cancel()
                    let work = DispatchWorkItem { [weak self] in self?.renaming == nil ? self?.look() : () }
                    self.soon = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
                }
            }
            source.setCancelHandler { close(file) }
            source.resume()
            watches[folder] = source
        }
    }

    // MARK: Changing things

    /// Puts files in a folder. One with the same name keeps both.
    func bring(_ files: [URL], into folder: URL, moving: Bool) {
        let files = outermost(files.map(\.standardizedFileURL)).filter { fits($0, in: folder) && !(moving && $0.deletingLastPathComponent().path == folder.path) }
        guard folder.isFileURL, !files.isEmpty else { return }
        run(moving ? "Moving" : "Copying", files.count) {
            each(files) { file in
                let beside = file.deletingLastPathComponent().path == folder.path
                let to = spare(in: folder, for: file, copy: beside)
                try moving ? FileManager.default.moveItem(at: file, to: to) : FileManager.default.copyItem(at: file, to: to)
                return to
            }
        } done: { [weak self] pairs in
            moving ? self?.canUndo("Move", moved: pairs) : self?.canUndo("Copy", made: pairs.map(\.to))
        }
    }

    /// Each copy lands beside its original, which in Recents or a search can be anywhere.
    func duplicate() { for (folder, files) in Dictionary(grouping: chosen.map(\.url), by: { $0.deletingLastPathComponent() }) { bring(files, into: folder, moving: false) } }

    func bin(_ files: [URL]) {
        let files = outermost(files)
        guard !files.isEmpty else { return }
        guard !files.allSatisfy({ $0.path.hasPrefix(Files.trash.path + "/") }) else { return putBack(files) } // as in Finder, the same keys do both
        NSWorkspace.shared.recycle(files) { [weak self] gone, problem in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for (from, to) in gone { Self.binned[to.standardizedFileURL.path] = from }
                    self?.canUndo("Move to Trash", moved: gone.map { Pair(from: $0.key, to: $0.value) })
                    self?.said = problem?.localizedDescription ?? "\(files.count == 1 ? "1 item is" : "\(files.count) items are") in the Trash. ⌘Z brings \(files.count == 1 ? "it" : "them") back"
                    self?.look()
                }
            }
        }
    }

    /// Where things went to the Trash from. Finder writes that down too, but not always right away.
    private static var binned: [String: URL] = [:]

    /// Takes things out of the Trash, to the folders they came from.
    func putBack(_ files: [URL]) {
        let files = files.map(\.standardizedFileURL), known = Self.binned, trash = Files.trash
        for file in files { Self.binned[file.path] = nil } // that name can be something else's next
        run("Putting back", files.count) {
            let written = (try? Data(contentsOf: trash.appendingPathComponent(".DS_Store"))).map(trashedFrom) ?? [:]
            return each(files) { file in
                guard let home = known[file.path] ?? (file.deletingLastPathComponent().path == trash.path ? written[file.lastPathComponent].map { URL(fileURLWithPath: "/" + $0) } : nil) else {
                    throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "macOS didn't say where \(file.lastPathComponent) came from. Drag it where you want it"])
                }
                let folder = home.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let to = spare(in: folder, for: home, copy: false)
                try FileManager.default.moveItem(at: file, to: to)
                return to
            }
        } done: { [weak self] in
            self?.canUndo("Put Back", moved: $0)
            self?.placed = $0.count == 1 ? "Back in \(Self.name($0[0].to.deletingLastPathComponent()))" : "\($0.count) items are back where they were"
        }
    }

    func newFolder() {
        guard place.isFileURL else { return said = "Open a folder first" }
        let place = here, to = place.appendingPathComponent(freeName("New folder", folder: true) { there(place.appendingPathComponent($0)) })
        do { try FileManager.default.createDirectory(at: to, withIntermediateDirectories: false) } catch { return said = error.localizedDescription }
        canUndo("New Folder", made: [to])
        wanted = [onDisk(to)]
        look()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.renaming = onDisk(to) }
    }

    func rename(_ file: URL, to typed: String) {
        renaming = nil
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: ":")
        guard !name.isEmpty, name != file.lastPathComponent else { return }
        let to = file.deletingLastPathComponent().appendingPathComponent(name)
        // On most Macs a and A are the same name, and changing one to the other is still fine.
        guard name.lowercased() == file.lastPathComponent.lowercased() || !there(to) else { return said = "\(name) is already here" }
        do { try FileManager.default.moveItem(at: file, to: to) } catch { return said = error.localizedDescription }
        canUndo("Rename", moved: [Pair(from: file, to: to)])
        wanted = [onDisk(to)]
        look()
    }

    func compress() {
        let files = outermost(chosen.map(\.url))
        guard let first = files.first else { return }
        let place = first.deletingLastPathComponent()
        run("Compressing", files.count) {
            let to = spare(in: place, for: URL(fileURLWithPath: (files.count == 1 ? first.lastPathComponent : "Archive") + ".zip"), copy: false)
            _ = files.count == 1 ? ask("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", first.path, to.path])
                : ask("/usr/bin/tar", ["--no-mac-metadata", "--format", "zip", "-cf", to.path] + files.flatMap { ["-C", $0.deletingLastPathComponent().path, "./" + $0.lastPathComponent] }) // ./ in case a name starts with - or @
            return there(to) ? ([Pair(from: first, to: to)], nil) : ([], "That couldn't be compressed")
        } done: { [weak self] in self?.canUndo("Compress", made: $0.map(\.to)) }
    }

    /// Saves an edited copy of each photo beside its original.
    func edit(_ words: String, _ photos: [URL], _ make: @escaping @Sendable (URL) throws -> Photo) {
        run(words, photos.count) {
            each(photos) { file in
                let photo = try make(file), end = photo.ending(file), same = end == file.pathExtension
                let to = spare(in: file.deletingLastPathComponent(), for: same ? file : file.deletingPathExtension().appendingPathExtension(end), copy: same)
                try photo.save(to)
                return to
            }
        } done: { [weak self] in self?.canUndo("Edit Photo", made: $0.map(\.to)) }
    }

    func copy() {
        guard !picked.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(chosen.map { $0.url as NSURL })
        said = picked.count == 1 ? "Copied. ⌘V puts it in another folder" : "Copied \(picked.count) items"
    }
    func paste(moving: Bool) {
        guard place.isFileURL else { return said = "Open a folder first" }
        let files = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        files.isEmpty ? (said = "There are no files on the clipboard") : bring(files, into: here, moving: moving)
    }

    /// A color on every file, or off all of them.
    func tag(_ files: [Entry], _ number: Int, on: Bool) { retag(files.map { ($0.url, tagged($0.tags, number, on: on)) }) }
    private func retag(_ changes: [(URL, [String])]) {
        var before: [(URL, [String])] = []
        for (file, tags) in changes {
            let was = Entry.tags(file)
            guard was != tags else { continue }
            do { try Entry.tag(file, tags); before.append((file, was)) } catch { said = error.localizedDescription }
        }
        guard !before.isEmpty else { return }
        undo.registerUndo(withTarget: self) { browser in MainActor.assumeIsolated { browser.retag(before) } }
        undo.setActionName("Tags")
        look()
    }

    /// Runs away from the window, so a big copy never holds it up.
    private func run(_ words: String, _ count: Int, _ job: @escaping @Sendable () -> ([Pair], String?), done: @escaping ([Pair]) -> Void) {
        busy = "\(words) \(count == 1 ? "1 item" : "\(count) items")…"
        said = ""
        Task {
            let (pairs, problem) = await Task.detached(operation: job).value
            busy = ""
            if !pairs.isEmpty {
                done(pairs)
                let here = pairs.map(\.to.standardizedFileURL).filter { let folder = $0.deletingLastPathComponent().path; return folder == place.path || unfolded.contains { $0.path == folder } }
                if !here.isEmpty { wanted = Set(here) }
            }
            said = problem ?? placed
            placed = ""
            look()
        }
    }

    private func canUndo(_ name: String, moved: [Pair] = [], made: [URL] = []) {
        guard !moved.isEmpty || !made.isEmpty else { return }
        undo.registerUndo(withTarget: self) { browser in
            MainActor.assumeIsolated {
                var kept = 0
                for one in moved { if there(one.from) || (try? FileManager.default.moveItem(at: one.to, to: one.from)) == nil { kept += 1 } }
                if !made.isEmpty { NSWorkspace.shared.recycle(made) } // even undoing never deletes
                browser.said = kept > 0 ? "\(kept == 1 ? "1 item" : "\(kept) items") couldn't go back" : "Undone"
                browser.look()
            }
        }
        undo.setActionName(name)
    }
    func takeBack() { undo.canUndo ? undo.undo() : (said = "Nothing to undo") }
    func tell(_ words: String) { said = words }

    nonisolated private static func same(_ a: Entry, _ b: Entry) -> Bool { a.name.localizedStandardCompare(b.name) == .orderedAscending }
    nonisolated fileprivate static func before(_ a: Entry, _ b: Entry, _ order: Order) -> Bool {
        if a.folder != b.folder { return a.folder }
        switch order {
        case .name: return same(a, b)
        case .changed: return a.changed != b.changed ? a.changed > b.changed : same(a, b)
        case .size: return a.size != b.size ? (a.size ?? -1) > (b.size ?? -1) : same(a, b)
        case .kind: return a.kind != b.kind ? a.kind < b.kind : same(a, b)
        }
    }
}

private struct Pair: Sendable { let from: URL, to: URL }
private func each(_ files: [URL], _ job: (URL) throws -> URL) -> ([Pair], String?) {
    var pairs: [Pair] = [], problem: String?
    for file in files { do { pairs.append(Pair(from: file, to: try job(file))) } catch { problem = error.localizedDescription } }
    return (pairs, problem)
}
private func sorted(_ all: [Entry], by order: Browser.Order, _ flipped: Bool) -> [Entry] { all.sorted { flipped && $0.folder == $1.folder ? Browser.before($1, $0, order) : Browser.before($0, $1, order) } }
private func lines(_ said: Data) -> [String] { String(decoding: said, as: UTF8.self).split(separator: "\n").map(String.init) }
/// What you've opened in the last month, newest first, the way Finder's Recents works it out.
private func lately(in home: URL) -> [Entry] {
    lines(ask("/usr/bin/mdfind", ["-onlyin", home.path, "kMDItemLastUsedDate >= $time.now(-2592000) && kMDItemContentTypeTree != 'public.folder' && kMDItemContentTypeTree != 'com.apple.application'"])).filter(isYours)
        .compactMap { path in MDItemCreate(nil, path as CFString).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }.map { (path, $0) } }
        .sorted { $0.1 > $1.1 }.prefix(200).map { Entry(URL(fileURLWithPath: $0.0).standardizedFileURL, used: $0.1) }.filter { !$0.folder }
}
/// Everything with a color tag. Spotlight knows a renamed tag by its color only when it was the last one put on.
private func wearing(_ number: Int, in home: URL) -> [Entry] {
    lines(ask("/usr/bin/mdfind", ["-onlyin", home.path, "kMDItemUserTags == '\(tagNames[number])' || kMDItemFSLabel == \(number)"])).filter(isYours).prefix(400).map { Entry(URL(fileURLWithPath: $0).standardizedFileURL) }
}
/// The folder that a link or an alias leads to.
private func folderBehind(_ file: URL) -> URL? {
    guard (try? file.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true, let real = try? URL(resolvingAliasFileAt: file, options: [.withoutUI, .withoutMounting]) else { return nil }
    let about = try? real.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
    return about?.isDirectory == true && about?.isPackage != true ? real : nil
}
/// A link that leads nowhere still takes up its name.
private func there(_ file: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: file.path)) != nil }
private func spare(in folder: URL, for file: URL, copy: Bool) -> URL {
    var isFolder: ObjCBool = false
    FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder)
    let plain = isFolder.boolValue && NSWorkspace.shared.isFilePackage(atPath: file.path) == false
    return folder.appendingPathComponent(freeName(file.lastPathComponent, copy: copy, folder: plain) { there(folder.appendingPathComponent($0)) })
}

// MARK: The window

/// A window's tabs. There's always at least one.
@MainActor final class Tabs: ObservableObject {
    @Published private(set) var all: [Browser]
    @Published private(set) var now: Browser
    init(_ first: Browser) { (all, now) = ([first], first) }

    func add(_ browser: Browser) {
        all.insert(browser, at: (all.firstIndex { $0 === now } ?? all.count - 1) + 1)
        now = browser
    }
    func pick(_ browser: Browser) {
        now = browser
        browser.look()
    }
    /// False for the last one, which only goes with its window.
    @discardableResult func close(_ browser: Browser) -> Bool {
        guard all.count > 1, let at = all.firstIndex(where: { $0 === browser }) else { return false }
        all.remove(at: at)
        if now === browser { pick(all[min(at, all.count - 1)]) }
        return true
    }
    func step(_ by: Int) { if let at = all.firstIndex(where: { $0 === now }) { pick(all[(at + by + all.count) % all.count]) } }
    /// Goes to the tab that's already there, or opens one.
    func visit(_ folder: URL, picking: [URL]) {
        let path = folder.standardizedFileURL.path
        guard let there = [now].first(where: { $0.place.path == path }) ?? all.first(where: { $0.place.path == path }) else { return add(Browser(folder, picking: picking)) }
        now = there
        there.go(folder, picking: picking)
    }
}

final class FilesWindow: NSWindow, NSWindowDelegate, QLPreviewPanelDataSource {
    let tabs: Tabs
    var browser: Browser { tabs.now }

    init(_ browser: Browser) {
        tabs = Tabs(browser)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        appearance = NSAppearance(named: .darkAqua)
        isOpaque = false
        backgroundColor = .clear
        minSize = NSSize(width: 760, height: 380)
        delegate = self
        contentView = NSHostingView(rootView: FilesRoot(tabs: tabs, titled: { [weak self] in self?.title = $0 }).font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain).environment(\.colorScheme, .dark).tint(warm))
        center()
    }

    func windowWillClose(_: Notification) { Files.windows.removeAll { $0 === self } }
    func windowDidBecomeKey(_: Notification) {
        Files.windows.removeAll { $0 === self }
        Files.windows.append(self) // the last one used is the one that folders open in
        browser.look()
    }
    func windowWillReturnUndoManager(_: NSWindow) -> UndoManager? { browser.undo }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let held = event.modifierFlags.intersection([.command, .shift, .option, .control]), key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        guard event.type == .keyDown, held.contains(.command) else { return super.performKeyEquivalent(with: event) }
        let typing = firstResponder is NSText
        switch (key, held) {
        case ("w", .command): if !tabs.close(browser) { performClose(nil) }
        case ("w", [.command, .shift]): performClose(nil)
        case ("t", .command): Files.tab(Files.recents)
        case ("[", [.command, .shift]), ("{", [.command, .shift]): tabs.step(-1)
        case ("]", [.command, .shift]), ("}", [.command, .shift]): tabs.step(1)
        case ("m", .command): miniaturize(nil)
        case ("n", .command): Files.open(browser.here, anew: true)
        case ("n", [.command, .shift]): browser.newFolder()
        case ("k", .command): NotificationCenter.default.post(name: Self.connect, object: browser)
        case ("f", .command): NotificationCenter.default.post(name: Self.find, object: browser)
        case ("[", .command): browser.goBack()
        case ("]", .command): browser.goAhead()
        case ("1", .command): Prefs.store.set("Icons", forKey: "filesLook")
        case ("2", .command): Prefs.store.set("List", forKey: "filesLook")
        case ("3", .command): Prefs.store.set("Columns", forKey: "filesLook")
        case (".", [.command, .shift]), (">", [.command, .shift]): Prefs.store.set(!Prefs.on("filesHidden"), forKey: "filesHidden"); browser.look()
        case _ where typing: return super.performKeyEquivalent(with: event)
        case (_, [.command, .shift]) where Self.shortcuts[key] != nil: browser.go(Self.shortcuts[key]!)
        case ("i", .command): Files.info(browser.picked.isEmpty && browser.place.isFileURL ? [browser.here] : browser.chosen.map(\.url))
        case ("c", .command): browser.copy()
        case ("v", .command): browser.paste(moving: false)
        case ("v", [.command, .option]), ("√", [.command, .option]): browser.paste(moving: true)
        case ("d", .command): browser.duplicate()
        case ("o", .command): browser.open(browser.chosen)
        case ("z", .command): browser.takeBack()
        case ("a", .command): browser.picked = Set((Browser.inColumns ? browser.columns.last { !$0.entries.isEmpty }?.entries ?? [] : browser.rows.map(\.entry)).map(\.url))
        case _ where event.keyCode == 51 && held == .command: browser.bin(browser.chosen.map(\.url))
        case _ where event.keyCode == 126: browser.up()
        case _ where event.keyCode == 125: browser.open(browser.chosen)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
    /// Finder's own, with Command and Shift.
    private static let shortcuts = ["f": Files.recents, "h": Files.home, "d": Files.home.appendingPathComponent("Desktop"), "o": Files.home.appendingPathComponent("Documents"), "a": URL(fileURLWithPath: "/Applications"), "i": Files.icloud]
    /// Control Tab goes from tab to tab. It never gets as far as the shortcuts above.
    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown, event.keyCode == 48, event.modifierFlags.contains(.control) else { return super.sendEvent(event) }
        tabs.step(event.modifierFlags.contains(.shift) ? -1 : 1)
    }
    static let find = Notification.Name("RidgelineFilesFind"), connect = Notification.Name("RidgelineFilesConnect")

    // MARK: Quick Look

    func preview() {
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible { panel.orderOut(nil) } else { panel.makeKeyAndOrderFront(nil) }
    }
    /// Quick Look follows what you pick.
    func pickedChanged() { if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible, panel.dataSource === self { panel.reloadData() } }
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = self }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = nil }
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { browser.picked.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        let all = browser.chosen
        return all.indices.contains(index) ? all[index].url as NSURL : nil
    }
}

private struct FilesRoot: View {
    @ObservedObject var tabs: Tabs
    let titled: (String) -> Void
    var body: some View { FilesView(browser: tabs.now, tabs: tabs, titled: titled) }
}

private struct FilesView: View {
    @ObservedObject var browser: Browser
    let tabs: Tabs, titled: (String) -> Void
    @AppStorage("filesLook") private var look = "Icons"
    @AppStorage("filesHidden") private var hidden = false
    @AppStorage("filesPinned") private var pinned = ""
    @State private var over: URL?
    @State private var disks: [URL] = []
    @State private var clouds: [(name: String, place: URL)] = []
    @State private var connecting = false
    @FocusState private var finding: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 208)
            VStack(spacing: 0) {
                top
                if tabs.all.count > 1 { strip }
                ZStack {
                    Group {
                        if look == "Columns" { columns } else if look == "List" { FileList(browser: browser, rows: browser.rows, picked: browser.picked, renaming: browser.renaming) } else { FileGrid(browser: browser, entries: browser.entries, picked: browser.picked, renaming: browser.renaming) }
                    }
                    .id(ObjectIdentifier(browser))
                    if browser.closed { shut } else if browser.entries.isEmpty { Text(!browser.typed.isEmpty ? "Nothing called that" : browser.place == Files.recents ? "Files you open show up here" : !browser.place.isFileURL ? "Nothing has this color yet" : "Nothing here").foregroundStyle(quiet).allowsHitTesting(false) }
                }
                foot
            }
        }
        .background(Frost().overlay(Color(nsColor: NSColor(hex: "#04080f")).opacity(0.62))).ignoresSafeArea()
        .onAppear { titled(browser.name); mounted() }
        .onChange(of: browser.here) { titled(browser.name) }
        .onChange(of: browser.picked) { (NSApp.keyWindow as? FilesWindow)?.pickedChanged() }
        .onChange(of: hidden) { browser.look() }
        .onChange(of: look) { browser.settle(look) }
        .onChange(of: ObjectIdentifier(browser)) { browser.settle(look) }
        .task(id: browser.typed) {
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { browser.look() }
        }
        .onReceive(NotificationCenter.default.publisher(for: FilesWindow.find)) { if $0.object as? Browser === browser { finding = true } }
        .onReceive(NotificationCenter.default.publisher(for: FilesWindow.connect)) { if $0.object as? Browser === browser { connecting = true } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in mounted() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in mounted() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in mounted() }
    }

    private func mounted() {
        disks = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []).map(\.standardizedFileURL)
        clouds = cloudFolders(in: Files.home)
    }

    // MARK: Places

    private typealias Place = (icon: String, name: String, at: URL)
    private var favorites: [Place] {
        let home = Files.home
        return [("square.grid.2x2", "Applications", URL(fileURLWithPath: "/Applications")), ("menubar.dock.rectangle", "Desktop", home.appendingPathComponent("Desktop")), ("doc", "Documents", home.appendingPathComponent("Documents")),
                ("arrow.down.circle", "Downloads", home.appendingPathComponent("Downloads")), ("photo", "Pictures", home.appendingPathComponent("Pictures")), ("house", "Home", home)]
            + pinned.split(separator: "\n").map { ("folder", ($0 as NSString).lastPathComponent, URL(fileURLWithPath: String($0))) }
    }
    private var locations: [Place] {
        (FileManager.default.fileExists(atPath: Files.icloud.path) ? [("icloud", "iCloud Drive", Files.icloud)] : [])
            + clouds.map { ($0.name.hasPrefix("Dropbox") ? "shippingbox" : "cloud", $0.name, $0.place) }
            + disks.map { ($0.path == "/" ? "laptopcomputer" : away($0) ? "externaldrive.connected.to.line.below" : "externaldrive", $0.path == "/" ? "This Mac" : $0.lastPathComponent, $0) }
            + [(browser.place == Files.trash ? "trash.fill" : "trash", "Trash", Files.trash)]
    }
    private func away(_ disk: URL) -> Bool { (try? disk.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == false }
    private func isPinned(_ place: URL) -> Bool { pinned.split(separator: "\n").contains { $0 == place.path } }

    private var sidebar: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 1) {
                row(("clock", "Recents", Files.recents))
                heading("Favorites")
                ForEach(favorites, id: \.at) { row($0) }
                heading("Locations")
                ForEach(locations, id: \.at) { row($0) }
                Button { connecting = true } label: { label("network", "Connect to Server…") }
                    .popover(isPresented: $connecting, arrowEdge: .trailing) { ServersView { connecting = false; browser.go($0) } }
                heading("Tags")
                HStack(spacing: 0) { ForEach(tagOrder, id: \.self) { dot($0) } }.padding(.leading, 5)
            }
            .padding(EdgeInsets(top: 48, leading: 12, bottom: 16, trailing: 6))
        }
    }
    private func heading(_ words: String) -> some View { Text(words).font(.system(size: 11, weight: .semibold)).foregroundStyle(quiet.opacity(0.7)).padding(EdgeInsets(top: 14, leading: 10, bottom: 4, trailing: 0)).accessibilityAddTraits(.isHeader) }

    /// Click for everything with that color. Drop files to give it to them.
    private func dot(_ number: Int) -> some View {
        let place = Files.tag(number), here = browser.place == place
        return Button { NSEvent.modifierFlags.contains(.command) ? Files.tab(place) : browser.go(place) } label: {
            Circle().fill(Color(nsColor: tagInks[number])).frame(width: 11, height: 11).padding(4)
                .overlay(Circle().stroke(bright, lineWidth: 1.5).opacity(here || over == place ? 1 : 0)).frame(width: 25, height: 26).contentShape(Rectangle())
        }
        .help(tagNames[number]).accessibilityLabel("\(tagNames[number]) tag").accessibilityAddTraits(here ? .isSelected : [])
        .dropDestination(for: URL.self) { files, _ in browser.tag(files.map { Entry($0) }, number, on: true); return true } isTargeted: { over = $0 ? place : nil }
    }

    private func row(_ one: Place) -> some View {
        let place = one.at, here = browser.place.path == place.path
        return Button { NSEvent.modifierFlags.contains(.command) ? Files.tab(place) : browser.go(place) } label: {
            label(one.icon, one.name, here).background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(over == place ? 0.2 : 0))).contentShape(Rectangle())
        }
        .accessibilityAddTraits(here ? .isSelected : [])
        .contextMenu {
            Button("Open in New Tab") { Files.tab(place) }
            Button("Open in New Window") { Files.open(place, anew: true) }
            if isPinned(place) { Button("Remove from Sidebar") { pinned = pinned.split(separator: "\n").filter { $0 != place.path }.joined(separator: "\n") } }
            if place == Files.trash { Button("Empty Trash…") { emptyTrash() } }
            if disks.contains(place), place.path != "/" { Button(away(place) ? "Disconnect" : "Eject") { eject(place) } }
        }
        .dropDestination(for: URL.self) { files, _ in browser.drop(files, on: place) } isTargeted: { over = $0 && place.isFileURL ? place : nil }
    }
    private func label(_ icon: String, _ name: String, _ here: Bool = false) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(here ? warm : quiet).frame(width: 20)
            Text(name).fontWeight(here ? .semibold : .regular).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).frame(height: 29).contentShape(Rectangle())
    }
    private func eject(_ disk: URL) {
        let far = away(disk)
        FileManager.default.unmountVolume(at: disk, options: far ? [] : [.allPartitionsAndEjectDisk]) { problem in
            DispatchQueue.main.async { browser.tell(problem?.localizedDescription ?? (far ? "Disconnected" : "You can unplug it now")) }
        }
    }

    // MARK: Around the files

    private var top: some View {
        HStack(spacing: 4) {
            arrow("chevron.left", "Back", browser.back.isEmpty) { browser.goBack() }
            arrow("chevron.right", "Forward", browser.ahead.isEmpty) { browser.goAhead() }
            Text(browser.name).font(.system(size: 22, weight: .light)).lineLimit(1).padding(.leading, 8)
            Spacer(minLength: 16)
            ForEach([("square.grid.2x2", "Icons"), ("list.bullet", "List"), ("rectangle.split.3x1", "Columns")], id: \.1) { icon, name in
                arrow(icon, "Show as \(name.lowercased())", false) { look = name }.foregroundStyle(look == name ? warm : quiet.opacity(0.6)).accessibilityAddTraits(look == name ? .isSelected : [])
            }
            arrow("plus", "New tab", false) { Files.tab(Files.recents) }
            Menu {
                if browser.place.isFileURL { Button("New Folder") { browser.newFolder() } }
                Button("New Tab") { Files.tab(Files.recents) }
                Button("New Window") { Files.open(browser.here, anew: true) }
                if !(favorites + locations).contains(where: { $0.at.path == browser.here.path }), browser.place.isFileURL { Button("Add This Folder to the Sidebar") { pinned += (pinned.isEmpty ? "" : "\n") + browser.here.path } }
                Divider()
                Picker("Sort By", selection: Binding { browser.order } set: { browser.sort(by: $0) }) { ForEach(Browser.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                Toggle("Show Hidden Files", isOn: $hidden)
                Divider()
                if browser.here == Files.trash { Button("Empty Trash…") { emptyTrash() } }
                Button("Open in Apple's Finder") { Files.apple(browser.place.isFileURL ? browser.here : Files.home) }
            } label: { Image(systemName: "ellipsis").font(.system(size: 14)).frame(width: 34, height: 34).contentShape(Rectangle()) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(quiet)
                TextField("Search", text: $browser.typed, prompt: Text("Search")).textFieldStyle(.plain).labelsHidden().focused($finding).onExitCommand { browser.typed = ""; finding = false }
            }
            .padding(.horizontal, 12).frame(width: 180, height: 30).background(Capsule().fill(.white.opacity(0.08))).padding(.leading, 6)
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 8, trailing: 16))
    }
    /// A folder in each column, then a closer look at the file you've picked.
    private var columns: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(browser.columns.enumerated()), id: \.element.folder) { at, column in
                        FileList(browser: browser, rows: column.entries.map { Row(entry: $0, deep: 0) }, picked: browser.picked, renaming: browser.renaming, column: at, folder: column.folder).frame(width: 236)
                        Rectangle().fill(.white.opacity(0.08)).frame(width: 1)
                    }
                    if browser.chosen.count == 1, let one = browser.chosen.first, !one.folder { closer(one) }
                    Color.clear.frame(width: 1).id("end")
                }
            }
            .onChange(of: browser.trail) { reader.scrollTo("end", anchor: .trailing) }
            .onChange(of: browser.picked) { reader.scrollTo("end", anchor: .trailing) }
        }
    }
    private func closer(_ one: Entry) -> some View {
        VStack(spacing: 6) {
            Closer(entry: one).frame(width: 200, height: 200).padding(.bottom, 8)
            Text(one.name).font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center).lineLimit(3)
            Text([one.kind, one.size.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }].compactMap { $0 }.joined(separator: ", ")).foregroundStyle(quiet)
            Text("\(browser.place == Files.recents ? "Opened" : "Changed") \(one.changed.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(quiet)
            if !one.colors.isEmpty { HStack(spacing: 5) { ForEach(one.colors, id: \.self) { Circle().fill(Color(nsColor: tagInks[$0])).frame(width: 10, height: 10) } }.padding(.top, 4).accessibilityElement().accessibilityLabel("Tags: " + one.colors.map { tagNames[$0] }.joined(separator: ", ")) }
            Spacer(minLength: 0)
        }
        .font(.system(size: 12)).padding(EdgeInsets(top: 24, leading: 20, bottom: 0, trailing: 20)).frame(width: 260)
    }
    private var strip: some View {
        HStack(spacing: 4) { ForEach(tabs.all, id: \.id) { TabChip(browser: $0, tabs: tabs, on: $0 === browser) } }.padding(EdgeInsets(top: 0, leading: 16, bottom: 6, trailing: 16))
    }
    private func arrow(_ icon: String, _ name: String, _ off: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 14)).frame(width: 34, height: 34).contentShape(Rectangle()) }.disabled(off).opacity(off ? 0.3 : 1).accessibilityLabel(name).help(name)
    }

    private var foot: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    let trail = path
                    ForEach(trail, id: \.self) { step in
                        if step != trail.first { Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(quiet.opacity(0.6)) }
                        Button(!step.isFileURL ? browser.name : step.path == "/" ? "This Mac" : FileManager.default.displayName(atPath: step.path)) { browser.go(step) }.foregroundStyle(step == trail.last ? bright : quiet)
                    }
                }
            }
            Spacer(minLength: 20)
            Text(note).foregroundStyle(browser.busy.isEmpty && browser.said.isEmpty ? quiet : warm).monospacedDigit().lineLimit(1).fixedSize()
        }
        .font(.system(size: 12)).padding(EdgeInsets(top: 8, leading: 22, bottom: 14, trailing: 22))
    }
    private var path: [URL] {
        // Recents and search say where the one you picked is.
        let chosen = browser.chosen
        var all = [!browser.folds && chosen.count == 1 ? chosen[0].url.deletingLastPathComponent().standardizedFileURL : browser.here]
        let roots = Set(locations.map(\.at.path))
        while let last = all.last, last.isFileURL, !roots.contains(last.path), last.path != "/", last.path != Files.home.path, all.count < 20 { all.append(last.deletingLastPathComponent().standardizedFileURL) }
        return all.reversed()
    }
    private var note: String {
        if !browser.busy.isEmpty { return browser.busy }
        if !browser.said.isEmpty { return browser.said }
        let chosen = browser.chosen
        if chosen.isEmpty { let count = browser.columns.last?.entries.count ?? 0; return count == 1 ? "1 item" : "\(count) items" }
        let size = chosen.compactMap(\.size).reduce(0, +), weight = size > 0 ? ", " + ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) : ""
        return chosen.count == 1 ? "\(chosen[0].kind)\(weight), \(chosen[0].changed.formatted(date: .abbreviated, time: .shortened))" : "\(chosen.count) picked\(weight)"
    }

    private var shut: some View {
        VStack(spacing: 14) {
            Text("macOS keeps this folder private").font(.system(size: 17, weight: .light))
            Text("Turn on Full Disk Access for Ridgeline to see it.").foregroundStyle(quiet)
            Button("Turn On") { Permissions.ask(.files) }.buttonStyle(Pill())
        }
    }
}

private struct TabChip: View {
    @ObservedObject var browser: Browser
    let tabs: Tabs, on: Bool
    @State private var near = false
    @State private var over = false

    var body: some View {
        Button { tabs.pick(browser) } label: {
            Text(browser.name).lineLimit(1).truncationMode(.middle).padding(.horizontal, 28).frame(maxWidth: .infinity).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(over ? 0.22 : on ? 0.12 : near ? 0.05 : 0))).contentShape(Rectangle())
        }
        .foregroundStyle(on ? bright : quiet)
        .overlay(alignment: .leading) {
            if near { Button { tabs.close(browser) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 28, height: 28).contentShape(Rectangle()) }.help("Close tab").accessibilityLabel("Close tab") }
        }
        .onHover { near = $0 }
        .accessibilityLabel("\(browser.name), tab").accessibilityAddTraits(on ? .isSelected : []).accessibilityAction(named: "Close") { tabs.close(browser) }
        .contextMenu {
            Button("Close Tab") { tabs.close(browser) }
            Button("Close Other Tabs") { tabs.pick(browser); tabs.all.filter { $0 !== browser }.forEach { tabs.close($0) } }
            Button("Move Tab to New Window") { if tabs.close(browser) { Files.open(browser) } }
        }
        .dropDestination(for: URL.self) { files, _ in browser.drop(files, on: browser.here) } isTargeted: { over = $0 && browser.place.isFileURL }
    }
}

extension Browser: Identifiable {
    /// Files let go over a place in the sidebar or over a tab.
    fileprivate func drop(_ files: [URL], on place: URL) -> Bool {
        guard place.isFileURL else { return false }
        place == Files.trash ? bin(files) : bring(files, into: place, moving: !NSEvent.modifierFlags.contains(.option) && oneDisk(files, place))
        return true
    }
}

/// Finder's rule: dragging moves on one disk and copies to another.
func oneDisk(_ files: [URL], _ folder: URL) -> Bool {
    func disk(_ url: URL) -> NSObject? { (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject }
    guard let to = disk(folder) else { return false }
    return files.allSatisfy { disk($0) == to }
}

import QuickLookThumbnailing
import QuickLookUI
import RidgelineCore
import SwiftUI

/// Ridgeline's own file windows, in place of Finder's. Finder keeps running underneath, because macOS uses it to draw the desktop.
@MainActor enum Files {
    static var say: (String, String?, (() -> Void)?) -> Void = { _, _, _ in }
    fileprivate static var windows: [FilesWindow] = []
    static var isOpen: Bool { !windows.isEmpty }
    static let home = FileManager.default.homeDirectoryForCurrentUser, trash = home.appendingPathComponent(".Trash")

    /// Goes to a folder in the window that's already open, or in a new one.
    static func open(_ folder: URL? = nil, picking: [URL] = [], anew: Bool = false) {
        if !anew, let window = windows.last {
            if let folder { window.browser.go(folder, picking: picking) }
            return show(window)
        }
        let window = FilesWindow(Browser(folder ?? home, picking: picking))
        window.setFrameAutosaveName("files")
        if let last = windows.last { window.setFrame(last.frame.offsetBy(dx: 28, dy: -28), display: false) }
        windows.append(window)
        show(window)
    }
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
            let said = await Task.detached { String(decoding: ask("/usr/bin/osascript", ["-e", script]), as: UTF8.self) }.value
            asking = false
            let found = finderWindows(said)
            for (at, folder) in found.folders.enumerated() { open(folder, picking: found.picked.filter { $0.deletingLastPathComponent().path == folder.path }, anew: at > 0) }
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
}

struct Entry: Identifiable, Equatable, Sendable {
    let url: URL, name: String, folder: Bool, size: Int?, changed: Date, kind: String
    var id: URL { url }

    static let keys: Set<URLResourceKey> = [.localizedNameKey, .isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey]
    init(_ url: URL) {
        let about = try? url.resourceValues(forKeys: Self.keys)
        self.url = url
        name = about?.localizedName ?? url.lastPathComponent
        folder = about?.isDirectory == true && about?.isPackage != true
        size = about?.isDirectory == true ? nil : about?.fileSize
        changed = about?.contentModificationDate ?? .distantPast
        kind = about?.localizedTypeDescription ?? ""
    }
}

/// The address as a folder's listing gives it. One made before a folder was there lacks its last slash, and then the two aren't equal.
private func onDisk(_ file: URL) -> URL { URL(fileURLWithPath: file.path).standardizedFileURL }

/// One window's place, and everything it can do to files. Nothing is ever written over, and the Trash is as far as anything goes.
@MainActor final class Browser: ObservableObject {
    enum Order: String, CaseIterable { case name = "Name", changed = "Date", size = "Size", kind = "Kind" }
    @Published private(set) var place: URL
    @Published private(set) var entries: [Entry] = []
    @Published var picked: Set<URL> = []
    @Published var typed = ""
    @Published private(set) var said = ""
    @Published private(set) var busy = ""
    @Published var renaming: URL?
    @Published private(set) var closed = false // macOS won't let Ridgeline look in here
    @Published private(set) var back: [URL] = []
    @Published private(set) var ahead: [URL] = []
    let undo = UndoManager()
    private var watch: DispatchSourceFileSystemObject?, soon: DispatchWorkItem?, wanted: Set<URL> = [], turn = 0

    init(_ place: URL, picking: [URL]) {
        self.place = place.standardizedFileURL
        wanted = Set(picking.map(onDisk))
        look()
    }
    deinit { watch?.cancel() }

    var chosen: [Entry] { entries.filter { picked.contains($0.url) } }
    var name: String { place == Files.trash ? "Trash" : place.path == "/" ? "This Mac" : FileManager.default.displayName(atPath: place.path) }

    // MARK: Going places

    func go(_ folder: URL, picking: [URL] = []) {
        let next = folder.standardizedFileURL
        wanted = Set(picking.map(onDisk))
        guard next != place else { return look() }
        back.append(place)
        ahead = []
        move(next)
    }
    func goBack() { if let last = back.popLast() { ahead.append(place); wanted = [onDisk(place)]; move(last) } }
    func goAhead() { if let next = ahead.popLast() { back.append(place); move(next) } }
    func up() { if place.path != "/" { go(place.deletingLastPathComponent(), picking: [place]) } }
    private func move(_ next: URL) {
        place = next
        typed = ""
        picked = []
        renaming = nil
        look()
    }

    func open(_ items: [Entry]) {
        if items.count == 1, items[0].folder { return go(items[0].url) }
        for item in items { if item.folder { Files.open(item.url, anew: true) } else if !NSWorkspace.shared.open(item.url) { said = "No app opens \(item.name)" } }
    }

    // MARK: What's here

    func look() {
        turn += 1
        let place = place, typed = typed.trimmingCharacters(in: .whitespaces), hidden = Prefs.on("filesHidden"), order = Order(rawValue: Prefs.text("filesOrder")) ?? .name, now = turn
        Task {
            let found: [Entry]? = await Task.detached { () -> [Entry]? in
                guard let all = try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: Array(Entry.keys), options: hidden ? [] : .skipsHiddenFiles) else { return nil }
                var urls = all.map(\.standardizedFileURL)
                if !typed.isEmpty {
                    urls = urls.filter { $0.lastPathComponent.localizedCaseInsensitiveContains(typed) }
                    // Everything further down comes from Spotlight.
                    let deep = String(decoding: ask("/usr/bin/mdfind", ["-onlyin", place.path, "-name", typed]), as: UTF8.self).split(separator: "\n").prefix(400).map { URL(fileURLWithPath: String($0)).standardizedFileURL }
                    let known = Set(urls)
                    urls += deep.filter { !known.contains($0) && !$0.path.contains("/Library/") }
                }
                return sorted(urls.map { Entry($0) }, by: order)
            }.value
            guard now == turn else { return } // you've moved on since
            closed = found == nil
            if entries != found ?? [] { entries = found ?? [] }
            let here = Set(entries.map(\.url))
            picked = wanted.isEmpty ? picked.intersection(here) : wanted.intersection(here)
            wanted = []
        }
        follow()
    }

    private var followed: URL?
    /// Files come and go here as they do on disk.
    private func follow() {
        guard followed != place else { return }
        watch?.cancel()
        watch = nil
        followed = place
        let file = Darwin.open(place.path, O_EVTONLY)
        guard file >= 0 else { return }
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
        watch = source
    }

    // MARK: Changing things

    /// Puts files in a folder. One with the same name keeps both.
    func bring(_ files: [URL], into folder: URL, moving: Bool) {
        let files = files.map(\.standardizedFileURL).filter { fits($0, in: folder) && !(moving && $0.deletingLastPathComponent().path == folder.path) }
        guard !files.isEmpty else { return }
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

    func duplicate() { bring(chosen.map(\.url), into: place, moving: false) }

    func bin(_ files: [URL]) {
        guard !files.isEmpty else { return }
        guard place != Files.trash else { return said = "It's already in the Trash" }
        NSWorkspace.shared.recycle(files) { [weak self] gone, problem in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.canUndo("Move to Trash", moved: gone.map { Pair(from: $0.key, to: $0.value) })
                    self?.said = problem?.localizedDescription ?? "\(files.count == 1 ? "1 item is" : "\(files.count) items are") in the Trash. ⌘Z brings \(files.count == 1 ? "it" : "them") back"
                    self?.look()
                }
            }
        }
    }

    func newFolder() {
        let to = place.appendingPathComponent(freeName("New folder", folder: true) { [place] in there(place.appendingPathComponent($0)) })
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
        let files = chosen.map(\.url), place = place
        guard let first = files.first else { return }
        run("Compressing", files.count) {
            let to = spare(in: place, for: URL(fileURLWithPath: (files.count == 1 ? first.lastPathComponent : "Archive") + ".zip"), copy: false)
            _ = files.count == 1 ? ask("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", first.path, to.path])
                : ask("/usr/bin/tar", ["--no-mac-metadata", "--format", "zip", "-cf", to.path, "-C", place.path, "--"] + files.map(\.lastPathComponent))
            return there(to) ? ([Pair(from: first, to: to)], nil) : ([], "That couldn't be compressed")
        } done: { [weak self] in self?.canUndo("Compress", made: $0.map(\.to)) }
    }

    func copy() {
        guard !picked.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(chosen.map { $0.url as NSURL })
        said = picked.count == 1 ? "Copied. ⌘V puts it in another folder" : "Copied \(picked.count) items"
    }
    func paste(moving: Bool) {
        let files = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        files.isEmpty ? (said = "There are no files on the clipboard") : bring(files, into: place, moving: moving)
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
                let here = pairs.map(\.to.standardizedFileURL).filter { $0.deletingLastPathComponent().path == place.path }
                if !here.isEmpty { wanted = Set(here) }
            }
            said = problem ?? ""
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
private func sorted(_ all: [Entry], by order: Browser.Order) -> [Entry] { all.sorted { Browser.before($0, $1, order) } }
/// A link that leads nowhere still takes up its name.
private func there(_ file: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: file.path)) != nil }
private func spare(in folder: URL, for file: URL, copy: Bool) -> URL {
    var isFolder: ObjCBool = false
    FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder)
    let plain = isFolder.boolValue && NSWorkspace.shared.isFilePackage(atPath: file.path) == false
    return folder.appendingPathComponent(freeName(file.lastPathComponent, copy: copy, folder: plain) { there(folder.appendingPathComponent($0)) })
}

// MARK: The window

final class FilesWindow: NSWindow, NSWindowDelegate, QLPreviewPanelDataSource {
    let browser: Browser

    init(_ browser: Browser) {
        self.browser = browser
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        appearance = NSAppearance(named: .darkAqua)
        isOpaque = false
        backgroundColor = .clear
        minSize = NSSize(width: 640, height: 380)
        delegate = self
        contentView = NSHostingView(rootView: FilesView(browser: browser, titled: { [weak self] in self?.title = $0 }).font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain).environment(\.colorScheme, .dark).tint(warm))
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
        case ("w", .command): performClose(nil)
        case ("m", .command): miniaturize(nil)
        case ("n", .command): Files.open(browser.place, anew: true)
        case ("n", [.command, .shift]): browser.newFolder()
        case ("f", .command): NotificationCenter.default.post(name: Self.find, object: browser)
        case ("[", .command): browser.goBack()
        case ("]", .command): browser.goAhead()
        case ("1", .command): Prefs.store.set("Icons", forKey: "filesLook")
        case ("2", .command): Prefs.store.set("List", forKey: "filesLook")
        case (".", [.command, .shift]), (">", [.command, .shift]): Prefs.store.set(!Prefs.on("filesHidden"), forKey: "filesHidden"); browser.look()
        case _ where typing: return super.performKeyEquivalent(with: event)
        case ("c", .command): browser.copy()
        case ("v", .command): browser.paste(moving: false)
        case ("v", [.command, .option]), ("√", [.command, .option]): browser.paste(moving: true)
        case ("d", .command): browser.duplicate()
        case ("o", .command): browser.open(browser.chosen)
        case ("z", .command): browser.takeBack()
        case ("a", .command): browser.picked = Set(browser.entries.map(\.url))
        case _ where event.keyCode == 51 && held == .command: browser.bin(browser.chosen.map(\.url))
        case _ where event.keyCode == 126: browser.up()
        case _ where event.keyCode == 125: browser.open(browser.chosen)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
    static let find = Notification.Name("RidgelineFilesFind")

    // MARK: Quick Look

    func preview() {
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible { panel.orderOut(nil) } else { panel.makeKeyAndOrderFront(nil) }
    }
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

private struct FilesView: View {
    @ObservedObject var browser: Browser
    let titled: (String) -> Void
    @AppStorage("filesLook") private var look = "Icons"
    @AppStorage("filesOrder") private var order = "Name"
    @AppStorage("filesHidden") private var hidden = false
    @AppStorage("filesPinned") private var pinned = ""
    @State private var over: URL?
    @State private var disks: [URL] = []
    @FocusState private var finding: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 208)
            VStack(spacing: 0) {
                top
                ZStack {
                    FileGrid(browser: browser, list: look == "List", entries: browser.entries, picked: browser.picked, renaming: browser.renaming)
                    if browser.closed { shut } else if browser.entries.isEmpty { Text(browser.typed.isEmpty ? "Nothing here" : "Nothing called that").foregroundStyle(quiet).allowsHitTesting(false) }
                }
                foot
            }
        }
        .background(Frost().overlay(Color(nsColor: NSColor(hex: "#04080f")).opacity(0.62))).ignoresSafeArea()
        .onAppear { titled(browser.name); mounted() }
        .onChange(of: browser.place) { titled(browser.name) }
        .onChange(of: browser.picked) { (NSApp.keyWindow as? FilesWindow)?.pickedChanged() }
        .onChange(of: order) { browser.look() }
        .onChange(of: hidden) { browser.look() }
        .task(id: browser.typed) {
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { browser.look() }
        }
        .onReceive(NotificationCenter.default.publisher(for: FilesWindow.find, object: browser)) { _ in finding = true }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in mounted() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in mounted() }
    }

    private func mounted() { disks = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []).map(\.standardizedFileURL) }

    // MARK: Places

    private var places: [(String, String, URL)] {
        let home = Files.home, cloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        var all = [("house", "Home", home), ("menubar.dock.rectangle", "Desktop", home.appendingPathComponent("Desktop")), ("doc", "Documents", home.appendingPathComponent("Documents")),
                   ("arrow.down.circle", "Downloads", home.appendingPathComponent("Downloads")), ("photo", "Pictures", home.appendingPathComponent("Pictures")), ("square.grid.2x2", "Applications", URL(fileURLWithPath: "/Applications"))]
        if FileManager.default.fileExists(atPath: cloud.path) { all.append(("icloud", "iCloud Drive", cloud)) }
        return all + pinned.split(separator: "\n").map { ("folder", ($0 as NSString).lastPathComponent, URL(fileURLWithPath: String($0))) }
    }

    private var sidebar: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(places, id: \.2) { row($0.0, $0.1, $0.2) }
                Spacer().frame(height: 18)
                ForEach(disks, id: \.self) { row($0.path == "/" ? "laptopcomputer" : "externaldrive", $0.path == "/" ? "This Mac" : FileManager.default.displayName(atPath: $0.path), $0) }
                row(browser.place == Files.trash ? "trash.fill" : "trash", "Trash", Files.trash)
            }
            .padding(EdgeInsets(top: 52, leading: 12, bottom: 16, trailing: 6))
        }
    }

    private func row(_ icon: String, _ name: String, _ place: URL) -> some View {
        let here = browser.place.path == place.path, isPinned = pinned.split(separator: "\n").contains { $0 == place.path }
        return Button { browser.go(place) } label: {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.system(size: 14)).foregroundStyle(here ? warm : quiet).frame(width: 20)
                Text(name).fontWeight(here ? .semibold : .regular).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 32).background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(over == place ? 0.2 : 0))).contentShape(Rectangle())
        }
        .accessibilityAddTraits(here ? .isSelected : [])
        .contextMenu {
            Button("Open in New Window") { Files.open(place, anew: true) }
            if isPinned { Button("Remove from Sidebar") { pinned = pinned.split(separator: "\n").filter { $0 != place.path }.joined(separator: "\n") } }
            if place == Files.trash { Button("Empty Trash…") { emptyTrash() } }
            if disks.contains(place), place.path != "/" { Button("Eject") { eject(place) } }
        }
        .dropDestination(for: URL.self) { files, _ in
            place == Files.trash ? browser.bin(files) : browser.bring(files, into: place, moving: !NSEvent.modifierFlags.contains(.option) && oneDisk(files, place))
            return true
        } isTargeted: { over = $0 ? place : nil }
    }
    private func eject(_ disk: URL) {
        FileManager.default.unmountVolume(at: disk, options: [.allPartitionsAndEjectDisk]) { problem in
            DispatchQueue.main.async { browser.tell(problem?.localizedDescription ?? "You can unplug it now") }
        }
    }

    // MARK: Around the files

    private var top: some View {
        HStack(spacing: 4) {
            arrow("chevron.left", "Back", browser.back.isEmpty) { browser.goBack() }
            arrow("chevron.right", "Forward", browser.ahead.isEmpty) { browser.goAhead() }
            Text(browser.name).font(.system(size: 22, weight: .light)).lineLimit(1).padding(.leading, 8)
            Spacer(minLength: 16)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(quiet)
                TextField("Search", text: $browser.typed, prompt: Text("Search")).textFieldStyle(.plain).labelsHidden().focused($finding).onExitCommand { browser.typed = ""; finding = false }
            }
            .padding(.horizontal, 12).frame(width: 190, height: 30).background(Capsule().fill(.white.opacity(0.08)))
            arrow(look == "List" ? "square.grid.2x2" : "list.bullet", look == "List" ? "Show icons" : "Show a list", false) { look = look == "List" ? "Icons" : "List" }
            Menu {
                Button("New Folder") { browser.newFolder() }
                Button("New Window") { Files.open(browser.place, anew: true) }
                if !pinned.split(separator: "\n").contains(where: { $0 == browser.place.path }), !places.contains(where: { $0.2.path == browser.place.path }) { Button("Add This Folder to the Sidebar") { pinned += (pinned.isEmpty ? "" : "\n") + browser.place.path } }
                Divider()
                Picker("Sort By", selection: $order) { ForEach(Browser.Order.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) } }
                Toggle("Show Hidden Files", isOn: $hidden)
                Divider()
                if browser.place == Files.trash { Button("Empty Trash…") { emptyTrash() } }
                Button("Open in Apple's Finder") { Files.apple(browser.place) }
            } label: { Image(systemName: "ellipsis").font(.system(size: 14)).frame(width: 34, height: 34).contentShape(Rectangle()) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 8, trailing: 16))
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
                        Button(step.path == "/" ? "This Mac" : FileManager.default.displayName(atPath: step.path)) { browser.go(step) }.foregroundStyle(step == trail.last ? bright : quiet)
                    }
                }
            }
            Spacer(minLength: 20)
            Text(note).foregroundStyle(browser.busy.isEmpty && browser.said.isEmpty ? quiet : warm).monospacedDigit().lineLimit(1).fixedSize()
        }
        .font(.system(size: 12)).padding(EdgeInsets(top: 8, leading: 22, bottom: 14, trailing: 22))
    }
    private var path: [URL] {
        var all = [browser.place]
        while let last = all.last, last.path != "/", last.path != Files.home.path, all.count < 20 { all.append(last.deletingLastPathComponent().standardizedFileURL) }
        return all.reversed()
    }
    private var note: String {
        if !browser.busy.isEmpty { return browser.busy }
        if !browser.said.isEmpty { return browser.said }
        let chosen = browser.chosen
        if chosen.isEmpty { return browser.entries.count == 1 ? "1 item" : "\(browser.entries.count) items" }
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

/// Finder's rule: dragging moves on one disk and copies to another.
private func oneDisk(_ files: [URL], _ folder: URL) -> Bool {
    func disk(_ url: URL) -> NSObject? { (try? url.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject }
    guard let to = disk(folder) else { return false }
    return files.allSatisfy { disk($0) == to }
}

// MARK: The files themselves

private struct FileGrid: NSViewRepresentable {
    @ObservedObject var browser: Browser
    let list: Bool, entries: [Entry], picked: Set<URL>, renaming: URL?

    func makeCoordinator() -> Shelf { Shelf(browser) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(), view = ShelfView()
        view.shelf = context.coordinator
        context.coordinator.view = view
        view.collectionViewLayout = NSCollectionViewFlowLayout()
        view.isSelectable = true
        view.allowsMultipleSelection = true
        view.backgroundColors = [.clear]
        view.register(FileTile.self, forItemWithIdentifier: FileTile.id)
        view.registerForDraggedTypes([.fileURL])
        view.setDraggingSourceOperationMask([.copy, .move, .delete, .generic], forLocal: false)
        view.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        view.setAccessibilityLabel("Files")
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) { context.coordinator.show(entries, list: list, picked: picked, renaming: renaming) }
}

/// Keeps the grid and the browser the same.
@MainActor private final class Shelf: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    let browser: Browser
    weak var view: ShelfView?
    private var entries: [Entry] = [], place: URL?, busy = false
    private(set) var list = false
    init(_ browser: Browser) { self.browser = browser }

    func show(_ next: [Entry], list: Bool, picked: Set<URL>, renaming: URL?) {
        guard let view else { return }
        let fresh = place != browser.place
        if next != entries || list != self.list || fresh {
            entries = next
            self.list = list
            place = browser.place
            view.reloadData()
            if fresh { view.scroll(.zero) }
        }
        let want = Set(entries.indices.filter { picked.contains(entries[$0].url) }.map { IndexPath(item: $0, section: 0) })
        if view.selectionIndexPaths != want {
            busy = true
            view.selectionIndexPaths = want
            busy = false
            if want.count == 1 { view.scrollToItems(at: want, scrollPosition: .nearestHorizontalEdge) }
        }
        if let renaming, let at = entries.firstIndex(where: { $0.url == renaming }) {
            view.layoutSubtreeIfNeeded()
            (view.item(at: IndexPath(item: at, section: 0)) as? FileTile)?.edit()
        }
    }

    func entry(_ path: IndexPath) -> Entry? { entries.indices.contains(path.item) ? entries[path.item] : nil }

    /// Goes to the first name that starts with what you type.
    func jump(to letters: String) {
        guard let at = entries.firstIndex(where: { $0.name.lowercased().hasPrefix(letters) }) else { return }
        browser.picked = [entries[at].url]
    }

    func collectionView(_: NSCollectionView, numberOfItemsInSection _: Int) -> Int { entries.count }
    func collectionView(_ view: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem {
        let tile = view.makeItem(withIdentifier: FileTile.id, for: path) as! FileTile
        if let entry = entry(path) { tile.show(entry, list: list) { [weak self] in self?.browser.rename(entry.url, to: $0) } stop: { [weak self] in self?.browser.renaming = nil } }
        return tile
    }
    func collectionView(_ view: NSCollectionView, layout _: NSCollectionViewLayout, sizeForItemAt _: IndexPath) -> NSSize {
        list ? NSSize(width: max(view.bounds.width - 32, 100), height: 34) : NSSize(width: 124, height: 146)
    }
    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, insetForSectionAt _: Int) -> NSEdgeInsets { NSEdgeInsets(top: 8, left: 16, bottom: 20, right: 16) }
    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, minimumLineSpacingForSectionAt _: Int) -> CGFloat { list ? 0 : 10 }
    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, minimumInteritemSpacingForSectionAt _: Int) -> CGFloat { list ? 0 : 8 }
    func collectionView(_: NSCollectionView, didSelectItemsAt _: Set<IndexPath>) { chose() }
    func collectionView(_: NSCollectionView, didDeselectItemsAt _: Set<IndexPath>) { chose() }
    private func chose() {
        guard !busy, let view else { return }
        let now = Set(view.selectionIndexPaths.compactMap { entry($0)?.url })
        if now != browser.picked { DispatchQueue.main.async { self.browser.picked = now } }
        browser.tell("")
    }

    // MARK: Dragging

    func collectionView(_: NSCollectionView, pasteboardWriterForItemAt path: IndexPath) -> NSPasteboardWriting? { entry(path)?.url as NSURL? }

    func collectionView(_: NSCollectionView, validateDrop info: NSDraggingInfo, proposedIndexPath path: AutoreleasingUnsafeMutablePointer<NSIndexPath>, dropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
        let files = files(info)
        guard !files.isEmpty else { return [] }
        let folder: URL
        if dropOperation.pointee == .on, let entry = entry(path.pointee as IndexPath), entry.folder, !files.contains(entry.url) { folder = entry.url } else {
            // Anywhere else means the folder you're looking at.
            path.pointee = NSIndexPath(forItem: entries.count, inSection: 0)
            dropOperation.pointee = .before
            folder = browser.place
            if files.allSatisfy({ $0.deletingLastPathComponent().path == folder.path }), !NSEvent.modifierFlags.contains(.option) { return [] }
        }
        return moves(files, folder) ? .move : .copy
    }
    func collectionView(_: NSCollectionView, acceptDrop info: NSDraggingInfo, indexPath path: IndexPath, dropOperation: NSCollectionView.DropOperation) -> Bool {
        let files = files(info), folder = dropOperation == .on ? entry(path)?.url ?? browser.place : browser.place
        guard !files.isEmpty else { return false }
        browser.bring(files, into: folder, moving: moves(files, folder))
        return true
    }
    private func moves(_ files: [URL], _ folder: URL) -> Bool { !NSEvent.modifierFlags.contains(.option) && oneDisk(files, folder) }
    private func files(_ info: NSDraggingInfo) -> [URL] { (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map(\.standardizedFileURL) }
}

private final class ShelfView: NSCollectionView {
    weak var shelf: Shelf?
    private var letters = "", typedAt = Date.distantPast

    override func setFrameSize(_ size: NSSize) {
        let wider = size.width != frame.width
        super.setFrameSize(size)
        if wider { collectionViewLayout?.invalidateLayout() } // a list is as wide as its window
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        guard event.clickCount == 2, let path = indexPathForItem(at: convert(event.locationInWindow, from: nil)), let shelf, let entry = shelf.entry(path) else { return }
        shelf.browser.open([entry])
    }

    override func keyDown(with event: NSEvent) {
        guard let browser = shelf?.browser else { return }
        let word = event.charactersIgnoringModifiers ?? ""
        switch event.keyCode {
        case 36, 76: if browser.picked.count == 1 { browser.renaming = browser.picked.first }
        case 49: (window as? FilesWindow)?.preview()
        case 53: browser.picked = []
        default:
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty, let first = word.unicodeScalars.first, CharacterSet.alphanumerics.contains(first) else { return super.keyDown(with: event) }
            letters = Date().timeIntervalSince(typedAt) < 0.9 ? letters + word.lowercased() : word.lowercased()
            typedAt = Date()
            shelf?.jump(to: letters)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let shelf else { return nil }
        let browser = shelf.browser, menu = NSMenu(), path = indexPathForItem(at: convert(event.locationInWindow, from: nil))
        func add(_ title: String, _ run: @escaping () -> Void) { menu.addItem(MenuChoice(title, run)) }
        guard let path, let entry = shelf.entry(path) else {
            browser.picked = []
            add("New Folder") { browser.newFolder() }
            add("Paste") { browser.paste(moving: false) }
            menu.addItem(.separator())
            add("Copy This Folder's Path") { [weak browser] in if let browser { put(browser.place.path) } }
            add("Open in Terminal") { NSWorkspace.shared.open([browser.place], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"), configuration: NSWorkspace.OpenConfiguration()) }
            add("Open in Apple's Finder") { Files.apple(browser.place) }
            return menu
        }
        if !browser.picked.contains(entry.url) { browser.picked = [entry.url] }
        let files = browser.chosen.isEmpty ? [entry] : browser.chosen, urls = files.map(\.url)
        add("Open") { browser.open(files) }
        if files.count == 1, entry.folder { add("Open in New Window") { Files.open(entry.url, anew: true) } }
        if !entry.folder {
            let with = NSMenu()
            for app in NSWorkspace.shared.urlsForApplications(toOpen: entry.url).prefix(16) {
                let one = MenuChoice(app.deletingPathExtension().lastPathComponent) { NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
                one.image = NSWorkspace.shared.icon(forFile: app.path)
                one.image?.size = NSSize(width: 16, height: 16)
                with.addItem(one)
            }
            if with.numberOfItems > 0 { menu.addItem(withTitle: "Open With", action: nil, keyEquivalent: "").submenu = with }
        }
        add("Quick Look") { [weak self] in (self?.window as? FilesWindow)?.preview() }
        menu.addItem(.separator())
        if files.count == 1 { add("Rename") { browser.renaming = entry.url } }
        add("Copy") { browser.copy() }
        add("Copy Path") { put(urls.map(\.path).joined(separator: "\n")) }
        add("Duplicate") { browser.duplicate() }
        add("Compress") { browser.compress() }
        menu.addItem(.separator())
        add("Hold in the Notch") { Self.hold(urls) }
        add("AirDrop") { airDrop(urls) }
        let share = NSSharingServicePicker(items: urls).standardShareMenuItem
        share.title = "Share…"
        menu.addItem(share)
        menu.addItem(.separator())
        add("Move to Trash") { browser.bin(urls) }
        return menu
    }
    static var hold: ([URL]) -> Void = { _ in }
}

extension Files { static func onHold(_ run: @escaping ([URL]) -> Void) { ShelfView.hold = run } }

private func put(_ words: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(words, forType: .string)
}

/// A menu item that runs what it's given.
final class MenuChoice: NSMenuItem {
    private var run: () -> Void = {}
    convenience init(_ title: String, _ run: @escaping () -> Void) {
        self.init(title: title, action: #selector(go), keyEquivalent: "")
        self.run = run
        target = self
    }
    @objc private func go() { run() }
}

/// One file: a picture over its name, or a line with its date, size and kind.
private final class FileTile: NSCollectionViewItem, NSTextFieldDelegate {
    static let id = NSUserInterfaceItemIdentifier("file")
    private static let thumbs = NSCache<NSString, NSImage>()
    private let picture = NSImageView(), name = NSTextField(labelWithString: ""), about = (0..<3).map { _ in NSTextField(labelWithString: "") }
    private var entry: Entry?, list = false, renamed: (String) -> Void = { _ in }, stopped: () -> Void = {}, editing = false, made: QLThumbnailGenerator.Request?

    private final class Back: NSView {
        weak var tile: FileTile?
        override var isFlipped: Bool { true }
        override func layout() { super.layout(); tile?.place() }
    }

    override func loadView() {
        let back = Back()
        back.tile = self
        back.wantsLayer = true
        back.layer?.cornerRadius = 10
        view = back
        picture.imageScaling = .scaleProportionallyUpOrDown
        picture.unregisterDraggedTypes() // files land on the grid, not on a picture
        name.font = .systemFont(ofSize: 12)
        name.delegate = self
        name.cell?.truncatesLastVisibleLine = true
        for label in about { label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); label.textColor = NSColor(white: 1, alpha: 0.55); label.lineBreakMode = .byTruncatingTail }
        ([picture, name] + about).forEach(back.addSubview)
        back.setAccessibilityElement(true)
        back.setAccessibilityRole(.button)
    }

    func show(_ next: Entry, list: Bool, renamed: @escaping (String) -> Void, stop: @escaping () -> Void) {
        let same = entry == next && self.list == list
        (entry, self.list, self.renamed, stopped) = (next, list, renamed, stop)
        editing = false
        name.isEditable = false
        name.stringValue = next.name
        name.toolTip = next.name
        name.textColor = NSColor(white: 1, alpha: 0.92)
        name.alignment = list ? .left : .center
        name.maximumNumberOfLines = list ? 1 : 2
        name.lineBreakMode = list ? .byTruncatingMiddle : .byWordWrapping
        about[0].stringValue = next.changed == .distantPast ? "" : next.changed.formatted(date: .abbreviated, time: .shortened)
        about[1].stringValue = next.size.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
        about[2].stringValue = next.kind
        about.forEach { $0.isHidden = !list }
        view.setAccessibilityLabel(next.folder ? "\(next.name), folder" : next.name)
        if !same { draw(next) }
        paint()
        place()
    }

    fileprivate func place() {
        let wide = view.bounds.width
        if list {
            picture.frame = NSRect(x: 8, y: 5, width: 24, height: 24)
            let columns: [CGFloat] = wide > 620 ? [168, 82, 150] : wide > 420 ? [168, 82, 0] : [0, 0, 0]
            var x = wide - 8
            for at in [2, 1, 0] { x -= columns[at]; about[at].frame = NSRect(x: x, y: 9, width: max(columns[at] - 12, 0), height: 17) }
            name.frame = NSRect(x: 42, y: 9, width: max(x - 54, 40), height: 17)
        } else {
            picture.frame = NSRect(x: (wide - 88) / 2, y: 10, width: 88, height: 88)
            name.frame = NSRect(x: 4, y: 104, width: wide - 8, height: 34)
        }
    }

    private func draw(_ entry: Entry) {
        if let made { QLThumbnailGenerator.shared.cancel(made); self.made = nil }
        if entry.folder { return picture.image = Prefs.on("lamps") ? Folders.picture(lit: entry.changed > Date().addingTimeInterval(-86400)) : NSWorkspace.shared.icon(forFile: entry.url.path) }
        let key = "\(entry.url.path) \(entry.changed.timeIntervalSince1970)" as NSString
        if let known = Self.thumbs.object(forKey: key) { return picture.image = known }
        picture.image = NSWorkspace.shared.icon(forFile: entry.url.path)
        guard entry.url.pathExtension != "app" else { return }
        let ask = QLThumbnailGenerator.Request(fileAt: entry.url, size: CGSize(width: 88, height: 88), scale: view.window?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        made = ask
        QLThumbnailGenerator.shared.generateBestRepresentation(for: ask) { [weak self] found, _ in
            guard let image = found?.nsImage else { return } // its icon will do
            DispatchQueue.main.async {
                Self.thumbs.setObject(image, forKey: key)
                if self?.entry == entry { self?.picture.image = image }
            }
        }
    }

    override var isSelected: Bool { didSet { paint() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { paint() } }
    private func paint() {
        let lit = isSelected || highlightState == .forSelection || highlightState == .asDropTarget
        view.layer?.backgroundColor = CGColor(gray: 1, alpha: highlightState == .asDropTarget ? 0.24 : lit ? 0.14 : 0)
        view.setAccessibilitySelected(isSelected)
    }

    // MARK: Renaming

    func edit() {
        guard !editing, let entry else { return }
        editing = true
        name.stringValue = entry.url.lastPathComponent.replacingOccurrences(of: ":", with: "/")
        name.isEditable = true
        name.maximumNumberOfLines = 1
        name.focusRingType = .none
        view.window?.makeFirstResponder(name)
        let stem = entry.folder ? name.stringValue : (name.stringValue as NSString).deletingPathExtension
        name.currentEditor()?.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
    }
    func control(_: NSControl, textView _: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(cancelOperation(_:)) else { return false }
        end(nil)
        return true
    }
    func controlTextDidEndEditing(_: Notification) { end(name.stringValue) }
    private func end(_ typed: String?) {
        guard editing else { return }
        editing = false
        name.isEditable = false
        if let entry { name.stringValue = entry.name }
        name.maximumNumberOfLines = list ? 1 : 2
        view.window?.makeFirstResponder(collectionView)
        if let typed { renamed(typed) } else { stopped() }
    }
}

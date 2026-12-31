import QuickLookThumbnailing
import RidgelineCore
import SwiftUI
import UniformTypeIdentifiers

// The files themselves, as icons or as a list. Both are AppKit's, so thousands of files scroll smoothly and dragging works like Finder's.

struct FileGrid: NSViewRepresentable {
    @ObservedObject var browser: Browser
    let entries: [Entry], picked: Set<URL>, renaming: URL?

    func makeCoordinator() -> IconShelf { IconShelf(browser) }
    func makeNSView(context: Context) -> NSScrollView {
        let view = IconShelfView()
        view.shelf = context.coordinator
        view.collectionViewLayout = NSCollectionViewFlowLayout()
        view.isSelectable = true
        view.allowsMultipleSelection = true
        view.backgroundColors = [.clear]
        view.register(FileTile.self, forItemWithIdentifier: FileTile.id)
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        view.setDraggingSourceOperationMask([.copy, .move, .delete, .generic], forLocal: false)
        view.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        return context.coordinator.scroll(view, NSScrollView())
    }
    func updateNSView(_: NSScrollView, context: Context) { context.coordinator.show(entries, picked: picked, renaming: renaming) }
    static func dismantleNSView(_ scroll: NSScrollView, coordinator: IconShelf) { coordinator.leave(scroll) }
}

struct FileList: NSViewRepresentable {
    @ObservedObject var browser: Browser
    let rows: [Row], picked: Set<URL>, renaming: URL?
    var column: Int?, folder: URL? // for one of the columns: names alone

    func makeCoordinator() -> ListShelf { ListShelf(browser, column: column, folder: folder) }
    func makeNSView(context: Context) -> NSScrollView {
        let view = ListShelfView()
        view.shelf = context.coordinator
        view.style = .plain
        view.headerView = column != nil ? nil : Headings(frame: NSRect(x: 0, y: 0, width: 100, height: 28))
        view.backgroundColor = .clear
        view.rowHeight = 26
        view.intercellSpacing = NSSize(width: 0, height: 0)
        view.allowsMultipleSelection = true
        view.allowsColumnReordering = false
        view.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        for (order, wide, least) in [(Browser.Order.name, 300.0, 180.0), (.changed, 180, 90), (.size, 84, 60), (.kind, 150, 70)] where column == nil || order == .name {
            let column = NSTableColumn(identifier: .init(order.rawValue))
            column.headerCell = ColumnTitle(textCell: "")
            (column.width, column.minWidth) = (wide, self.column == nil ? least : 60)
            view.addTableColumn(column)
        }
        if column == nil { // your column widths
            view.autosaveName = "files"
            view.autosaveTableColumns = true
        }
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        view.target = context.coordinator
        view.doubleAction = #selector(ListShelf.open)
        view.setDraggingSourceOperationMask([.copy, .move, .delete, .generic], forLocal: false)
        view.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        return context.coordinator.scroll(view, WideScroll())
    }
    func updateNSView(_: NSScrollView, context: Context) { context.coordinator.show(rows, picked: picked, renaming: renaming) }
    static func dismantleNSView(_ scroll: NSScrollView, coordinator: ListShelf) { coordinator.leave(scroll) }
}

/// The name column takes up whatever room the window has.
private final class WideScroll: NSScrollView {
    private var wide: CGFloat = 0
    override func tile() {
        super.tile()
        guard contentSize.width != wide else { return }
        wide = contentSize.width
        (documentView as? NSTableView)?.sizeToFit()
    }
}

/// What the icons and the list share: keeping up with the browser, keys, menus and dragging.
@MainActor class Shelf: NSObject {
    let browser: Browser, column: Int?, folder: URL?
    weak var view: NSView?
    fileprivate var entries: [Entry] = [], place: URL?, busy = false
    private var letters = "", typedAt = Date.distantPast
    static var hold: ([URL]) -> Void = { _ in }
    init(_ browser: Browser, column: Int? = nil, folder: URL? = nil) { (self.browser, self.column, self.folder) = (browser, column, folder) }
    fileprivate var here: URL { folder ?? browser.place }

    fileprivate var list: Bool { false }
    fileprivate func scroll(_ view: NSView, _ scroll: NSScrollView) -> NSScrollView {
        self.view = view
        view.registerForDraggedTypes([.fileURL])
        view.setAccessibilityLabel("Files")
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = list && column == nil
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        if (column ?? 0) == 0 { DispatchQueue.main.async { view.window?.makeFirstResponder(view) } }
        return scroll
    }
    fileprivate func leave(_ scroll: NSScrollView) { if column == nil, place == browser.place { browser.scrolled = (scroll.contentView.bounds.origin, list) } }
    /// Back to where you were in this tab, or to the top of a new folder.
    fileprivate func arrive() {
        guard place != here, let view, let clip = view.enclosingScrollView else { return }
        place = here
        view.layoutSubtreeIfNeeded()
        if column == nil, let was = browser.scrolled, was.list == list { clip.contentView.scroll(to: was.at) } else { view.scroll(NSPoint(x: 0, y: -clip.contentInsets.top)) }
        clip.reflectScrolledClipView(clip.contentView)
    }
    fileprivate func entry(_ at: Int) -> Entry? { entries.indices.contains(at) ? entries[at] : nil }
    fileprivate func chose(_ at: some Sequence<Int>) {
        guard !busy else { return }
        let now = Set(at.compactMap { entry($0)?.url })
        if now != browser.picked { DispatchQueue.main.async { self.pick(now) } }
        browser.tell("")
    }

    fileprivate func pick(_ files: Set<URL>) { browser.pick(files, in: column) }

    /// Whether it was a key for files.
    fileprivate func key(_ event: NSEvent) -> Bool {
        let word = event.charactersIgnoringModifiers ?? "", typing = Date().timeIntervalSince(typedAt) < 0.9
        switch event.keyCode {
        case 36, 76: if browser.picked.count == 1 { browser.renaming = browser.picked.first }
        case 49 where !typing: (view?.window as? FilesWindow)?.preview()
        case 53: pick([])
        default:
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty, let first = word.unicodeScalars.first, CharacterSet.alphanumerics.contains(first) || typing && CharacterSet(charactersIn: " -_.").contains(first) else { return false }
            // Goes to the first name that starts with what you type.
            letters = typing ? letters + word.lowercased() : word.lowercased()
            typedAt = Date()
            if let one = entries.first(where: { $0.name.lowercased().hasPrefix(letters) }) { pick([one.url]) }
        }
        return true
    }

    // MARK: Dragging

    /// Where files would land: a folder under the pointer, or else the one you're looking at. nil when they can't.
    fileprivate func landing(_ info: NSDraggingInfo, on entry: Entry?) -> (folder: URL, inside: Bool, how: NSDragOperation)? {
        let files = files(info)
        guard !files.isEmpty else { return nil }
        if let entry, entry.folder, !files.contains(entry.url) { return (entry.url, true, moves(files, entry.url) ? .move : .copy) }
        let folder = here
        guard folder.isFileURL, !files.allSatisfy({ $0.deletingLastPathComponent().path == folder.path }) || NSEvent.modifierFlags.contains(.option) else { return nil }
        return (folder, false, moves(files, folder) ? .move : .copy)
    }
    fileprivate func land(_ info: NSDraggingInfo, on entry: Entry?) -> Bool {
        guard let to = landing(info, on: entry) else { return false }
        browser.bring(files(info), into: to.folder, moving: to.how == .move)
        return true
    }
    private func moves(_ files: [URL], _ folder: URL) -> Bool { !NSEvent.modifierFlags.contains(.option) && oneDisk(files, folder) }
    private func files(_ info: NSDraggingInfo) -> [URL] { (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map(\.standardizedFileURL) }

    // MARK: The menu

    func menu(for entry: Entry?) -> NSMenu {
        let browser = browser, menu = NSMenu()
        func add(_ title: String, _ run: @escaping () -> Void) { menu.addItem(MenuChoice(title, run)) }
        guard let entry else {
            pick([])
            guard browser.place.isFileURL else { return menu }
            add("New Folder") { browser.newFolder() }
            add("Paste") { browser.paste(moving: false) }
            menu.addItem(.separator())
            add("Copy This Folder's Path") { [weak browser] in if let browser { put(browser.here.path) } }
            add("Open in Terminal") { NSWorkspace.shared.open([browser.here], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"), configuration: NSWorkspace.OpenConfiguration()) }
            add("Get Info") { Files.info([browser.here]) }
            add("Open in Apple's Finder") { Files.apple(browser.here) }
            return menu
        }
        if !browser.picked.contains(entry.url) { pick([entry.url]) }
        let files = browser.chosen.isEmpty ? [entry] : browser.chosen, urls = files.map(\.url)
        add("Open") { browser.open(files) }
        if entry.folder {
            add("Open in New Tab") { browser.open(files, anew: true) }
            if files.count == 1 { add("Open in New Window") { Files.open(entry.url, anew: true) } }
            let pinned = Prefs.text("filesPinned").split(separator: "\n").map(String.init)
            if files.count == 1, !pinned.contains(entry.url.path) { add("Add to Sidebar") { Prefs.store.set((pinned + [entry.url.path]).joined(separator: "\n"), forKey: "filesPinned") } }
        }
        if !browser.folds, files.count == 1 { add("Show in Its Folder") { browser.go(entry.url.deletingLastPathComponent(), picking: [entry.url]) } }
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
        add("Quick Look") { [weak self] in (self?.view?.window as? FilesWindow)?.preview() }
        add("Get Info") { Files.info(urls) }
        if files.allSatisfy(Photo.opens) {
            menu.addItem(.separator())
            if files.count == 1 { add("Edit Photo") { PhotoWindow.open(entry.url) { make in browser.edit("Saving", [entry.url]) { _ in try make() } } } }
            add("Remove Background") { browser.edit("Removing the background from", urls) { var photo = try Photo($0); try photo.cutOut(); return photo } }
        }
        menu.addItem(.separator())
        if files.count == 1 { add("Rename") { browser.renaming = entry.url } }
        add("Copy") { browser.copy() }
        add("Copy Path") { put(urls.map(\.path).joined(separator: "\n")) }
        add("Duplicate") { browser.duplicate() }
        add("Compress") { browser.compress() }
        menu.addItem(.separator())
        let worn = files.map { Set($0.colors) }, all = worn.dropFirst().reduce(worn[0]) { $0.intersection($1) }
        let dots = NSMenu.palette(colors: tagOrder.map { tagInks[$0] }, titles: tagOrder.map { all.contains($0) ? "Remove \(tagNames[$0])" : tagNames[$0] }) { dots in
            let now = Set(dots.selectedItems.compactMap { dots.items.firstIndex(of: $0) }.map { tagOrder[$0] })
            if let one = now.symmetricDifference(all).first { browser.tag(files, one, on: now.contains(one)) }
        }
        dots.selectionMode = .selectAny
        dots.selectedItems = zip(dots.items, tagOrder).filter { all.contains($1) }.map(\.0)
        let tags = NSMenuItem(title: "Tags", action: nil, keyEquivalent: "")
        tags.submenu = dots
        menu.addItem(tags)
        menu.addItem(.separator())
        add("Hold in the Notch") { Self.hold(urls) }
        add("AirDrop") { airDrop(urls) }
        let share = NSSharingServicePicker(items: urls).standardShareMenuItem
        share.title = "Share…"
        menu.addItem(share)
        menu.addItem(.separator())
        add(urls.allSatisfy { $0.path.hasPrefix(Files.trash.path + "/") } ? "Put Back" : "Move to Trash") { browser.bin(urls) }
        return menu
    }
}

extension Files { static func onHold(_ run: @escaping ([URL]) -> Void) { Shelf.hold = run } }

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

/// A file's name, which you can change in place.
private final class NameField: NSTextField, NSTextFieldDelegate {
    private var entry: Entry?, renamed: (String) -> Void = { _ in }, stopped: () -> Void = {}, editing = false, most = 1

    func show(_ next: Entry, lines: Int, in browser: Browser) {
        (entry, most, editing, isEditable) = (next, lines, false, false)
        renamed = { [weak browser] in browser?.rename(next.url, to: $0) }
        stopped = { [weak browser] in browser?.renaming = nil }
        delegate = self
        font = .systemFont(ofSize: lines == 1 ? 13 : 12)
        textColor = NSColor(white: 1, alpha: 0.92)
        stringValue = next.name
        toolTip = next.name
        maximumNumberOfLines = lines
        lineBreakMode = lines == 1 ? .byTruncatingMiddle : .byWordWrapping
        cell?.truncatesLastVisibleLine = true
    }

    func edit() {
        guard !editing, let entry else { return }
        editing = true
        stringValue = entry.url.lastPathComponent.replacingOccurrences(of: ":", with: "/")
        isEditable = true
        maximumNumberOfLines = 1
        focusRingType = .none
        window?.makeFirstResponder(self)
        let stem = entry.folder ? stringValue : (stringValue as NSString).deletingPathExtension
        currentEditor()?.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
    }
    func control(_: NSControl, textView _: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(cancelOperation(_:)) else { return false }
        end(nil)
        return true
    }
    func controlTextDidEndEditing(_: Notification) { end(stringValue) }
    private func end(_ typed: String?) {
        guard editing else { return }
        editing = false
        isEditable = false
        if let entry { stringValue = entry.name }
        maximumNumberOfLines = most
        var files = superview
        while let one = files, !(one is NSTableView || one is NSCollectionView) { files = one.superview }
        window?.makeFirstResponder(files)
        if let typed { renamed(typed) } else { stopped() }
    }
}

/// Each tag's color, by its number.
let tagInks: [NSColor] = [.clear, .systemGray, .systemGreen, .systemPurple, .systemBlue, .systemYellow, .systemRed, .systemOrange]

/// A file's color tags, the last three overlapping like Finder's.
private final class Dots: NSView {
    var colors: [Int] = [] { didSet { isHidden = colors.isEmpty; needsDisplay = true; setAccessibilityLabel(colors.isEmpty ? nil : "Tags: " + colors.map { tagNames[$0] }.joined(separator: ", ")) } }
    var wide: CGFloat { colors.isEmpty ? 0 : 11 + CGFloat(min(colors.count, 3) - 1) * 6 }
    override func draw(_: NSRect) {
        for (at, one) in colors.suffix(3).enumerated() {
            let dot = NSBezierPath(ovalIn: NSRect(x: bounds.width - 10 - CGFloat(at) * 6, y: bounds.midY - 4.5, width: 9, height: 9))
            tagInks[one].setFill()
            dot.fill()
            NSColor(white: 0.08, alpha: 1).setStroke()
            dot.stroke()
        }
    }
}

/// The big picture beside the columns.
struct Closer: NSViewRepresentable {
    let entry: Entry
    func makeNSView(context _: Context) -> NSImageView {
        let view = Thumb(side: 200)
        for way in [NSLayoutConstraint.Orientation.horizontal, .vertical] { view.setContentCompressionResistancePriority(.defaultLow, for: way) }
        return view
    }
    func updateNSView(_ view: NSImageView, context _: Context) { (view as? Thumb)?.show(entry) }
}

/// A file's own picture, or its icon until that's ready.
private final class Thumb: NSImageView {
    private static let made = NSCache<NSString, NSImage>()
    private var entry: Entry?, asked: QLThumbnailGenerator.Request?, side: CGFloat = 88
    convenience init(side: CGFloat) {
        self.init(frame: .zero)
        self.side = side
    }

    func show(_ next: Entry, small: Bool = false) {
        guard entry != next else { return }
        entry = next
        imageScaling = .scaleProportionallyUpOrDown
        unregisterDraggedTypes() // files land on the folder, not on a picture
        if let asked { QLThumbnailGenerator.shared.cancel(asked); self.asked = nil }
        contentTintColor = nil
        if small, next.folder { // a lamp is too dark to make out at this size
            contentTintColor = Prefs.on("lamps") && next.changed > Date().addingTimeInterval(-86400) ? NSColor(warm) : NSColor(quiet).withAlphaComponent(0.8)
            return image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)
        }
        if next.folder { return image = Prefs.on("lamps") ? Folders.picture(lit: next.changed > Date().addingTimeInterval(-86400)) : NSWorkspace.shared.icon(forFile: next.url.path) }
        if small, let kind = UTType(filenameExtension: next.url.pathExtension), !kind.conforms(to: .image), !kind.conforms(to: .movie) { return image = NSWorkspace.shared.icon(forFile: next.url.path) } // a page this small is a white square
        let key = "\(next.url.path) \(next.changed.timeIntervalSince1970) \(side)" as NSString
        if let known = Self.made.object(forKey: key) { return image = known }
        image = NSWorkspace.shared.icon(forFile: next.url.path)
        guard next.url.pathExtension != "app", !next.away else { return } // looking inside would download it
        let ask = QLThumbnailGenerator.Request(fileAt: next.url, size: CGSize(width: side, height: side), scale: window?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        asked = ask
        QLThumbnailGenerator.shared.generateBestRepresentation(for: ask) { [weak self] found, _ in
            guard let picture = found?.nsImage else { return } // its icon will do
            DispatchQueue.main.async {
                Self.made.setObject(picture, forKey: key)
                if self?.entry == next { self?.image = picture }
            }
        }
    }
}

// MARK: Icons

@MainActor final class IconShelf: Shelf, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    func show(_ next: [Entry], picked: Set<URL>, renaming: URL?) {
        guard let view = view as? NSCollectionView else { return }
        if next != entries || place != browser.place {
            entries = next
            view.reloadData()
            arrive()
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
            (view.item(at: IndexPath(item: at, section: 0)) as? FileTile)?.name.edit()
        }
    }

    func collectionView(_: NSCollectionView, numberOfItemsInSection _: Int) -> Int { entries.count }
    func collectionView(_ view: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem {
        let tile = view.makeItem(withIdentifier: FileTile.id, for: path) as! FileTile
        if let entry = entry(path.item) { tile.show(entry, in: browser) }
        return tile
    }
    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, sizeForItemAt _: IndexPath) -> NSSize { NSSize(width: 124, height: 146) }
    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, insetForSectionAt _: Int) -> NSEdgeInsets { NSEdgeInsets(top: 8, left: 16, bottom: 20, right: 16) }
    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, minimumLineSpacingForSectionAt _: Int) -> CGFloat { 10 }
    func collectionView(_: NSCollectionView, layout _: NSCollectionViewLayout, minimumInteritemSpacingForSectionAt _: Int) -> CGFloat { 8 }
    func collectionView(_ view: NSCollectionView, didSelectItemsAt _: Set<IndexPath>) { chose(view.selectionIndexPaths.map(\.item)) }
    func collectionView(_ view: NSCollectionView, didDeselectItemsAt _: Set<IndexPath>) { chose(view.selectionIndexPaths.map(\.item)) }

    func collectionView(_: NSCollectionView, pasteboardWriterForItemAt path: IndexPath) -> NSPasteboardWriting? { entry(path.item)?.url as NSURL? }
    func collectionView(_: NSCollectionView, validateDrop info: NSDraggingInfo, proposedIndexPath path: AutoreleasingUnsafeMutablePointer<NSIndexPath>, dropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
        guard let to = landing(info, on: dropOperation.pointee == .on ? entry(path.pointee.item) : nil) else { return [] }
        if !to.inside {
            path.pointee = NSIndexPath(forItem: entries.count, inSection: 0)
            dropOperation.pointee = .before
        }
        return to.how
    }
    func collectionView(_: NSCollectionView, acceptDrop info: NSDraggingInfo, indexPath path: IndexPath, dropOperation: NSCollectionView.DropOperation) -> Bool { land(info, on: dropOperation == .on ? entry(path.item) : nil) }
}

private final class IconShelfView: NSCollectionView {
    weak var shelf: IconShelf?

    override func setFrameSize(_ size: NSSize) {
        let wider = size.width != frame.width
        super.setFrameSize(size)
        if wider { collectionViewLayout?.invalidateLayout() }
    }
    private func entry(_ event: NSEvent) -> Entry? { indexPathForItem(at: convert(event.locationInWindow, from: nil)).flatMap { shelf?.entry($0.item) } }
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2, let entry = entry(event) { shelf?.browser.open([entry], anew: event.modifierFlags.contains(.command)) }
    }
    override func keyDown(with event: NSEvent) { if shelf?.key(event) != true { super.keyDown(with: event) } }
    override func menu(for event: NSEvent) -> NSMenu? { shelf?.menu(for: entry(event)) }
}

/// A picture over its name.
private final class FileTile: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("file")
    private let picture = Thumb(), dots = Dots(frame: NSRect(x: 90, y: 118, width: 26, height: 14))
    let name = NameField(labelWithString: "")

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 124, height: 146))
        view.wantsLayer = true
        view.layer?.cornerRadius = 10
        picture.frame = NSRect(x: 18, y: 48, width: 88, height: 88)
        name.frame = NSRect(x: 4, y: 8, width: 116, height: 34)
        name.alignment = .center
        [picture, name, dots].forEach(view.addSubview)
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.button)
    }
    func show(_ entry: Entry, in browser: Browser) {
        picture.show(entry)
        name.show(entry, lines: 2, in: browser)
        dots.colors = entry.colors
        view.setAccessibilityLabel(([entry.name] + (entry.folder ? ["folder"] : []) + entry.colors.map { "\(tagNames[$0]) tag" }).joined(separator: ", "))
        paint()
    }

    override var isSelected: Bool { didSet { paint() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { paint() } }
    private func paint() {
        let lit = isSelected || highlightState == .forSelection || highlightState == .asDropTarget
        view.layer?.backgroundColor = CGColor(gray: 1, alpha: highlightState == .asDropTarget ? 0.24 : lit ? 0.14 : 0)
        view.setAccessibilitySelected(isSelected)
    }
}

// MARK: The list

@MainActor final class ListShelf: Shelf, NSTableViewDataSource, NSTableViewDelegate {
    private var rows: [Row] = []
    override fileprivate var list: Bool { true }

    func show(_ next: [Row], picked: Set<URL>, renaming: URL?) {
        guard let view = view as? NSTableView else { return }
        if next != rows || place != here {
            rows = next
            entries = next.map(\.entry)
            busy = true
            view.reloadData()
            busy = false
            arrive()
        }
        for column in view.tableColumns {
            guard let order = Browser.Order(rawValue: column.identifier.rawValue), let cell = column.headerCell as? ColumnTitle else { continue }
            cell.stringValue = order == .changed ? browser.place == Files.recents ? "Last Opened" : "Date Modified" : order.rawValue
            // Names go up from A. Dates and sizes go down from the newest and the biggest.
            cell.up = order == browser.order ? (order == .name || order == .kind) != browser.flipped : nil
        }
        view.headerView?.needsDisplay = true
        var want = IndexSet(entries.indices.filter { picked.contains(entries[$0].url) })
        // The folder that's open in the next column stays marked.
        if let column, want.isEmpty, browser.trail.indices.contains(column), let at = entries.firstIndex(where: { $0.url == browser.trail[column] }) { want = [at] }
        if let column, browser.reaching == column, !rows.isEmpty {
            browser.reaching = nil
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
        if view.selectedRowIndexes != want {
            busy = true
            view.selectRowIndexes(want, byExtendingSelection: false)
            busy = false
            if want.count == 1 { view.scrollRowToVisible(want.first!) }
        }
        if let renaming, let at = entries.firstIndex(where: { $0.url == renaming }) { (view.view(atColumn: 0, row: at, makeIfNecessary: true) as? NameCell)?.name.edit() }
    }

    /// The arrow keys open and close a folder where it is.
    fileprivate func fold(_ open: Bool) -> Bool {
        guard browser.folds, browser.chosen.count == 1, let one = browser.chosen.first, one.folder, browser.isUnfolded(one.url) != open else { return false }
        browser.fold(one.url)
        return true
    }
    @objc func open() { if let view = view as? NSTableView, let entry = entry(view.clickedRow), column == nil || !entry.folder || NSEvent.modifierFlags.contains(.command) { browser.open([entry], anew: NSEvent.modifierFlags.contains(.command)) } }

    func numberOfRows(in _: NSTableView) -> Int { rows.count }
    func tableView(_ view: NSTableView, viewFor column: NSTableColumn?, row at: Int) -> NSView? {
        guard rows.indices.contains(at), let column, let order = Browser.Order(rawValue: column.identifier.rawValue) else { return nil }
        let entry = rows[at].entry
        if order == .name {
            let cell = view.makeView(withIdentifier: column.identifier, owner: nil) as? NameCell ?? NameCell()
            cell.identifier = column.identifier
            cell.show(rows[at], in: browser, column: self.column != nil)
            return cell
        }
        let cell = view.makeView(withIdentifier: column.identifier, owner: nil) as? WordsCell ?? WordsCell()
        cell.identifier = column.identifier
        switch order {
        case .changed: cell.words.stringValue = entry.changed == .distantPast ? "" : Self.dates.string(from: entry.changed)
        case .size: cell.words.stringValue = entry.size.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "--"
        default: cell.words.stringValue = entry.kind
        }
        return cell
    }
    /// Today and Yesterday by name.
    private static let dates = { let one = DateFormatter(); (one.dateStyle, one.timeStyle, one.doesRelativeDateFormatting) = (.medium, .short, true); return one }()
    func tableView(_: NSTableView, rowViewForRow _: Int) -> NSTableRowView? { Line() }
    func tableViewSelectionDidChange(_: Notification) { if let view = view as? NSTableView { chose(view.selectedRowIndexes) } }
    func tableView(_: NSTableView, didClick column: NSTableColumn) { if let order = Browser.Order(rawValue: column.identifier.rawValue) { browser.sort(by: order) } }

    func tableView(_: NSTableView, pasteboardWriterForRow at: Int) -> NSPasteboardWriting? { entry(at)?.url as NSURL? }
    func tableView(_ view: NSTableView, validateDrop info: NSDraggingInfo, proposedRow at: Int, proposedDropOperation how: NSTableView.DropOperation) -> NSDragOperation {
        guard let to = landing(info, on: how == .on ? entry(at) : nil) else { return [] }
        if !to.inside { view.setDropRow(-1, dropOperation: .on) }
        return to.how
    }
    func tableView(_: NSTableView, acceptDrop info: NSDraggingInfo, row at: Int, dropOperation how: NSTableView.DropOperation) -> Bool { land(info, on: how == .on ? entry(at) : nil) }
}

private final class ListShelfView: NSTableView {
    weak var shelf: ListShelf?
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 123 || event.keyCode == 124, let shelf, let column = shelf.column { return shelf.browser.reach(event.keyCode == 124, from: column) }
        if event.keyCode == 123 || event.keyCode == 124, shelf?.fold(event.keyCode == 124) == true { return }
        if shelf?.key(event) != true { super.keyDown(with: event) }
    }
    override func menu(for event: NSEvent) -> NSMenu? { shelf?.menu(for: shelf?.entry(row(at: convert(event.locationInWindow, from: nil)))) }
}

private final class Line: NSTableRowView {
    override var isEmphasized: Bool { get { false } set {} }
    override func drawSelection(in _: NSRect) { fill(0.14) }
    override func drawDraggingDestinationFeedback(in _: NSRect) { fill(0.24) }
    private func fill(_ alpha: CGFloat) {
        NSColor(white: 1, alpha: alpha).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 0.5), xRadius: 6, yRadius: 6).fill()
    }
}

/// The titles alone, without the grey bar behind them.
private final class Headings: NSTableHeaderView {
    override func draw(_: NSRect) {
        guard let columns = tableView?.tableColumns else { return }
        for (at, column) in columns.enumerated() { column.headerCell.draw(withFrame: headerRect(ofColumn: at), in: self) }
    }
}

/// A column's title, with an arrow while the files are in its order.
private final class ColumnTitle: NSTableHeaderCell {
    var up: Bool?
    override func draw(withFrame frame: NSRect, in _: NSView) {
        let inset: CGFloat = stringValue == "Name" ? 40 : 8, words = NSAttributedString(string: stringValue, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: up == nil ? .regular : .semibold), .foregroundColor: NSColor(white: 1, alpha: up == nil ? 0.55 : 0.85)])
        let high = words.size().height
        words.draw(with: NSRect(x: frame.minX + inset, y: frame.midY - high / 2, width: max(frame.width - inset - 20, 0), height: high), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        guard let up, let arrow = NSImage(systemSymbolName: up ? "chevron.up" : "chevron.down", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 8, weight: .bold).applying(.init(paletteColors: [NSColor(white: 1, alpha: 0.7)]))) else { return }
        arrow.draw(in: NSRect(x: frame.maxX - 18, y: frame.midY - arrow.size.height / 2, width: arrow.size.width, height: arrow.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

private final class WordsCell: NSView {
    let words = NSTextField(labelWithString: "")
    override init(frame: NSRect) {
        super.init(frame: frame)
        words.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        words.textColor = NSColor(white: 1, alpha: 0.55)
        words.lineBreakMode = .byTruncatingTail
        addSubview(words)
    }
    required init?(coder _: NSCoder) { nil }
    override func layout() { super.layout(); words.frame = NSRect(x: 6, y: (bounds.height - 16) / 2, width: max(bounds.width - 12, 0), height: 16) }
}

/// A triangle for a folder, a small picture and the name.
private final class NameCell: NSView {
    private let triangle = NSButton(), picture = Thumb(), cloud = NSImageView(), dots = Dots()
    let name = NameField(labelWithString: "")
    private var deep = 0, column = false, turn: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        triangle.isBordered = false
        triangle.imagePosition = .imageOnly
        triangle.contentTintColor = NSColor(white: 1, alpha: 0.55)
        triangle.target = self
        triangle.action = #selector(turned)
        cloud.image = NSImage(systemSymbolName: "icloud.and.arrow.down", accessibilityDescription: "Not downloaded")
        cloud.contentTintColor = NSColor(white: 1, alpha: 0.45)
        [triangle, picture, name, cloud, dots].forEach(addSubview)
    }
    required init?(coder _: NSCoder) { nil }
    @objc private func turned() { turn() }

    func show(_ row: Row, in browser: Browser, column: Bool) {
        let entry = row.entry, open = !column && browser.isUnfolded(entry.url)
        self.column = column
        dots.colors = entry.colors
        deep = row.deep
        triangle.isHidden = !entry.folder || !browser.folds
        triangle.image = NSImage(systemSymbolName: open ? "chevron.down" : "chevron.right", accessibilityDescription: open ? "Close folder" : "Open folder here")?.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        triangle.isEnabled = !column // in a column it only says there's more
        turn = { [weak browser] in browser?.fold(entry.url) }
        cloud.isHidden = !entry.away
        picture.show(entry, small: true)
        name.show(entry, lines: 1, in: browser)
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let x = column ? -2 : 14 + CGFloat(deep) * 18, middle = bounds.height / 2
        var end = bounds.width - (column ? 14 : 6)
        if column, !triangle.isHidden { end -= 16 }
        triangle.frame = NSRect(x: column ? end : x, y: middle - 9, width: 18, height: 18)
        picture.frame = NSRect(x: x + 20, y: middle - 9, width: 18, height: 18)
        if !dots.isHidden { end -= dots.wide; dots.frame = NSRect(x: end, y: middle - 7, width: dots.wide, height: 14); end -= 6 }
        if !cloud.isHidden { end -= 16; cloud.frame = NSRect(x: end, y: middle - 8, width: 16, height: 16); end -= 6 }
        name.frame = NSRect(x: x + 45, y: middle - 8.5, width: max(end - x - 45, 40), height: 17)
    }
}

import RidgelineCore
import SwiftUI

/// Your folders, sliding in from the left edge. Rest the pointer there for a moment, then drag files out or drop them in.
@MainActor final class Side: ObservableObject {
    @Published fileprivate var folder: URL?
    @Published fileprivate var files: [URL] = []
    @Published fileprivate var said = ""
    @Published fileprivate var shown = false
    private var panel: NSPanel?, monitor: Any?, waiting: DispatchWorkItem?, watch: Timer?
    private static let wide: CGFloat = 300

    static var folders: [URL] {
        let names = Prefs.store.stringArray(forKey: "sideFolders") ?? ["Desktop", "Documents", "Downloads", "Pictures"].map { NSHomeDirectory() + "/" + $0 }
        return names.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
    static func set(_ all: [URL]) { Prefs.store.set(all.map(\.path), forKey: "sideFolders") }

    func match() {
        let on = Prefs.on("side")
        if on, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in MainActor.assumeIsolated { self?.moved(event.type == .leftMouseDragged) } }
        } else if !on, let old = monitor { NSEvent.removeMonitor(old); monitor = nil; close() }
    }

    /// The middle of the left edge, so the corners and the menu bar stay free. Dragging waits longer, because the edge also snaps windows.
    private func moved(_ dragging: Bool) {
        let p = NSEvent.mouseLocation
        guard !shown, let screen = NSScreen.screens.min(by: { $0.frame.minX < $1.frame.minX }), p.x <= screen.frame.minX + 1, abs(p.y - screen.frame.midY) < screen.frame.height * 0.3 else { waiting?.cancel(); waiting = nil; return }
        guard waiting == nil, !dragging || NSPasteboard(name: .drag).types?.contains(.fileURL) == true && NSPasteboard(name: .drag).changeCount != dragged else { return }
        let work = DispatchWorkItem { [weak self] in self?.waiting = nil; if NSEvent.mouseLocation.x <= screen.frame.minX + 1 { self?.show(on: screen) } }
        waiting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (dragging ? 0.5 : 0.28), execute: work)
    }
    private var dragged = NSPasteboard(name: .drag).changeCount

    func show(on screen: NSScreen? = NSScreen.screens.first) {
        guard let screen else { return }
        if panel == nil {
            let made = desktopPanel(SideView(side: self))
            made.level = .popUpMenu
            panel = made
        }
        dragged = NSPasteboard(name: .drag).changeCount
        said = ""
        panel?.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.midY - 300, width: Self.wide + 30, height: 600), display: true)
        panel?.orderFrontRegardless()
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { shown = true }
        if folder == nil { look(Self.folders.first) } else { look(folder) }
        watch?.invalidate()
        watch = .scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self, let frame = self.panel?.frame, NSEvent.pressedMouseButtons == 0, !frame.insetBy(dx: -24, dy: -24).contains(NSEvent.mouseLocation), !self.held { self.close() } }
        }
    }
    var held = false // stays open for the build's own check
    func close() {
        guard shown else { return }
        watch?.invalidate()
        withAnimation(.easeIn(duration: 0.2)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in if self?.shown == false { self?.panel?.orderOut(nil) } }
    }

    fileprivate func look(_ next: URL?) {
        folder = next
        guard let next else { return files = [] }
        Task {
            let found = await Task.detached { () -> [URL] in
                let all = (try? FileManager.default.contentsOfDirectory(at: next, includingPropertiesForKeys: [.addedToDirectoryDateKey, .contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
                let dated = all.map { file -> (URL, Date) in let about = try? file.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey]); return (file, max(about?.addedToDirectoryDate ?? .distantPast, about?.contentModificationDate ?? .distantPast)) }
                return dated.sorted { $0.1 > $1.1 }.prefix(60).map(\.0)
            }.value
            if folder == next { files = found }
        }
    }

    /// Moves them the way Finder would, and never over something that's there.
    fileprivate func take(_ dropped: [URL], into folder: URL) {
        var moved = 0
        for file in dropped where file.deletingLastPathComponent().standardizedFileURL != folder.standardizedFileURL {
            let to = folder.appendingPathComponent(file.lastPathComponent)
            guard !FileManager.default.fileExists(atPath: to.path) else { said = "\(file.lastPathComponent) is already there"; continue }
            do { try FileManager.default.moveItem(at: file, to: to); moved += 1 } catch { said = "\(file.lastPathComponent) couldn't be moved" }
        }
        if moved > 0 { said = "Moved \(moved == 1 ? "1 file" : "\(moved) files") to \(folder.lastPathComponent)" }
        look(folder)
    }
}

private struct SideView: View {
    @ObservedObject var side: Side
    @State private var over: URL?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Side.folders, id: \.self) { folder in
                Button { side.look(folder) } label: {
                    HStack(spacing: 12) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path)).resizable().frame(width: 26, height: 26)
                        Text(folder.lastPathComponent).fontWeight(side.folder == folder ? .semibold : .regular).lineLimit(1)
                        Spacer(minLength: 0)
                        if side.folder == folder { Circle().fill(warm).frame(width: 5, height: 5) }
                    }
                    .padding(.horizontal, 12).frame(height: 38).background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(over == folder ? 0.2 : 0))).contentShape(Rectangle())
                }
                .contextMenu { Button("Open in Finder") { NSWorkspace.shared.open(folder); side.close() } }
                .dropDestination(for: URL.self) { files, _ in side.take(files, into: folder); return true } isTargeted: { over = $0 ? folder : nil }
            }
            Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(.vertical, 8).padding(.horizontal, 12)
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(side.files, id: \.self) { file in
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().frame(width: 24, height: 24)
                            Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12).frame(height: 34).contentShape(Rectangle())
                        .onTapGesture { NSWorkspace.shared.open(file); side.close() }
                        .onDrag { NSItemProvider(object: file as NSURL) }
                        .contextMenu { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }; Button("Move to Trash") { NSWorkspace.shared.recycle([file]) { _, _ in DispatchQueue.main.async { side.look(side.folder) } } } }
                        .accessibilityAddTraits(.isButton)
                    }
                    if side.files.isEmpty { Text("Nothing here").foregroundStyle(quiet).padding(12) }
                }
            }
            if !side.said.isEmpty { Text(side.said).foregroundStyle(warm).padding(.horizontal, 12).lineLimit(2) }
        }
        .padding(EdgeInsets(top: 16, leading: 8, bottom: 14, trailing: 8)).frame(width: 300).frame(maxHeight: .infinity)
        .background(Frost().overlay(Color(nsColor: NSColor(hex: "#04080f")).opacity(0.5)).clipShape(UnevenRoundedRectangle(bottomTrailingRadius: 22, topTrailingRadius: 22)))
        .offset(x: side.shown ? 0 : -320).frame(maxWidth: .infinity, alignment: .leading)
    }
}

import QuickLookThumbnailing
import RidgelineCore
import SwiftUI

/// Downloads one at a time: keep it, put it on the tent, or put it in the Trash. Nothing is ever deleted.
@MainActor final class Sweep: ObservableObject {
    enum Fate { case keep, tent, trash }
    struct File: Identifiable, Equatable { let id: URL, about: String, size: Int64 }
    private struct Done { let file: File, fate: Fate, bin: URL? }
    @Published fileprivate var files: [File] = []
    @Published fileprivate var at = 0
    @Published fileprivate var looking = true
    @Published fileprivate var freed: Int64 = 0
    @Published fileprivate var pictures: [URL: NSImage] = [:]
    @Published fileprivate var problem = ""
    @Published fileprivate var last: Fate = .keep
    @Published private var done: [Done] = []
    var hold: ([URL]) -> Void = { _ in }, drop: (URL) -> Void = { _ in }
    fileprivate var canUndo: Bool { !done.isEmpty }
    fileprivate var now: File? { files.indices.contains(at) ? files[at] : nil }

    func begin() {
        (files, at, done, freed, looking, problem) = ([], 0, [], 0, true, "")
        Task {
            files = await Task.detached { Self.find() }.value
            looking = false
            draw()
        }
    }

    private nonisolated static func find() -> [File] {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0], keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .totalFileSizeKey, .fileSizeKey, .localizedTypeDescriptionKey, .contentAccessDateKey, .isDirectoryKey]
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? [], names = Set(all.map(\.lastPathComponent))
        let apps = Set(["/Applications", NSHomeDirectory() + "/Applications"].flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }.map { $0.replacingOccurrences(of: ".app", with: "").lowercased() })
        return all.filter { !["download", "crdownload", "part"].contains($0.pathExtension) }.compactMap { url -> (File, Date)? in
            guard let has = try? url.resourceValues(forKeys: keys) else { return nil }
            let folder = has.isDirectory == true && !url.pathExtension.isEmpty == false, size = Int64(has.totalFileSize ?? has.fileSize ?? 0), added = has.addedToDirectoryDate ?? .distantPast
            var words = [has.localizedTypeDescription ?? "File"]
            if !folder, size > 0 { words.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
            if added > .distantPast { words.append("from \(added.formatted(.relative(presentation: .named)))") }
            let base = url.deletingPathExtension().lastPathComponent
            if url.pathExtension.lowercased() == "dmg", apps.contains(where: { $0.count > 2 && base.lowercased().hasPrefix($0) }) { words.append("already installed") }
            if url.pathExtension.lowercased() == "zip", names.contains(base) { words.append("already unpacked") }
            return (File(id: url, about: words.joined(separator: ", "), size: size), added)
        }.sorted { $0.1 < $1.1 }.map(\.0) // the oldest first
    }

    private func draw() {
        for file in files.dropFirst(at).prefix(3) where pictures[file.id] == nil {
            let ask = QLThumbnailGenerator.Request(fileAt: file.id, size: CGSize(width: 640, height: 420), scale: 2, representationTypes: .all)
            Task { if let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: ask) { pictures[file.id] = made.nsImage } }
        }
    }

    fileprivate func put(_ fate: Fate) {
        guard let file = now else { return }
        var bin: NSURL?
        problem = ""
        switch fate {
        case .keep: break
        case .tent: hold([file.id])
        case .trash:
            do { try FileManager.default.trashItem(at: file.id, resultingItemURL: &bin); freed += file.size } catch { problem = error.localizedDescription; return }
        }
        done.append(Done(file: file, fate: fate, bin: bin as URL?))
        last = fate
        withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { at += 1 }
        draw()
    }
    fileprivate func undo() {
        guard let back = done.last else { return }
        problem = ""
        if back.fate == .tent { drop(back.file.id) }
        if back.fate == .trash {
            guard let bin = back.bin else { return }
            do { try FileManager.default.moveItem(at: bin, to: back.file.id); freed -= back.file.size } catch { problem = error.localizedDescription; return }
        }
        done.removeLast()
        last = back.fate
        withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { at -= 1 }
    }
    func key(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 123: put(.keep); case 126: put(.tent); case 124: put(.trash); case 125: undo()
        case 6 where event.modifierFlags.contains(.command): undo()
        default: return false
        }
        return true
    }
}

struct SweepView: View {
    @ObservedObject var sweep: Sweep
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let now = sweep.now {
                    ForEach(sweep.files.dropFirst(sweep.at).prefix(3).reversed()) { file in
                        let back = CGFloat((sweep.files.firstIndex(of: file) ?? 0) - sweep.at)
                        card(file).scaleEffect(1 - back * 0.09).offset(y: -back * 28).opacity(1 - back * 0.42).zIndex(-Double(back))
                            .transition(.asymmetric(insertion: file == now ? gone : .opacity, removal: gone))
                    }
                } else if !sweep.looking {
                    VStack(spacing: 12) {
                        Text(sweep.files.isEmpty ? "Downloads is empty" : "Downloads is clear").font(.system(size: 44, weight: .light))
                        Text(sweep.freed > 0 ? "\(size) in the Trash until you empty it" : "You kept everything").font(.system(size: 17)).foregroundStyle(quiet).opacity(sweep.files.isEmpty ? 0 : 1)
                    }
                    .transition(.opacity)
                }
            }
            .frame(width: 800, height: 440)
            VStack(spacing: 5) {
                Text(sweep.now?.id.lastPathComponent ?? " ").font(.system(size: 24, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(sweep.problem.isEmpty ? sweep.now?.about ?? " " : sweep.problem).font(.system(size: 15)).foregroundStyle(quiet).lineLimit(1)
            }
            .frame(width: 720).padding(.top, 34)
            HStack(spacing: 10) { key("←", "Keep", .keep); key("↑", "Put on the tent", .tent); key("→", "Trash", .trash) }.padding(.top, 34).opacity(sweep.now == nil ? 0 : 1).disabled(sweep.now == nil)
            HStack(spacing: 20) {
                Text(sweep.now == nil ? " " : "\(sweep.files.count - sweep.at) left").foregroundStyle(quiet).monospacedDigit()
                if sweep.canUndo { Button("Undo  ↓") { sweep.undo() }.foregroundStyle(warm) }
            }
            .frame(height: 44).padding(.top, 12)
        }
        .accessibilityElement(children: .contain)
    }
    private var size: String { ByteCountFormatter.string(fromByteCount: sweep.freed, countStyle: .file) }
    private var gone: AnyTransition {
        switch sweep.last {
        case .keep: .offset(x: -760, y: 30).combined(with: .opacity)
        case .tent: .offset(y: -420).combined(with: .scale(scale: 0.2)).combined(with: .opacity)
        case .trash: .offset(x: 760, y: 90).combined(with: .opacity)
        }
    }
    private func card(_ file: Sweep.File) -> some View {
        Group {
            if let picture = sweep.pictures[file.id] { Image(nsImage: picture).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 6)) } else { Image(nsImage: NSWorkspace.shared.icon(forFile: file.id.path)).resizable().scaledToFit().frame(width: 220, height: 220) }
        }
        .frame(maxWidth: 640, maxHeight: 420).shadow(color: .black.opacity(0.5), radius: 26, y: 18).accessibilityHidden(true)
    }
    private func key(_ sign: String, _ name: String, _ fate: Sweep.Fate) -> some View {
        Button { sweep.put(fate) } label: { HStack(spacing: 12) { Text(sign).foregroundStyle(warm); Text(name).fontWeight(.medium) }.font(.system(size: 17)).padding(.horizontal, 26).frame(minWidth: 150, minHeight: 58).background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule()) }
    }
}

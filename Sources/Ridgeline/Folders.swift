import AppKit
import RidgelineCore

/// Dark folders with a lamp inside, lit while something new is in there.
@MainActor enum Folders {
    private static let saved = "lampFolders"
    private static var last = Date.distantPast
    private static let lit = draw(true), unlit = draw(false)

    static func picture(lit on: Bool) -> NSImage { on ? lit : unlit }

    /// Something was added in the last day.
    nonisolated static func isNew(_ folder: URL) -> Bool {
        let inside = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.addedToDirectoryDateKey], options: .skipsHiddenFiles)) ?? []
        return inside.contains { $0.lastPathComponent != "Icon\r" && ((try? $0.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate ?? .distantPast) > Date().addingTimeInterval(-86400) }
    }

    /// Only folders on the desktop that don't already have a picture of their own. Turning this off gives them back their blue ones.
    static func match() {
        var ours = Prefs.store.dictionary(forKey: saved) as? [String: Bool] ?? [:]
        guard Prefs.on("lamps") else {
            for path in ours.keys where FileManager.default.fileExists(atPath: path) { NSWorkspace.shared.setIcon(nil, forFile: path) }
            if !ours.isEmpty { Prefs.store.removeObject(forKey: saved) }
            return
        }
        guard Date().timeIntervalSince(last) > 30 else { return }
        last = Date()
        let known = ours
        Task {
            let found = await Task.detached { () -> [String: Bool] in
                let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
                let all = (try? FileManager.default.contentsOfDirectory(at: desktop, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .customIconKey], options: .skipsHiddenFiles)) ?? []
                return all.reduce(into: [:]) { result, url in
                    guard let about = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]), about.isDirectory == true, about.isPackage != true,
                          known[url.path] != nil || !FileManager.default.fileExists(atPath: url.appendingPathComponent("Icon\r").path) else { return }
                    result[url.path] = isNew(url)
                }
            }.value
            guard Prefs.on("lamps") else { return }
            for (path, on) in found where known[path] != on { if NSWorkspace.shared.setIcon(picture(lit: on), forFile: path) { ours[path] = on } }
            ours = ours.filter { found[$0.key] != nil }
            if ours != known { Prefs.store.set(ours, forKey: saved) }
        }
    }

    private static func draw(_ lit: Bool) -> NSImage {
        NSImage(size: NSSize(width: 512, height: 512), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            func shape(_ rect: CGRect, _ round: CGFloat) -> CGPath { CGPath(roundedRect: rect, cornerWidth: round, cornerHeight: round, transform: nil) }
            func fill(_ path: CGPath, _ top: String, _ bottom: String) {
                context.saveGState()
                context.addPath(path)
                context.clip()
                let box = path.boundingBox
                if let blend = CGGradient(colorsSpace: nil, colors: [cgColor(top), cgColor(bottom)] as CFArray, locations: nil) { context.drawLinearGradient(blend, start: CGPoint(x: 0, y: box.minY), end: CGPoint(x: 0, y: box.maxY), options: []) }
                context.restoreGState()
            }
            let back = CGMutablePath()
            back.addPath(shape(CGRect(x: 40, y: 92, width: 200, height: 120), 28))
            back.addPath(shape(CGRect(x: 40, y: 128, width: 432, height: 300), 30))
            fill(back, "#1c2a3f", "#0d1522")
            // The light comes out between the back and the front.
            if lit {
                context.saveGState()
                context.setShadow(offset: .zero, blur: 46, color: cgColor("#ffb765", 0.95))
                context.addPath(shape(CGRect(x: 62, y: 166, width: 388, height: 40), 14))
                context.setFillColor(cgColor("#ffd9a0"))
                context.fillPath()
                context.restoreGState()
                fill(shape(CGRect(x: 62, y: 166, width: 388, height: 40), 14), "#fff0d2", "#ffbe70")
            }
            context.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: cgColor("#000000", 0.45))
            context.addPath(shape(CGRect(x: 32, y: 190, width: 448, height: 250), 32))
            context.setFillColor(cgColor("#1a2739"))
            context.fillPath()
            context.setShadow(offset: .zero, blur: 0, color: nil)
            fill(shape(CGRect(x: 32, y: 190, width: 448, height: 250), 32), "#2b3d57", "#121c2c")
            context.addPath(shape(CGRect(x: 34, y: 192, width: 444, height: 246), 30))
            context.setStrokeColor(cgColor(lit ? "#ffcf92" : "#8fa6c4", lit ? 0.55 : 0.28))
            context.setLineWidth(3)
            context.strokePath()
            return true
        }
    }
}

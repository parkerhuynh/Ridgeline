import AppKit
// watch start app words…: how long after launching each kind of window shows up. watch finder folder: how long Apple's Finder window can be seen.
let a = CommandLine.arguments, began = Date()
func ms() -> Int { Int(Date().timeIntervalSince(began) * 1000) }
func windows(_ owner: (Int32, String) -> Bool) -> [(id: Int, layer: Int, area: CGRect, alpha: Double)] {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
        guard owner(w["kCGWindowOwnerPID"] as! Int32, w["kCGWindowOwnerName"] as? String ?? ""), let b = w["kCGWindowBounds"] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
        return (w["kCGWindowNumber"] as! Int, w["kCGWindowLayer"] as! Int, r, w["kCGWindowAlpha"] as? Double ?? 1) } }
if a[1] == "start" {
    let p = Process(); p.executableURL = URL(fileURLWithPath: a[2]); p.arguments = Array(a[3...]); p.standardError = FileHandle.nullDevice; try! p.run()
    var seen = Set<Int>()
    while ms() < 8000 { for w in windows({ id, _ in id == p.processIdentifier }) where seen.insert(w.id).inserted { print("window after \(ms()) ms: layer \(w.layer) \(Int(w.area.width))x\(Int(w.area.height))") }; usleep(4000) }
    print("still running \(p.isRunning)"); p.terminate()
} else {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = [a[2]]; if a[1] == "finder" { try! p.run() }
    var first: Int?, last = 0, count = 0, mine: Int?
    let before = Set(windows { _, n in n == "Ridgeline" }.filter { $0.layer == 0 }.map(\.id))
    while ms() < 6000 {
        if windows({ _, n in n == "Finder" }).contains(where: { $0.layer == 0 && $0.alpha > 0.05 && $0.area.width > 90 }) { first = first ?? ms(); last = ms(); count += 1 }
        if mine == nil, windows({ _, n in n == "Ridgeline" }).contains(where: { $0.layer == 0 && !before.contains($0.id) }) { mine = ms() }
        usleep(4000)
    }
    print("finder window seen from \(first ?? -1) to \(last) ms in \(count) looks, ridgeline's at \(mine ?? -1) ms")
}

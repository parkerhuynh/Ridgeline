import Foundation

/// The folders that Dropbox, Google Drive and the rest keep on this Mac. Two accounts with one service say which is which.
public func cloudFolders(in home: URL) -> [(name: String, place: URL)] {
    var found: [(service: String, account: String, place: URL)] = []
    func add(_ service: String, _ account: String, _ folder: URL) {
        let real = folder.resolvingSymlinksInPath()
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: real.path, isDirectory: &isFolder), isFolder.boolValue, !found.contains(where: { $0.place.path == real.path }) else { return }
        found.append((service, account, real))
    }
    // Dropbox writes down where its folders are, because people can put them anywhere.
    let told = (try? Data(contentsOf: home.appendingPathComponent(".dropbox/info.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    for account in told.keys.sorted(by: >) { if let path = (told[account] as? [String: Any])?["path"] as? String { add("Dropbox", account.capitalized, URL(fileURLWithPath: path)) } }
    // macOS keeps everyone else's here, as Service-Account.
    let shared = home.appendingPathComponent("Library/CloudStorage"), names = ["GoogleDrive": "Google Drive", "ProtonDrive": "Proton Drive"]
    for folder in ((try? FileManager.default.contentsOfDirectory(atPath: shared.path)) ?? []).sorted() where !folder.hasPrefix(".") && !folder.hasPrefix("iCloud") {
        let parts = folder.split(separator: "-", maxSplits: 1).map(String.init)
        add(names[parts[0]] ?? parts[0], parts.count > 1 ? parts[1] : "", shared.appendingPathComponent(folder))
    }
    for own in ["Dropbox", "MEGA", "Creative Cloud Files"] { add(own, "", home.appendingPathComponent(own)) } // these sit beside Documents
    return found.map { one in (one.account.isEmpty || found.filter { $0.service == one.service }.count < 2 ? one.service : "\(one.service) (\(one.account))", one.place) }
}

/// Whether Spotlight found one of your own files, not one that an app keeps for itself.
public func isYours(_ path: String) -> Bool {
    if path.contains("/.") { return false }
    return !path.contains("/Library/") || path.contains("/Library/CloudStorage/") || path.contains("/Library/Mobile Documents/com~apple~CloudDocs/")
}

/// Leaves out files whose folder is there too, since they go wherever it goes.
public func outermost(_ files: [URL]) -> [URL] { files.filter { file in !files.contains { $0.path != file.path && file.path.hasPrefix($0.path + "/") } } }

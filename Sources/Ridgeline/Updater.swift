import AppKit
import CryptoKit
import RidgelineCore
import Security

/// Finds new versions on GitHub, checks them, and swaps them in when Ridgeline quits.
@MainActor final class Updater: NSObject, ObservableObject {
    nonisolated static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    private static let folder = Pictures.ownPhoto.deletingLastPathComponent().appendingPathComponent("update")
    @Published private(set) var ready: String?
    @Published private(set) var news = ""
    @Published private(set) var busy = false
    var reopens = false
    private var staged: URL?

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String, url: String, digest: String? }
        let tag_name: String, assets: [Asset]
    }
    private struct Problem: LocalizedError { let errorDescription: String? }

    func check() async {
        guard !busy, ready == nil else { return }
        busy = true
        defer { busy = false }
        do {
            var address = "https://api.github.com/repos/parkerhuynh/Ridgeline/releases/latest"
            if let at = CommandLine.arguments.firstIndex(of: "--updates"), CommandLine.arguments.contains("--test") { address = CommandLine.arguments[at + 1] }
            let release = try JSONDecoder().decode(Release.self, from: await get(address, "application/vnd.github+json"))
            let version = release.tag_name.replacingOccurrences(of: "v", with: "")
            guard isNewer(version, than: Self.current) else { news = "You have the newest version."; return }
            guard let asset = release.assets.first(where: { $0.name == "Ridgeline.zip" }), let digest = asset.digest else { throw Problem(errorDescription: "Version \(version) has no download yet.") }
            news = "Downloading \(version)…"
            let zip = try await get(asset.url, "application/octet-stream")
            staged = try await Task.detached { try Self.unpack(zip, digest: digest, version: version) }.value
            ready = version
            news = "Version \(version) is ready. It goes in when you quit."
        } catch { news = error.localizedDescription }
    }

    private func get(_ address: String, _ accept: String) async throws -> Data {
        guard let url = URL(string: address) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if url.host == "api.github.com", let token = Token.read() { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request, delegate: self)
        switch (response as? HTTPURLResponse)?.statusCode ?? 200 {
        case 200: return data
        case 401, 404: throw Problem(errorDescription: "GitHub won't show Ridgeline's versions. While its repo is private, a token is needed below.")
        case let code: throw Problem(errorDescription: "GitHub answered with an error (\(code)). It will try again later.")
        }
    }

    /// Only an exact copy of what GitHub lists, which really is the newer Ridgeline, gets through.
    private nonisolated static func unpack(_ zip: Data, digest: String, version: String) throws -> URL {
        guard digest == "sha256:" + SHA256.hash(data: zip).map({ String(format: "%02x", $0) }).joined() else { throw Problem(errorDescription: "The download was damaged. It will try again later.") }
        let files = FileManager.default, file = folder.appendingPathComponent("Ridgeline.zip"), app = folder.appendingPathComponent("Ridgeline.app")
        try? files.removeItem(at: folder)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try zip.write(to: file)
        try run("/usr/bin/ditto", "-x", "-k", file.path, folder.path)
        try run("/usr/bin/codesign", "--verify", "--deep", "--strict", app.path)
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version else { throw Problem(errorDescription: "The download wasn't Ridgeline \(version).") }
        return app
    }

    private nonisolated static func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw Problem(errorDescription: "The download could not be opened.") }
    }

    /// Called as the app quits. If the swap fails, the version that is there stays.
    func install() {
        let here = Bundle.main.bundleURL
        if let staged {
            do { _ = try FileManager.default.replaceItemAt(here, withItemAt: staged) } catch { NSLog("The update could not be installed: \(error.localizedDescription)") }
        }
        guard reopens else { return }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/bin/sh")
        open.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", here.path]
        try? open.run()
    }

    func saved(_ worked: Bool) {
        news = worked ? "" : "The token could not be saved to your Keychain."
        if worked { Task { await check() } }
    }
}

extension Updater: URLSessionTaskDelegate {
    /// GitHub sends downloads to another address, which must not see the token.
    nonisolated func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? {
        var request = newRequest
        if request.url?.host != "api.github.com" { request.setValue(nil, forHTTPHeaderField: "Authorization") }
        return request
    }
}

/// The GitHub token lives in the Keychain, never in a file.
enum Token {
    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "Ridgeline GitHub"]

    static func read() -> String? {
        var result: CFTypeRef?
        guard SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// An empty token removes the saved one.
    static func save(_ token: String) -> Bool {
        SecItemDelete(item as CFDictionary)
        return token.isEmpty || SecItemAdd(item.merging([kSecValueData: Data(token.utf8)]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}

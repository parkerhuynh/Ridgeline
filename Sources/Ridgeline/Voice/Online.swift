import Foundation
import Security
import VantageCore

/// A bigger model at OpenRouter, used only once the user has saved a key of their own.
final class Online: ObservableObject {
    static let shared = Online()
    private static let address = "https://openrouter.ai/api/v1/"
    /// The last thing that went right or wrong, for the settings.
    @Published private(set) var status: String?
    @Published private(set) var hasKey = false
    /// The user's switch. Off, nothing is sent and the key stays saved.
    @Published var on = UserDefaults.standard.object(forKey: "online") as? Bool ?? true { didSet { UserDefaults.standard.set(on, forKey: "online") } }
    /// What is in the settings' key box. Here because the command line tools cannot build @State.
    @Published var typed = ""
    /// Read from the keychain when first needed, so opening Vantage does not wait for it.
    private lazy var key: String? = Self.stored()

    /// Whether there is a key. Main thread only, like everything here that is not awaited.
    func ready() -> Bool {
        if hasKey != (key != nil) { hasKey = key != nil }
        return hasKey
    }

    private static let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Ridgeline OpenRouter key"]
    private static func stored() -> String? {
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func remove() {
        SecItemDelete(Self.item as CFDictionary)
        (key, hasKey, status) = (nil, false, nil)
    }

    /// Keeps the key in the user's keychain if OpenRouter knows it.
    @MainActor func save() async {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        status = "Checking…"
        var request = URLRequest(url: URL(string: Self.address + "key")!, timeoutInterval: 10)
        request.setValue("Bearer " + typed, forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request) else { status = "Could not reach OpenRouter. Check your connection."; return }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { status = OnlineChat.problem(code); return }
        SecItemDelete(Self.item as CFDictionary)
        let new = Self.item.merging([kSecValueData as String: Data(typed.utf8)]) { $1 }
        guard SecItemAdd(new as CFDictionary, nil) == errSecSuccess else { status = "macOS did not let Ridgeline save the key."; return }
        (key, hasKey, self.typed) = (typed, true, "")
        status = OnlineChat.left(data).map { "The key works. \($0) free questions left today." } ?? "The key works."
    }

    private struct Failed: Error {}
    /// Everything written so far, again and again as the answer grows. Throws when there is no answer, or none has begun after 10 seconds.
    func answer(manner: String, talk: [(asked: String, answered: String)], question: String) -> AsyncThrowingStream<String, Error> {
        var request = URLRequest(url: URL(string: Self.address + "chat/completions")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("Bearer " + (key ?? ""), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = OnlineChat.body(manner: manner, talk: talk, question: question)
        return AsyncThrowingStream { out in
            let work = Task { @MainActor in
                var whole = ""
                let late = Task { @MainActor in
                    try await Task.sleep(for: .seconds(10))
                    if whole.isEmpty { self.status = "OpenRouter was too slow, so the model on this Mac answered."; out.finish(throwing: Failed()) }
                }
                defer { late.cancel() }
                do {
                    let (bytes, response) = try await URLSession(configuration: .ephemeral).bytes(for: request)
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard code == 200 else { self.status = OnlineChat.problem(code); throw Failed() }
                    for try await line in bytes.lines {
                        switch OnlineChat.piece(line) {
                        case .text(let more): whole += more; out.yield(whole)
                        case .failed: throw Failed()
                        case .nothing: break
                        }
                    }
                    guard !whole.isEmpty else { throw Failed() }
                    self.status = nil
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in work.cancel() }
        }
    }
}

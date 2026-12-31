import NetFS
import Network
import RidgelineCore
import SwiftUI

/// Network drives: the ones nearby, the ones you've used, or any address. macOS asks for the name and password itself and keeps them in your Keychain.
@MainActor final class Servers: ObservableObject {
    @Published private(set) var nearby: [String] = []
    @Published private(set) var busy = false
    @Published private(set) var trouble = ""
    @Published var typed = ""
    private var looking: [NWBrowser] = []
    static var used: [String] { Prefs.text("servers").split(separator: "\n").map(String.init) }

    func look() {
        guard looking.isEmpty else { return }
        looking = ["_smb._tcp", "_afpovertcp._tcp"].map { NWBrowser(for: .bonjour(type: $0, domain: nil), using: .tcp) }
        for one in looking {
            one.browseResultsChangedHandler = { [weak self] _, _ in MainActor.assumeIsolated { self?.found() } }
            one.start(queue: .main)
        }
    }
    func rest() { looking.forEach { $0.cancel() }; looking = [] }
    private func found() {
        nearby = Set(looking.flatMap { $0.browseResults.compactMap { if case .service(let name, _, _, _) = $0.endpoint { name } else { nil } } }).sorted()
    }

    func connect(_ words: String, done: @escaping (URL?) -> Void) {
        guard !busy else { return }
        guard let address = serverAddress(words) else { return trouble = "That isn't a server's address" }
        (busy, trouble) = (true, "")
        Task {
            let (place, problem) = await Task.detached { mount(address) }.value
            busy = false
            guard problem == nil else { return trouble = problem! }
            guard let place else { return } // you changed your mind
            var kept = URLComponents(url: address, resolvingAgainstBaseURL: false)
            kept?.password = nil // that belongs in your Keychain
            if let text = kept?.string { Prefs.store.set(([text] + Self.used.filter { $0 != text }).prefix(6).joined(separator: "\n"), forKey: "servers") }
            done(place)
        }
    }
}

/// A server macOS found nearby, written as an address.
private func local(_ name: String) -> String { "smb://" + (name.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? name) + "._smb._tcp.local" }

private func mount(_ address: URL) -> (URL?, String?) {
    var points: Unmanaged<CFArray>?
    let said = NetFSMountURLSync(address as CFURL, nil, nil, nil, nil, nil, &points)
    let place = (points?.takeRetainedValue() as? [String])?.first.map { URL(fileURLWithPath: $0) }
    switch said {
    case 0, EEXIST: return (place, place == nil ? "It's connected already" : nil)
    case ECANCELED, -128: return (nil, nil)
    default: return (nil, "\(address.host ?? "It") couldn't be reached\(said > 0 ? ": " + String(cString: strerror(said)).lowercased() : "")")
    }
}

struct ServersView: View {
    @StateObject private var servers = Servers()
    let open: (URL) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField("Address", text: $servers.typed, prompt: Text("smb://server")).textFieldStyle(.plain).labelsHidden().onSubmit { go(servers.typed) }
                    .padding(.horizontal, 12).frame(height: 30).background(Capsule().fill(.white.opacity(0.08)))
                if servers.busy { ProgressView().controlSize(.small) } else { Button("Connect") { go(servers.typed) }.disabled(servers.typed.isEmpty) }
            }
            if !servers.trouble.isEmpty { Text(servers.trouble).font(.system(size: 12)).foregroundStyle(warm).fixedSize(horizontal: false, vertical: true) }
            list("Nearby", servers.nearby.map { ($0, local($0)) })
            list("Used before", Servers.used.map { ($0, $0) })
        }
        .font(.system(size: 13)).padding(18).frame(width: 320)
        .onAppear { servers.look() }.onDisappear { servers.rest() }
    }
    @ViewBuilder private func list(_ title: String, _ all: [(name: String, address: String)]) -> some View {
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(quiet.opacity(0.7)).padding(.bottom, 4)
                ForEach(all, id: \.address) { one in
                    Button { go(one.address) } label: { Label(one.name, systemImage: "server.rack").lineLimit(1).frame(maxWidth: .infinity, minHeight: 26, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }
        }
    }
    private func go(_ address: String) { servers.connect(address) { if let place = $0 { open(place) } } }
}

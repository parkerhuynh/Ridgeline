import CoreWLAN
import RidgelineCore
import SwiftUI

// MARK: Scores

@MainActor final class Scores: ObservableObject {
    static let leagues: [(name: String, path: String)] = [("NBA", "basketball/nba"), ("NFL", "football/nfl"), ("MLB", "baseball/mlb"), ("NHL", "hockey/nhl"), ("WNBA", "basketball/wnba"), ("MLS", "soccer/usa.1"), ("Premier League", "soccer/eng.1"),
        ("Champions League", "soccer/uefa.champions"), ("College football", "football/college-football"), ("College basketball", "basketball/mens-college-basketball")]
    @Published private(set) var all: [(league: String, games: [Game])] = []
    @Published private(set) var problem = false
    private var looked = Date.distantPast, reading = false, chosen = ""

    static var picked: [String] { Prefs.text("scoreLeagues").split(separator: ",").map(String.init) }
    private static var teams: [String] { Prefs.text("scoreTeams").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    /// The game to show beside the camera: one that's being played.
    var live: Game? { all.lazy.flatMap(\.games).first { $0.state == .live } }

    /// Every half minute during a game, otherwise every quarter hour. Not at all while nothing shows them.
    func tick(shown: Bool) {
        let now = Prefs.text("scoreLeagues") + Prefs.text("scoreTeams")
        guard shown, !reading, chosen != now || Date().timeIntervalSince(looked) > (live != nil ? 30 : 900) else { return }
        (reading, looked, chosen) = (true, Date(), now)
        let picked = Self.leagues.filter { Self.picked.contains($0.name) }, teams = Self.teams
        Task {
            var next: [(String, [Game])] = [], failed = false
            for league in picked {
                guard let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/\(league.path)/scoreboard"), let (data, answer) = try? await URLSession.shared.data(from: url), (answer as? HTTPURLResponse)?.statusCode == 200 else { failed = true; continue }
                let found = games(data).filter { $0.has(teams) }.sorted { ($0.state == .live ? 0 : $0.state == .later ? 1 : 2, $0.date) < ($1.state == .live ? 0 : $1.state == .later ? 1 : 2, $1.date) }
                if !found.isEmpty { next.append((league.name, found)) }
            }
            (all, problem, reading) = (failed && next.isEmpty ? all : next, failed, false)
        }
    }
}

struct ScoresPanel: View {
    @ObservedObject var scores: Scores
    let tint: Color
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if scores.all.isEmpty { Text(scores.problem ? "The scores couldn't be reached" : Scores.picked.isEmpty ? "Pick your leagues and teams in Settings > Notch" : "No games for your teams right now").foregroundStyle(quiet) }
                ForEach(scores.all, id: \.league) { league in
                    Text(league.league).font(.system(size: 15, weight: .semibold))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 34), GridItem(.flexible())], spacing: 16) {
                        ForEach(league.games.prefix(12)) { game in
                            VStack(spacing: 4) {
                                ForEach([game.away, game.home], id: \.name) { side in
                                    HStack { Text(side.name).lineLimit(1); Spacer(minLength: 6); if game.state != .later { Text(side.points).monospacedDigit().fontWeight(.semibold) } }
                                }
                                HStack { if game.state == .live { Circle().fill(tint).frame(width: 6, height: 6) }; Text(game.state == .later ? game.date.formatted(.dateTime.weekday(.abbreviated).hour().minute()) : game.note).foregroundStyle(game.state == .live ? tint : quiet).lineLimit(1); Spacer() }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { scores.tick(shown: true) }
    }
}

// MARK: Wi-Fi doctor

@MainActor final class WifiDoctor: ObservableObject {
    @Published private(set) var found: Checkup?
    @Published private(set) var looking = false
    @Published private(set) var speed = ""
    @Published private(set) var racing = false

    func look() {
        guard !looking else { return }
        looking = true
        Task { found = await Task.detached { Self.check() }.value; looking = false }
    }

    private nonisolated static func check() -> Checkup {
        guard let wifi = CWWiFiClient.shared().interface(), wifi.powerOn(), wifi.rssiValue() != 0 else { return Checkup() }
        var all = Checkup(signal: wifi.rssiValue())
        func text(_ tool: String, _ words: [String]) -> String { String(decoding: ask(tool, words), as: UTF8.self) }
        let router = text("/sbin/route", ["-n", "get", "default"]).split(separator: "\n").first { $0.contains("gateway:") }?.split(separator: " ").last.map(String.init)
        // Side by side, so the whole look takes a few seconds.
        let group = DispatchGroup(), line = DispatchQueue(label: "wifi doctor", attributes: .concurrent), lock = NSLock()
        func also(_ work: @escaping () -> (inout Checkup) -> Void) { line.async(group: group) { let change = work(); lock.lock(); change(&all); lock.unlock() } }
        if let router { also { let said = pinged(text("/sbin/ping", ["-c", "8", "-i", "0.2", "-t", "4", router])); return { $0.router = said.time; $0.lost = said.lost } } }
        also { let said = pinged(text("/sbin/ping", ["-c", "4", "-i", "0.2", "-t", "4", "1.1.1.1"])); return { $0.internet = said.time } }
        also {
            // Apple's own page for this says Success. Anything else is a network's sign in page.
            let said = text("/usr/bin/curl", ["-s", "--max-time", "6", "-w", "\n%{time_namelookup} %{http_code}", "http://captive.apple.com/hotspot-detect.html"]), last = said.split(separator: "\n").last?.split(separator: " ") ?? [], code = last.last.map(String.init) ?? "000"
            return { if code != "000" { $0.names = last.first.flatMap { Double($0) }.map { $0 * 1000 }; $0.signIn = !said.contains("Success") } }
        }
        group.wait()
        if all.router == nil, all.internet != nil { all.router = 1; all.lost = 0 } // some routers don't answer pings
        if all.internet == nil, all.names != nil, !all.signIn { all.internet = 1 } // and some networks block them
        return all
    }

    /// Apple's own test. It moves a few hundred megabytes, so only when you ask.
    func race() {
        racing = true
        speed = ""
        Task {
            let data = await Task.detached { ask("/usr/bin/networkQuality", ["-c"]) }.value
            let about = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            func shown(_ key: String) -> String? { (about[key] as? NSNumber).map { "\(Int(($0.doubleValue / 1_000_000).rounded()))" } }
            speed = shown("dl_throughput").map { "\($0) Mbps down, \(shown("ul_throughput") ?? "?") up" } ?? "The speed couldn't be measured"
            racing = false
        }
    }

    func restart() {
        looking = true
        Switches.setWifi(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Switches.setWifi(true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self] in self?.looking = false; self?.look() } // it needs a moment to join again
    }
}

struct WifiPanel: View {
    @ObservedObject var doctor: WifiDoctor
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(doctor.looking ? "Looking at each step…" : doctor.found?.verdict.words ?? "").font(.system(size: 17, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 0) {
                step("wifi", "Signal", doctor.found?.signal.map { $0 > -60 ? "Strong" : $0 > -75 ? "Fair" : "Weak" })
                step("wifi.router", "Router", doctor.found?.router.map { "\(Int($0.rounded())) ms" })
                step("globe", "Internet", doctor.found?.internet.map { "\(Int($0.rounded())) ms" })
                step("character.magnify", "Names", doctor.found?.names.map { _ in "Found" })
            }
            .opacity(doctor.looking ? 0.45 : 1)
            HStack(spacing: 10) {
                switch doctor.found?.verdict.fix ?? .none {
                case .turnOn: Button("Turn On Wi-Fi") { doctor.restart() }.buttonStyle(Pill(fill: tint, ink: ink))
                case .restart: Button("Turn Off and On") { doctor.restart() }.buttonStyle(Pill(fill: tint, ink: ink))
                case .signIn: Button("Sign In") { NSWorkspace.shared.open(URL(string: "http://captive.apple.com")!) }.buttonStyle(Pill(fill: tint, ink: ink))
                default: EmptyView()
                }
                Button("Look Again") { doctor.look() }.buttonStyle(Pill()).disabled(doctor.looking)
                Button(doctor.racing ? "Measuring…" : "Test Speed") { doctor.race() }.buttonStyle(Pill()).disabled(doctor.racing)
                Text(doctor.speed).foregroundStyle(quiet).monospacedDigit()
            }
        }
        .onAppear { doctor.look() }
    }
    private func step(_ icon: String, _ name: String, _ said: String?) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(said == nil ? quiet : tint).frame(height: 22)
            Text(name).fontWeight(.medium)
            Text(said ?? (doctor.found == nil ? "" : "No answer")).foregroundStyle(quiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Traffic

/// How fast things come in and go out, over every connection.
@MainActor enum Traffic {
    private static var last: (in: UInt64, out: UInt64, at: Date)?, shown = (in: 0.0, out: 0.0)
    static var now: (in: Double, out: Double) {
        if let last, Date().timeIntervalSince(last.at) < 0.9 { return shown }
        var first: UnsafeMutablePointer<ifaddrs>?, total: (UInt64, UInt64) = (0, 0)
        guard getifaddrs(&first) == 0 else { return shown }
        defer { freeifaddrs(first) }
        var one = first
        while let now = one {
            if now.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), String(cString: now.pointee.ifa_name).hasPrefix("en"), let data = now.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) { total.0 += UInt64(data.pointee.ifi_ibytes); total.1 += UInt64(data.pointee.ifi_obytes) }
            one = now.pointee.ifa_next
        }
        if let last { let gap = Date().timeIntervalSince(last.at); shown = (total.0 >= last.in ? Double(total.0 - last.in) / gap : 0, total.1 >= last.out ? Double(total.1 - last.out) / gap : 0) } // the counters start over now and then
        last = (total.0, total.1, Date())
        return shown
    }
    static func words(_ bytes: Double) -> String { bytes < 1000 ? "0 KB" : bytes < 1_000_000 ? "\(Int(bytes / 1000)) KB" : (bytes / 1_000_000).formatted(.number.precision(.fractionLength(bytes < 10_000_000 ? 1 : 0))) + " MB" }
}

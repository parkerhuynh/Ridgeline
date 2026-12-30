import AppKit
import EventKit
import JavaScriptCore
import RidgelineCore

struct Weather: Equatable {
    var code = 0, sunrise = Date(), sunset = Date()
    var lows: [Double] = [], highs: [Double] = [] // feels like, today and tomorrow, in Fahrenheit
}

struct Outfit: Equatable {
    struct Piece: Equatable, Decodable { let name: String, photo: String }
    var pieces: [Piece], key: String, tomorrow: Bool
}

/// What the widgets show. Podium's and Closet's files are only read, never changed.
@MainActor final class Model: ObservableObject {
    @Published var podium: Podium?
    @Published var outfit: Outfit?
    @Published var closetNeeds: [String] = [] // such as ["shoes"], when an outfit can't be made
    @Published var weather: Weather?
    @Published var events: [RidgeLine.Mark] = []
    struct Item: Equatable { let title: String, date: Date; var link: URL?, place: String? }
    @Published private(set) var today: [Item] = [] // everything with a time, even outside the ridge's hours
    var coming: [Item] { today.filter { $0.date > Date() } }
    @Published var celsius = false
    private let calendar = EKEventStore()
    private var podiumSaved: Date?, askedCalendar = false, skipped: Set<String> = []

    nonisolated static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private nonisolated static let podiumFile = support.appendingPathComponent("Podium/app/data/state.json")
    private nonisolated static let closetFile = support.appendingPathComponent("Closet/closet/closet.json")
    nonisolated static let closetPhotos = support.appendingPathComponent("Closet/closet/photos")

    /// Cheap enough to call every second or two: the file is only read after Podium saves it.
    func readPodium(always: Bool = false) {
        let saved = (try? FileManager.default.attributesOfItem(atPath: Self.podiumFile.path))?[.modificationDate] as? Date
        guard always || saved != podiumSaved else { return }
        podiumSaved = saved
        guard saved != nil else { return podium = nil }
        Task {
            let next = await Task.detached { (try? Data(contentsOf: Self.podiumFile)).flatMap { Podium(json: $0) } }.value
            if let next, next != podium { podium = next; gatherDay() } // a half-written file keeps the last good answer
        }
    }

    // MARK: Closet

    private struct ClosetFile: Decodable {
        struct Settings: Decodable { let city: City?, units: String? }
        let settings: Settings?
    }
    struct City: Decodable { let lat: Double, lon: Double }

    func readCloset() async {
        let evening = Calendar.current.component(.hour, from: Date()) >= 18
        let feels = weather.flatMap { w in w.lows.indices.contains(evening ? 1 : 0) ? (w.lows[evening ? 1 : 0] + w.highs[evening ? 1 : 0]) / 2 : nil }
        let skip = skipped
        let found: (Outfit?, [String], Bool) = await Task.detached {
            guard let closet = try? String(contentsOf: Self.closetFile, encoding: .utf8),
                  let script = try? String(contentsOf: Pictures.folder.appendingPathComponent("stylist.js"), encoding: .utf8),
                  let js = JSContext() else { return (nil, [], false) }
            js.evaluateScript(script)
            let skipText = (try? JSONEncoder().encode(Array(skip))).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
            let answer = js.objectForKeyedSubscript("pick")?.call(withArguments: [closet, "Casual", feels.map { $0 as Any } ?? NSNull(), skipText])?.toString() ?? ""
            struct Pick: Decodable { let key: String?, pieces: [Outfit.Piece]?, missing: [String]? }
            let celsius = (try? JSONDecoder().decode(ClosetFile.self, from: Data(closet.utf8)))?.settings?.units == "C"
            guard let pick = try? JSONDecoder().decode(Pick.self, from: Data(answer.utf8)) else { return (nil, [], celsius) }
            guard let key = pick.key, let pieces = pick.pieces else { return (nil, pick.missing ?? [], celsius) }
            return (Outfit(pieces: pieces, key: key, tomorrow: evening), [], celsius)
        }.value
        (outfit, closetNeeds, celsius) = found
        if outfit == nil, !skipped.isEmpty { skipped = []; await readCloset() } // seen them all, so start over
    }

    func anotherOutfit() {
        if let outfit { skipped.insert(outfit.key) }
        Task { await readCloset() }
    }

    // MARK: Weather

    /// Uses the city typed in Settings, or else the one Closet already knows.
    func readWeather() async {
        guard let city = await place() else { return weather = nil }
        struct Answer: Decodable {
            struct Current: Decodable { let weather_code: Int }
            struct Daily: Decodable { let sunrise: [Double], sunset: [Double], apparent_temperature_min: [Double?], apparent_temperature_max: [Double?] }
            let current: Current, daily: Daily
        }
        let query = "latitude=\(city.lat)&longitude=\(city.lon)&current=weather_code&daily=sunrise,sunset,apparent_temperature_min,apparent_temperature_max"
            + "&temperature_unit=fahrenheit&timeformat=unixtime&timezone=auto&forecast_days=2"
        guard let answer: Answer = await get("https://api.open-meteo.com/v1/forecast?\(query)"),
              let rise = answer.daily.sunrise.first, let set = answer.daily.sunset.first else { return }
        weather = Weather(code: answer.current.weather_code, sunrise: Date(timeIntervalSince1970: rise), sunset: Date(timeIntervalSince1970: set),
                          lows: answer.daily.apparent_temperature_min.compactMap { $0 }, highs: answer.daily.apparent_temperature_max.compactMap { $0 })
    }

    private func place() async -> City? {
        let typed = Prefs.text("city").trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else {
            return (try? Data(contentsOf: Self.closetFile)).flatMap { try? JSONDecoder().decode(ClosetFile.self, from: $0) }?.settings?.city
        }
        struct Found: Decodable { struct Place: Decodable { let latitude: Double, longitude: Double }; let results: [Place]? }
        var url = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        url.queryItems = [URLQueryItem(name: "count", value: "1"), URLQueryItem(name: "name", value: typed)]
        let found: Found? = await get(url.string!)
        return found?.results?.first.map { City(lat: $0.latitude, lon: $0.longitude) }
    }

    private func get<T: Decodable>(_ address: String) async -> T? {
        guard let url = URL(string: address), let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: Day

    /// Today's events and timed Podium tasks, with room for each label.
    func readDay(asking: Bool) async {
        guard Prefs.on("ridgeEvents") else { (events, today) = ([], []); return }
        gatherDay() // Podium's tasks don't wait for the calendar's permission
        if asking, !askedCalendar {
            askedCalendar = true
            _ = try? await calendar.requestFullAccessToEvents()
            gatherDay()
        }
    }

    private func item(_ event: EKEvent) -> Item {
        let place = event.structuredLocation?.title ?? event.location
        return Item(title: event.title ?? "", date: event.startDate, link: callLink([event.url?.absoluteString, place, event.notes].compactMap { $0 }.joined(separator: " ")), place: place)
    }

    /// The next two months, for searching.
    func later() -> [Item] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return today }
        return calendar.events(matching: calendar.predicateForEvents(withStart: Date(), end: Date().addingTimeInterval(60 * 86400), calendars: nil)).map(item)
    }

    /// Days of a month with something on them.
    func days(in month: Date) -> Set<Int> {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, let all = Calendar.current.dateInterval(of: .month, for: month) else { return [] }
        return Set(calendar.events(matching: calendar.predicateForEvents(withStart: all.start, end: all.end, calendars: nil)).filter { $0.startDate >= all.start }.map { Calendar.current.component(.day, from: $0.startDate) })
    }

    private func gatherDay() {
        guard Prefs.on("ridgeEvents") else { return }
        var found = (podium?.timed ?? []).map { Item(title: $0.title, date: $0.date) }
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            let today = Calendar.current.startOfDay(for: Date()), end = Calendar.current.date(byAdding: .day, value: 1, to: today)!
            for event in calendar.events(matching: calendar.predicateForEvents(withStart: today, end: end, calendars: nil))
            where !event.isAllDay && event.startDate >= today && !found.contains(where: { $0.title == event.title }) { // Podium puts its tasks on the calendar too
                found.append(item(event))
            }
        }
        let all = found.sorted { $0.date < $1.date }
        if all != today { today = all }
        var marks: [RidgeLine.Mark] = []
        for item in found.sorted(by: { $0.date < $1.date }) {
            guard let at = dayProgress(item.date, from: Int(Prefs.number("ridgeStart")), to: Int(Prefs.number("ridgeEnd"))),
                  at - (marks.last?.at ?? -1) > 0.075 else { continue }
            marks.append(.init(at: at, title: item.title, time: item.date.formatted(date: .omitted, time: .shortened)))
        }
        if marks != events { events = marks }
    }
}

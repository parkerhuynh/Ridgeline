import EventKit
import MapKit
import RidgelineCore
import SwiftUI

/// When to leave for the next event that has a place, from Apple Maps' travel time.
@MainActor final class Trip: ObservableObject {
    struct Plan {
        let id: String, title: String, place: String, start: Date
        var to = CLLocationCoordinate2D(), travel = 0.0, first = 0.0, looked = Date(), path: [CGPoint] = []
        var left: Double { start.timeIntervalSinceNow - travel }
    }
    /// Where the route is drawn.
    static let space = CGSize(width: 584, height: 116)
    @Published private(set) var now: Plan?
    /// It should open by itself, once with 15 minutes to go and once when it's time.
    var due = false
    private var next: (plan: Plan, spot: CLLocationCoordinate2D?, words: String)?
    private var gathered = Date.distantPast, ask = Date.distantPast, looking = false, shown: [Leaving] = [], said = "", by = ""
    private var done: Set<String> = [], places: [String: CLLocationCoordinate2D] = [:]

    private var phase: Leaving { now.map { leaving($0.left) } ?? .notYet }
    var isBeside: Bool { [.beside, .open, .now].contains(phase) }
    /// What the closed notch says on the right.
    var ear: String? { !isBeside ? nil : phase == .now ? "now" : now.map { "in \(Int(($0.left / 60).rounded(.up))) min" } }

    /// Every second. true when what it shows has changed.
    func tick() -> Bool {
        look()
        if let now, phase == .over { done.insert(now.id); forget(); gathered = .distantPast }
        if [.open, .now].contains(phase), !shown.contains(phase) { shown.append(phase); due = true }
        if !isBeside { due = false }
        let words = ear ?? ""
        defer { said = words }
        return words != said
    }
    private func forget() { (now, next, shown, due, ask) = (nil, nil, [], false, .distantPast) }

    private func look() {
        guard Prefs.on("leave"), Self.test != nil || EKEventStore.authorizationStatus(for: .event) == .fullAccess && Spot.shared.state == .on else { if next != nil { forget() }; return }
        if by != Prefs.text("leaveBy") { by = Prefs.text("leaveBy"); ask = .distantPast; now = nil }
        if Date().timeIntervalSince(gathered) > 60 {
            gathered = Date()
            let found = soon()
            if found?.plan.id != next?.plan.id { forget(); next = found }
        }
        if let now, Date().timeIntervalSince(now.looked) > 1800 { self.now = nil } // no connection for too long to still be right
        guard let next, !looking, Date() >= ask else { return }
        looking = true
        Task {
            let found = await travel(next)
            looking = false
            guard self.next?.plan.id == next.plan.id else { return }
            if let found { now = found.travel < 180 ? nil : found } // you're already there
            ask = Date().addingTimeInterval(found.map { nextLook($0.left) } ?? 300)
        }
    }

    /// The first event in the next four hours with a place on a map.
    private func soon() -> (plan: Plan, spot: CLLocationCoordinate2D?, words: String)? {
        if let test = Self.test { return (Plan(id: "test", title: "Dentist", place: short(test.words), start: test.start), nil, test.words) }
        return Model.calendar.events(matching: Model.calendar.predicateForEvents(withStart: Date(), end: Date().addingTimeInterval(4 * 3600), calendars: nil)).lazy
            .filter { $0.startDate > Date() && !$0.isAllDay && $0.status != .canceled && $0.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined }
            .compactMap { event in
                let spot = event.structuredLocation?.geoLocation?.coordinate, words = event.location ?? event.structuredLocation?.title ?? "", id = "\(event.title ?? "")|\(event.startDate.timeIntervalSinceReferenceDate)|\(words)"
                guard !self.done.contains(id), spot != nil || isStreet(words) else { return nil }
                return (Plan(id: id, title: event.title ?? "", place: self.short(words), start: event.startDate), spot, words)
            }.first
    }
    private func short(_ place: String) -> String { place.split(whereSeparator: { $0 == "," || $0 == "\n" }).first.map(String.init) ?? place }

    /// nil when there's no connection, no way there, or the place can't be found.
    private func travel(_ next: (plan: Plan, spot: CLLocationCoordinate2D?, words: String)) async -> Plan? {
        var to = next.spot ?? places[next.words], here = Self.test?.here
        if to == nil {
            let found = try? await CLGeocoder().geocodeAddressString(next.words).first
            guard let found, found.thoroughfare != nil else { return nil } // a city's middle isn't the place
            to = found.location?.coordinate
            places[next.words] = to
        }
        if here == nil { here = await Spot.shared.now() }
        guard let to, let here, CLLocation(latitude: to.latitude, longitude: to.longitude).distance(from: CLLocation(latitude: here.latitude, longitude: here.longitude)) < 300_000 else { return nil }
        let want = MKDirections.Request()
        want.source = MKMapItem(placemark: MKPlacemark(coordinate: here))
        want.destination = MKMapItem(placemark: MKPlacemark(coordinate: to))
        want.transportType = by == "Walk" ? .walking : by == "Transit" ? .transit : .automobile
        want.departureDate = max(Date(), next.plan.start.addingTimeInterval(-(now?.travel ?? 1800)))
        var plan = next.plan
        plan.to = to
        if by == "Transit" { // Apple gives other apps its time but not its route
            guard let answer = try? await MKDirections(request: want).calculateETA() else { return nil }
            plan.travel = answer.expectedTravelTime
        } else {
            guard let route = try? await MKDirections(request: want).calculate().routes.first else { return nil }
            plan.travel = route.expectedTravelTime
            let points = UnsafeBufferPointer(start: route.polyline.points(), count: route.polyline.pointCount).map { (x: $0.x, y: $0.y) }
            plan.path = laidOut(points, width: Self.space.width, height: Self.space.height).map { CGPoint(x: $0.x, y: $0.y) }
        }
        plan.first = now?.first ?? plan.travel
        if Self.test != nil { NSLog("trip: \(Int(plan.travel)) seconds, \(plan.path.count) points, \(leaveWords(plan.left))") }
        return plan
    }

    func directions() {
        guard let now else { return }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: now.to))
        item.name = now.place
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: by == "Walk" ? MKLaunchOptionsDirectionsModeWalking : by == "Transit" ? MKLaunchOptionsDirectionsModeTransit : MKLaunchOptionsDirectionsModeDriving])
    }

    /// `--trip "address" minutes latitude longitude` stands in for an event and for where you are, in the build's own check.
    private static let test: (words: String, start: Date, here: CLLocationCoordinate2D)? = {
        let all = CommandLine.arguments
        guard let at = all.firstIndex(of: "--trip"), all.count > at + 4, let minutes = Double(all[at + 2]), let lat = Double(all[at + 3]), let lon = Double(all[at + 4]) else { return nil }
        return (all[at + 1], Date().addingTimeInterval(minutes * 60), CLLocationCoordinate2D(latitude: lat, longitude: lon))
    }()
}

struct LeavePanel: View {
    @ObservedObject var trip: Trip
    let tint: Color, close: () -> Void
    @AppStorage("leaveBy") private var by = "Drive"
    @State private var drawn = 0.0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        if let now = trip.now {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(leaveWords(now.left)).font(.system(size: 38, weight: .thin)).tracking(-0.8).monospacedDigit().foregroundStyle(.white).frame(height: 44)
                        Text("\(now.title) at \(now.start.formatted(date: .omitted, time: .shortened)), \(now.place)").foregroundStyle(quiet)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 16)
                    Button("Directions") { trip.directions(); close() }.buttonStyle(Plain(tint: tint, strong: true)).padding(.top, 10)
                }
                .fall(0)
                if let from = now.path.first, let to = now.path.last {
                    let line = Path { $0.addLines(now.path) }
                    ZStack {
                        line.stroke(.white.opacity(0.2), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        line.trim(from: 0, to: still ? 1 : drawn).stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        Circle().fill(.white).frame(width: 10, height: 10).position(from)
                        Circle().fill(.black).overlay(Circle().strokeBorder(.white, lineWidth: 2.5)).frame(width: 13, height: 13).position(to)
                    }
                    .frame(width: Trip.space.width, height: Trip.space.height).frame(maxWidth: .infinity).padding(.vertical, 12).fall(1)
                    .onAppear { withAnimation(.easeInOut(duration: 1.6).delay(0.35)) { drawn = 1 } }
                    .accessibilityElement(children: .ignore).accessibilityLabel("The route")
                }
                HStack { Text("\(Int((now.travel / 60).rounded())) min \(by == "Walk" ? "walk" : by == "Transit" ? "by transit" : "drive")").foregroundStyle(bright); Spacer(); Text(whyLeave(travel: now.travel, first: now.first, start: now.start)).foregroundStyle(quiet) }.padding(.top, now.path.isEmpty ? 10 : 0).fall(2)
            }
            .font(.system(size: 15))
        }
    }
}

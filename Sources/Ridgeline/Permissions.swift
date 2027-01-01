import AVFoundation
import CoreLocation
import EventKit
import Photos
import RidgelineCore
import Speech
import SwiftUI

/// Everything macOS has to allow, in the order Ridgeline asks.
@MainActor enum Permissions: String, CaseIterable {
    case accessibility = "Accessibility", screen = "ScreenCapture", sound = "AudioCapture", files = "SystemPolicyAllFiles", location = "Location", microphone = "Microphone", speech = "SpeechRecognition", camera = "Camera", calendar = "Calendar", photos = "Photos", reminders = "Reminders"
    enum State { case on, unasked, off }

    /// macOS 27.3 stopped asking about the first four. You add the app to a list instead, and Accessibility got a new name and page.
    static let lists = ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 27, minorVersion: 3, patchVersion: 0)) || CommandLine.arguments.contains("lists") // the second is for the build's own check

    var name: String {
        switch self {
        case .accessibility:
            if Self.lists { return "System & App Protection Override" }
            return ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 27, minorVersion: 0, patchVersion: 0)) ? "Device Control and Data Access" : "Accessibility"
        case .screen: return "Screen Recording"
        case .sound: return "System Audio Recording"
        case .files: return "Full Disk Access"
        case .location: return "Location"
        case .microphone: return "Microphone"
        case .speech: return "Speech Recognition"
        case .camera: return "Camera"
        case .calendar: return "Calendar"
        case .photos: return "Photos"
        case .reminders: return "Reminders"
        }
    }
    var why: String {
        switch self {
        case .accessibility: "For moving windows, shortcuts, and the volume and brightness keys. It's the strongest permission there is: macOS lets an app with it see and control everything."
        case .screen: "For pictures of your windows in Command Tab and the dock."
        case .sound: "For turning single apps up and down, and for live captions. Nothing is recorded."
        case .files: "For showing your notifications and searching Messages and Notes. It covers every file on this Mac."
        case .location: "For the weather and sunset where you are, and when to leave for what's next."
        case .microphone: "For talking to Vantage, and for captions of the room when you pick that."
        case .speech: "For turning what you say into words, on this Mac."
        case .camera: "For the mirror in the notch. It's only on while the mirror is open."
        case .calendar: "For today's events on the ridge, what's due and when to leave."
        case .photos: "For finding a photo by what's in it. Your pictures are looked at on this Mac."
        case .reminders: "For the reminder to charge something, when you ask for one at night."
        }
    }
    func steps(asked: Bool) -> [String] {
        let bypass = ["Choose Bypass System Protections.", "Click OK on each warning, then enter your password."]
        switch self {
        case .accessibility where Self.lists: return ["Click +, choose Ridgeline and open it."] + bypass
        case .files where Self.lists: return ["Click +, choose Ridgeline and open it."] + bypass
        case .screen where Self.lists: return ["Click + under the first list, choose Ridgeline and open it."]
        case .sound where Self.lists: return ["Scroll to System Audio Recording Only.", "Click +, choose Ridgeline and open it."]
        case .files: return ["Turn on the switch next to Ridgeline. If it isn't there, click + and choose it."]
        case .accessibility, .screen, .sound: return ["Turn on the switch next to Ridgeline."]
        default: return [asked ? "Turn on the switch next to Ridgeline." : "Click Allow in the box macOS shows."]
        }
    }

    var state: State {
        switch self {
        case .accessibility: return Snapper.allowed && everyApp ? .on : .off
        case .screen: return Windows.canPicture ? .on : .off
        case .sound: return Self.soundIsOn ? .on : .off
        case .files: return Library.allowed ? .on : .off
        case .location: return Spot.shared.state
        case .microphone, .camera:
            let now = AVCaptureDevice.authorizationStatus(for: self == .camera ? .video : .audio)
            return now == .authorized ? .on : now == .notDetermined ? .unasked : .off
        case .speech: return SFSpeechRecognizer.authorizationStatus() == .authorized ? .on : SFSpeechRecognizer.authorizationStatus() == .notDetermined ? .unasked : .off
        case .calendar: return EKEventStore.authorizationStatus(for: .event) == .fullAccess ? .on : EKEventStore.authorizationStatus(for: .event) == .notDetermined ? .unasked : .off
        case .photos: return [.authorized, .limited].contains(Find.canSeePhotos) ? .on : Find.canSeePhotos == .notDetermined ? .unasked : .off
        case .reminders: return EKEventStore.authorizationStatus(for: .reminder) == .fullAccess ? .on : EKEventStore.authorizationStatus(for: .reminder) == .notDetermined ? .unasked : .off
        }
    }
    /// From 27.3 the permission can cover only a few chosen apps, and macOS still calls that trusted. Apple's name for this check isn't in the SDK yet.
    private var everyApp: Bool { !Self.lists || AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionTargetBundleIdentifier": "*"] as CFDictionary) }

    func openPage() {
        let page: [Self: String] = [.sound: "ScreenCapture", .files: "AllFiles", .location: "LocationServices", .calendar: "Calendars"]
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(page[self] ?? rawValue)")!)
    }

    /// macOS's own box, for the ones that still have it.
    fileprivate func prompt() {
        switch self {
        case .location: Spot.shared.ask()
        case .microphone: AVCaptureDevice.requestAccess(for: .audio) { _ in }
        case .camera: AVCaptureDevice.requestAccess(for: .video) { _ in }
        case .speech: SFSpeechRecognizer.requestAuthorization { _ in }
        case .calendar: Task { _ = try? await Model.calendar.requestFullAccessToEvents() }
        case .photos: PHPhotoLibrary.requestAuthorization(for: .readWrite) { _ in }
        case .reminders: Task { _ = try? await Model.calendar.requestFullAccessToReminders() }
        default: break
        }
    }

    /// An update can leave an old permission behind that looks on but no longer counts, so that's cleared first, for Ridgeline alone. Asking is what puts Ridgeline in the list.
    fileprivate func request() async {
        guard [.accessibility, .screen, .sound, .files].contains(self), let id = Bundle.main.bundleIdentifier else { return }
        let service = rawValue
        await Task.detached { _ = Ridgeline.ask("/usr/bin/tccutil", ["reset", service, id]) }.value
        switch self {
        case .accessibility: _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        case .screen: _ = CGRequestScreenCaptureAccess()
        case .sound: Self.requestSound()
        default: _ = Library.allowed
        }
        try? await Task.sleep(for: .seconds(1))
    }

    /// Takes you to one page now.
    static func ask(_ page: Self) { Walk.shared.begin([page]) }

    // macOS has no public way to check or ask for the sound of single apps ahead of time.
    private static let tcc = "PrivateFrameworks/TCC.framework/TCC", service = "kTCCServiceAudioCapture" as CFString
    private static var soundIsOn: Bool { hidden("TCCAccessPreflight", in: tcc, as: (@convention(c) (CFString, CFDictionary?) -> Int).self).map { $0(service, nil) == 0 } ?? true }
    private static func requestSound() { hidden("TCCAccessRequest", in: tcc, as: (@convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void).self)?(service, nil) { _ in } }
}

/// Opens each page in turn, with a card beside it that says what to click. It moves on by itself once a permission is on.
@MainActor final class Walk: ObservableObject {
    static let shared = Walk()
    @Published fileprivate var page: Permissions?
    @Published fileprivate var asked = false // macOS's own box was answered, or never shows
    @Published fileprivate var place = (now: 1, all: 1)
    var turned: (Permissions) -> Void = { _ in }, finished: () -> Void = {}
    private var left: [Permissions] = [], panel: NSPanel?, timer: Timer?

    /// What's still off and wasn't skipped. Covers a new Mac, a permission a new version needs, and one that macOS dropped.
    func beginIfNeeded() {
        let skipped = AppList.ids("skipped")
        begin(Permissions.allCases.filter { $0.state != .on && !skipped.contains($0.rawValue) })
    }

    func begin(_ pages: [Permissions]) {
        AppList.set("skipped", AppList.ids("skipped").filter { id in !pages.contains { $0.rawValue == id } })
        let going = page.map { [$0] } ?? []
        left = pages + (going + left).filter { !pages.contains($0) }
        place = (0, left.count)
        next()
    }

    /// For the build's own check: shows the card and asks for nothing.
    func demo(_ page: Permissions) { self.page = page; asked = true; place = (1, Permissions.allCases.count); show(); page.openPage() }

    private func next() {
        timer?.invalidate()
        page = nil
        while let first = left.first, first.state == .on { left.removeFirst(); place.now += 1 }
        guard let now = left.first else { panel?.orderOut(nil); return finished() }
        left.removeFirst()
        place.now += 1
        (page, asked) = (now, now.state != .unasked)
        show()
        if asked { Task { await now.request(); if page == now { now.openPage() } } } else { now.prompt() }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    private func look() {
        guard let page else { return }
        if page.state == .on { turned(page); next() } else if page.state == .off, !asked { asked = true; page.openPage() }
    }

    fileprivate func skip() {
        if let page { AppList.set("skipped", AppList.ids("skipped") + [page.rawValue]) }
        next()
    }

    private func show() {
        if panel == nil {
            let made = desktopPanel(WalkCard(walk: self))
            made.level = .statusBar
            panel = made
        }
        guard let screen = NSScreen.screens.first?.visibleFrame else { return }
        panel?.setFrame(NSRect(x: screen.maxX - 364, y: screen.midY - 220, width: 340, height: 440), display: true)
        panel?.orderFrontRegardless()
    }
}

private struct WalkCard: View {
    @ObservedObject var walk: Walk
    var body: some View {
        if let page = walk.page {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        if walk.place.all > 1 { Text("\(walk.place.now) of \(walk.place.all)").font(.system(size: 11)).foregroundStyle(quiet).monospacedDigit() }
                        Text(page.name).font(.system(size: 16, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text(page.why).foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(page.steps(asked: walk.asked).enumerated()), id: \.offset) { at, step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(at + 1)").foregroundStyle(warm).monospacedDigit()
                            Text(step).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if page == .screen || page == .files { Text("If macOS wants to quit and reopen Ridgeline, let it. This carries on from here.").font(.system(size: 11)).foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true) }
                HStack {
                    Button("Skip") { walk.skip() }.buttonStyle(Pill(fill: .white.opacity(0.1)))
                    Spacer()
                    if walk.asked { Button("Open the page again") { page.openPage() }.buttonStyle(Pill(fill: warm, ink: ink)) }
                }
            }
            .shadow(radius: 0).padding(20).frame(width: 340, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color(nsColor: NSColor(hex: "#14181f"))))
            .frame(maxHeight: .infinity)
        }
    }
}

/// Where this Mac is. Close enough for a route; the weather only gets it to about a kilometer.
@MainActor final class Spot: NSObject, CLLocationManagerDelegate {
    static let shared = Spot()
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var state: Permissions.State { manager.authorizationStatus == .notDetermined ? .unasked : manager.authorizationStatus == .authorizedAlways ? .on : .off }
    func ask() { manager.requestWhenInUseAuthorization() }

    /// nil without the permission, or when macOS can't tell.
    func now() async -> CLLocationCoordinate2D? {
        guard state == .on else { return nil }
        let found = await withCheckedContinuation { waiting.append($0); if waiting.count == 1 { manager.requestLocation() } }
        return found?.coordinate
    }
    private func answer(_ place: CLLocation?) {
        let place = place ?? manager.location, all = waiting
        waiting = []
        all.forEach { $0.resume(returning: place) }
    }
    nonisolated func locationManager(_: CLLocationManager, didUpdateLocations all: [CLLocation]) { MainActor.assumeIsolated { answer(all.last) } }
    nonisolated func locationManager(_: CLLocationManager, didFailWithError _: Error) { MainActor.assumeIsolated { answer(nil) } }
}

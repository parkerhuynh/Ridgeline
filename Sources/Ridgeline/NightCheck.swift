import EventKit
import IOKit.pwr_mgt
import RidgelineCore
import SwiftUI

/// What's worth a look before the Mac goes to sleep: unsaved work, batteries and downloads. It only lists what's certain, and changes nothing without a click.
@MainActor final class NightCheck: ObservableObject {
    struct Item: Identifiable {
        let id: String, name: String, note: String, button: String, act: () -> Void
    }
    @Published private(set) var items: [Item] = []
    @Published private(set) var said = ""
    private var handled: Set<String> = [], looked = Date.distantPast, busy = false
    private var hold: IOPMAssertionID = 0, sleepy = false, black: [NSWindow] = []
    var downloads: () -> [String] = { [] }, open: () -> Void = {}, close: () -> Void = {}, taken: () -> Bool = { false } // in a call, or something of Ridgeline's is open

    // MARK: Looking

    private struct Unsaved: @unchecked Sendable { let window: AXUIElement, pid: pid_t, app: String, title: String }

    /// Windows whose close button has the dot in it. Apps that save by themselves don't have one.
    private nonisolated static func unsaved(_ apps: [(pid_t, String)]) -> [Unsaved] {
        func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? { var out: CFTypeRef?; return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil }
        return apps.flatMap { pid, name -> [Unsaved] in
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.25)
            return (value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).compactMap { window in
                guard edited(window) else { return nil }
                return Unsaved(window: window, pid: pid, app: name, title: value(window, kAXTitleAttribute) as? String ?? "")
            }
        }
    }
    private nonisolated static func edited(_ window: AXUIElement) -> Bool {
        var button: CFTypeRef?, dot: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &button) == .success, let button, CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
        return AXUIElementCopyAttributeValue(button as! AXUIElement, "AXEdited" as CFString, &dot) == .success && dot as? Bool == true
    }

    func look() async {
        guard !busy else { return }
        busy = true
        defer { busy = false; looked = Date() }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }.map { ($0.processIdentifier, $0.localizedName ?? "An app") }
        let windows = Snapper.allowed ? await Task.detached { Self.unsaved(apps) }.value : []
        let gadgets = Sound.bluetooth.isEmpty ? [] : await Task.detached { Gadget.all() }.value
        var next = windows.enumerated().map { at, one in
            Item(id: "\(one.pid) \(one.title) \(at)", name: one.title.isEmpty ? one.app : one.title, note: "\(one.app) has changes you haven't saved", button: "Save it") { [weak self] in self?.save(one) }
        }
        if let battery = Self.demo ? (12, false, false) : Battery.now, !battery.plugged, battery.percent <= 20 {
            next.append(Item(id: "battery", name: "Battery at \(battery.percent) percent", note: "It isn't charging", button: "Remind me") { [weak self] in self?.remind("battery", "Charge your Mac") })
        }
        for one in gadgets where one.parts.contains(where: { $0.name == "Left" || $0.name == "Right" }) || ["AirPods", "Beats"].contains(where: one.name.contains) {
            guard let level = one.level, level <= 0.2 else { continue }
            next.append(Item(id: one.name, name: "\(one.name) at \(Int(level * 100)) percent", note: "Still connected and running low", button: "Remind me") { [weak self] in self?.remind(one.name, "Charge \(one.name)") })
        }
        let loads = downloads()
        if !loads.isEmpty, hold == 0 {
            next.append(Item(id: "downloads", name: "\(loads.count == 1 ? "One download is" : "\(["Two", "Three", "Four"].dropFirst(loads.count - 2).first ?? "\(loads.count)") downloads are") still running", note: "\(loads.count == 1 ? "It stops" : "They stop") if the Mac sleeps or you close the lid", button: "Stay awake until done") { [weak self] in self?.stay() })
        }
        next.removeAll { handled.contains($0.id) }
        if next.map(\.id) != items.map(\.id) || next.map(\.name) != items.map(\.name) { move { items = next } }
    }
    static let demo = CommandLine.arguments.contains("--night") // the build's own Macs have no battery to run low

    private func move(_ change: () -> Void) { withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .timingCurve(0.3, 0.8, 0.3, 1, duration: 0.4), change) }
    private func handle(_ id: String, _ words: String) { handled.insert(id); said = words; move { items.removeAll { $0.id == id } } }

    // MARK: One button each

    /// Presses Save in the app's own menu. When the app has a question, such as where to put it, this gets out of the way.
    private func save(_ one: Unsaved) {
        AXUIElementPerformAction(one.window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(one.window, kAXMainAttribute as CFString, true as CFBoolean)
        NSRunningApplication(processIdentifier: one.pid)?.activate()
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            let left = await Task.detached { () -> Bool in
                guard Self.edited(one.window), let item = KeyList.menus(one.pid).flatMap(\.items).first(where: { $0.keys == "⌘S" }) else { return Self.edited(one.window) }
                AXUIElementPerformAction(item.element, kAXPressAction as CFString)
                for _ in 0..<8 { try? await Task.sleep(for: .seconds(0.25)); if !Self.edited(one.window) { return false } }
                return true
            }.value
            if left { return close() }
            said = "\(one.title.isEmpty ? one.app : one.title) is saved."
            await look()
        }
    }

    /// In Reminders, so it reaches your phone too.
    private func remind(_ id: String, _ words: String) {
        guard Permissions.reminders.state == .on, let list = Model.calendar.defaultCalendarForNewReminders() else { return Permissions.ask(.reminders) }
        let note = EKReminder(eventStore: Model.calendar), when = Date().addingTimeInterval(600)
        (note.title, note.calendar) = (words, list)
        note.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when)
        note.addAlarm(EKAlarm(absoluteDate: when))
        guard (try? Model.calendar.save(note, commit: true)) != nil else { return NSSound.beep() }
        handle(id, "Reminder set for \(when.formatted(date: .omitted, time: .shortened)).")
    }

    private func stay() {
        guard IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Until the downloads are done, from Ridgeline" as CFString, &hold) == kIOReturnSuccess else { return NSSound.beep() }
        handle("downloads", "The Mac stays awake until that's done, while the lid is open.")
    }

    // MARK: Every second

    func tick() {
        if hold != 0, downloads().isEmpty {
            IOPMAssertionRelease(hold)
            hold = 0
            if sleepy, Away.idleSeconds > 30 { Self.power("sleepnow") } // you went to bed meanwhile
            sleepy = false
        }
        guard Prefs.on("nightCheck"), let evening = night(Date(), bedtime: Int(Prefs.number("bedtime"))), Prefs.number("nightTold") != evening.timeIntervalSinceReferenceDate, Date().timeIntervalSince(looked) > 300,
              Away.idleSeconds < 60, CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 5, !taken(), !LockClock.locked else { return }
        begin { [weak self] in
            Prefs.store.set(evening.timeIntervalSinceReferenceDate, forKey: "nightTold")
            self?.open()
        } calm: {}
    }

    /// Looks first, then opens only when something needs you.
    private func begin(open: @escaping () -> Void, calm: @escaping () -> Void) {
        looked = Date()
        (handled, said, items) = ([], "", [])
        Task { await look(); items.isEmpty ? calm() : open() }
    }

    // MARK: Sleep

    /// From the Sleep button.
    func sleep() { Prefs.on("nightCheck") ? begin(open: open) { [weak self] in self?.fade() } : fade() }

    /// Everything goes black, then the Mac sleeps. A Mac that's finishing downloads only turns its screen off.
    func fade() {
        guard black.isEmpty else { return }
        black = NSScreen.screens.map { screen in
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            window.backgroundColor = .black
            window.alphaValue = 0
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            return window
        }
        NSAnimationContext.runAnimationGroup({ $0.duration = 1.6; black.forEach { $0.animator().alphaValue = 1 } }) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.close()
                self.sleepy = self.hold != 0
                Self.power(self.hold == 0 ? "sleepnow" : "displaysleepnow")
                DispatchQueue.main.asyncAfter(deadline: .now() + 15) { self.wake() } // in case it couldn't sleep
            }
        }
    }
    func wake() { black.forEach { $0.orderOut(nil) }; black = [] }
    private static func power(_ word: String) {
        if CommandLine.arguments.contains("--test") { return NSLog("night: \(word)") } // or the build's own Mac would be gone
        Task.detached { _ = ask("/usr/bin/pmset", [word]) }
    }
}

struct NightView: View {
    @ObservedObject var night: NightCheck
    var body: some View {
        let left = night.items.count
        VStack(alignment: .leading, spacing: 0) {
            Heading(left == 0 ? "Good night" : "Good night, almost").foregroundStyle(.white).fall(0)
            Text((night.said.isEmpty ? "" : night.said + " ") + (left == 0 ? "Nothing left to look at. See you in the morning." : "\(things(left)) to look at before you sleep.")).foregroundStyle(quiet).padding(.top, 6).padding(.bottom, 26).fall(1)
            ForEach(night.items) { item in
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 2) { Text(item.name).font(.system(size: 20)).foregroundStyle(.white); Text(item.note).foregroundStyle(quiet) }.lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Button(item.button, action: item.act).buttonStyle(Round())
                }
                .frame(height: 74).transition(.opacity).fall(2)
            }
            Button(left == 0 ? "Sleep" : "Sleep anyway", action: night.fade).buttonStyle(Round(main: true)).padding(.top, 26).fall(3)
        }
        .font(.system(size: 15)).frame(width: 640, alignment: .leading)
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(3)); await night.look() } } // plugging in or saving takes its line away
    }

    private struct Round: ButtonStyle {
        var main = false
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.system(size: 15, weight: .medium)).foregroundStyle(main ? ink : .white).lineLimit(1).fixedSize().padding(.horizontal, 18).frame(height: 44)
                .background(Capsule().fill(.white.opacity(main ? 1 : 0.16))).opacity(configuration.isPressed ? 0.7 : 1).contentShape(Capsule())
        }
    }
}

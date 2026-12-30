import RidgelineCore
import SwiftUI

/// The time in the top bar, with nothing under it. Clicking it opens the month and the rest of your day.
@MainActor final class DayBar: NSObject {
    private var item: NSStatusItem?
    private let clicked: () -> Void
    init(clicked: @escaping () -> Void) { self.clicked = clicked }

    func match() {
        guard Prefs.on("plainTime") else { if let item { NSStatusBar.system.removeStatusItem(item) }; item = nil; return }
        if item == nil {
            let made = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            made.autosaveName = "time"
            made.button?.target = self
            made.button?.action = #selector(click)
            made.button?.setAccessibilityHelp("Opens the calendar")
            item = made
        }
        let now = Date(), hours = now.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(.autoupdatingCurrent))
        let short = Prefs.on("clock24") ? { let f = DateFormatter(); f.dateFormat = "H:mm"; return f.string(from: now) }() : hours.trimmingCharacters(in: .letters.union(.whitespaces).union(CharacterSet(charactersIn: "\u{202F}")))
        let words = Prefs.on("plainDate") ? "\(now.formatted(.dateTime.weekday(.abbreviated).day()))  \(short)" : short
        guard item?.button?.title != words else { return }
        item?.button?.attributedTitle = NSAttributedString(string: words, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)])
        item?.button?.toolTip = now.formatted(date: .complete, time: .omitted)
    }
    @objc private func click() { clicked() }
}

struct DayView: View {
    @ObservedObject var model: Model
    @State private var month = Date()
    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 4) {
                    Text(month.formatted(.dateTime.month(.wide).year())).font(.system(size: 22, weight: .light))
                    Spacer()
                    arrow("chevron.left", "Last month", -1)
                    arrow("chevron.right", "Next month", 1)
                }
                let calendar = Calendar.current, first = calendar.firstWeekday - 1, letters = calendar.veryShortWeekdaySymbols, today = calendar.component(.day, from: Date()), here = calendar.isDate(month, equalTo: Date(), toGranularity: .month)
                Grid(horizontalSpacing: 0, verticalSpacing: 6) {
                    GridRow { ForEach(0..<7, id: \.self) { Text(letters[(first + $0) % 7]).foregroundStyle(quiet).frame(width: 54) } }
                    ForEach(Array(monthGrid(month).enumerated()), id: \.offset) { _, week in
                        GridRow {
                            ForEach(0..<7, id: \.self) { at in
                                let day = week[at], isToday = here && day == today
                                Text(day.map(String.init) ?? "").monospacedDigit().fontWeight(isToday ? .semibold : .regular)
                                    .foregroundStyle(isToday ? Color(nsColor: NSColor(hex: "#14181f")) : here && (day ?? 0) < today ? quiet.opacity(0.6) : bright)
                                    .frame(width: 54, height: 32).background(Capsule().fill(isToday ? warm : .clear).padding(.horizontal, 8))
                                    .overlay(alignment: .bottom) { if let day, marked.contains(day) { Circle().fill(warm).frame(width: 4, height: 4) } }
                            }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 15) {
                Text("Rest of today").font(.system(size: 17, weight: .semibold))
                if model.coming.isEmpty { Text("Nothing else today").foregroundStyle(quiet) }
                ForEach(Array(model.coming.prefix(8).enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 14) {
                        Text(item.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(quiet).monospacedDigit().frame(width: 72, alignment: .trailing)
                        Rectangle().fill(warm).frame(width: 2, height: 16)
                        Text(item.title).lineLimit(1)
                        Spacer(minLength: 0)
                        if let link = item.link { Button("Join") { NSWorkspace.shared.open(link) }.buttonStyle(Pill()) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                if let p = model.podium, let name = p.tournament { HStack { Text(name).lineLimit(1); Spacer(); Text("\(p.daysAway) \(p.daysAway == 1 ? "day" : "days")").foregroundStyle(warm) } }
                if let sun = model.weather { Text("Sunset \(sun.sunset.formatted(date: .omitted, time: .shortened)), \(moonName(moonPhase(Date())))").foregroundStyle(quiet) }
                Button("Open Calendar") { openID("com.apple.iCal") }.buttonStyle(Pill()).padding(.top, 6)
            }
        }
        .frame(width: 380).padding(EdgeInsets(top: 34, leading: 20, bottom: 20, trailing: 34))
        .task(id: month) { marked = model.days(in: month) }
    }
    @State private var marked: Set<Int> = []
    private func arrow(_ icon: String, _ name: String, _ by: Int) -> some View {
        Button { month = Calendar.current.date(byAdding: .month, value: by, to: month) ?? month } label: { Image(systemName: icon).frame(width: 34, height: 34).contentShape(Rectangle()) }.accessibilityLabel(name)
    }
    private func moonName(_ phase: Double) -> String { ["new moon", "waxing crescent", "first quarter", "waxing gibbous", "full moon", "waning gibbous", "last quarter", "waning crescent"][Int((phase * 8).rounded()) % 8] }
}

/// Tucks menu bar icons away behind a dot. macOS keeps their order, so a wide gap pushes everything on its left out of sight.
@MainActor final class Tidy: NSObject {
    private var dot: NSStatusItem?, tuck: NSStatusItem?, never: NSStatusItem?, monitor: Any?, closing: DispatchWorkItem?, shown = false, deep = false, look = ""
    private static let wide: CGFloat = 10_000

    func match() {
        let on = Prefs.on("tidy")
        if on, dot == nil {
            // Made from right to left. New ones start at the far left, so nothing is hidden until you drag it past the line.
            dot = made("tidyDot", #selector(click))
            tuck = made("tidyLine", nil)
            never = made("tidyNever", nil)
            shown = !Prefs.on("tidyArranged")
            deep = shown
            look = ""
        } else if !on, dot != nil {
            [dot, tuck, never].compactMap { $0 }.forEach(NSStatusBar.system.removeStatusItem)
            (dot, tuck, never) = (nil, nil, nil)
        }
        let points = on && Prefs.text("tidyShows") == "When I point at the bar"
        if points, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in MainActor.assumeIsolated { self?.pointed() } }
        } else if !points, let old = monitor { NSEvent.removeMonitor(old); monitor = nil }
        let next = Prefs.text("tidyMark") + "\(shown)\(deep)"
        if on, next != look { look = next; draw() }
    }

    private func made(_ name: String, _ action: Selector?) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = name
        item.button?.target = self
        item.button?.action = action
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        return item
    }

    private func draw() {
        let mark = Prefs.text("tidyMark")
        dot?.button?.image = NSImage(systemSymbolName: mark == "Arrow" ? (shown ? "chevron.right" : "chevron.left") : mark == "Line" ? "line.diagonal" : shown ? "circle" : "circle.fill", accessibilityDescription: shown ? "Hide the tucked icons" : "Show the tucked icons")?
            .withSymbolConfiguration(.init(pointSize: mark == "Arrow" ? 11 : 7, weight: .semibold))
        dot?.length = 22
        for (line, open, name) in [(tuck, shown, "Icons left of this line are tucked away"), (never, deep, "Icons left of this line never show")] {
            line?.length = open ? 12 : Self.wide
            line?.button?.title = open ? (line === never ? "⦙" : "|") : ""
            line?.button?.toolTip = name
        }
    }

    /// While you're arranging, both lines show and nothing is hidden.
    func arrange(_ on: Bool) { Prefs.store.set(!on, forKey: "tidyArranged"); shown = on; deep = on; match() }

    @objc private func click() {
        let special = NSApp.currentEvent?.modifierFlags.contains(.option) == true
        if !Prefs.on("tidyArranged") { return arrange(false) }
        shown ? hide() : show(all: special)
    }
    private func show(all: Bool = false) {
        shown = true
        deep = all
        match()
        wait()
    }
    private func hide() { shown = false; deep = false; match() }

    private func wait() {
        closing?.cancel()
        guard let seconds = ["After 2 seconds": 2.0, "After 10 seconds": 10][Prefs.text("tidyHides")] else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.shown, Prefs.on("tidyArranged") else { return }
            self.overBar ? self.wait() : self.hide() // not while you're reaching for one
        }
        closing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
    private var overBar: Bool {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.contains { $0.frame.contains(p) && p.y > $0.frame.maxY - 30 && p.x > $0.frame.midX }
    }
    private func pointed() { if !shown, overBar { show() } }

    /// macOS uses these two numbers for the room around every menu bar icon. Apps pick them up when they next open.
    static func space(_ look: String) {
        let points: Int? = ["Tight": 4, "Snug": 8][look]
        for key in ["NSStatusItemSpacing", "NSStatusItemSelectionPadding"] { CFPreferencesSetValue(key as CFString, points as CFNumber?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) }
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
}

import AppKit
import Carbon.HIToolbox
import IOKit.ps
import RidgelineCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = Model(), media = Media(), away = Away(), updater = Updater(), snapper = Snapper(), clean = Clean()
    private var notch: Notch!, installer: Installer!
    private var walls: [WallpaperWindow] = [], panels: [String: NSPanel] = [:]
    private var dockLook: [Bool] = [], keysOn: Set<UInt32> = []
    private var dock: Dock!, launcher: Launcher!, status: NSStatusItem!, settings: NSWindow?
    private var slowRead = Date.distantPast, dayRead = Date.distantPast, city = "", photoVersion = 0
    private let testing = CommandLine.arguments.contains("--test") // for the build's own check: always moves, never asks for the calendar
    private let time = DateFormatter(), day = DateFormatter()

    func applicationDidFinishLaunching(_: Notification) {
        Prefs.store.register(defaults: Prefs.start)
        day.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        panels = ["podium": desktopPanel(PodiumWidget(model: model)), "closet": desktopPanel(ClosetWidget(model: model)),
                  "wave": desktopPanel(WaveWidget(media: media)), "focus": desktopPanel(FocusWidget(model: model))]
        panels["focus"]?.ignoresMouseEvents = true
        dock = Dock()
        launcher = Launcher()
        notch = Notch(model: model, media: media)
        installer = Installer { [weak self] in self?.notch.say($0, $1, $2) }
        addStatusItem()
        addEditMenu()
        if AppleDock.hidden { AppleDock.hide() }
        city = Prefs.text("city")
        layOut()

        let center = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(layOut), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(somethingChanged), name: UserDefaults.didChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(somethingChanged), name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        center.addObserver(self, selector: #selector(somethingChanged), name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.addObserver(self, selector: #selector(somethingChanged), name: .powerChanged, object: nil)
        workspace.addObserver(self, selector: #selector(somethingChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(appsChanged), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(appsChanged), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        if let source = IOPSNotificationCreateRunLoopSource({ _ in
            NotificationCenter.default.post(name: .powerChanged, object: nil)
        }, nil)?.takeRetainedValue() { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
        if !HotKeys.set(1, kVK_Space, controlKey | optionKey, { [weak self] in self?.openLauncher() }) {
            NSLog("Another app uses Control-Option-Space; the launcher opens from the menu bar.")
        }
        Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        tick()
        // `Ridgeline --show lock`, `settings` or `launcher` opens straight to that.
        if let at = CommandLine.arguments.firstIndex(of: "--show"), CommandLine.arguments.indices.contains(at + 1) {
            switch CommandLine.arguments[at + 1] {
            case "lock": showAway()
            case "settings": openSettings()
            case "launcher": openLauncher()
            case "clean": cleanKeys()
            case "convert": notch.convert(CommandLine.arguments.dropFirst(at + 3).map { URL(fileURLWithPath: $0) }, to: CommandLine.arguments[at + 2]) // for the build's own check
            case let name: if let panel = Notch.Panel(rawValue: name) { notch.show(panel) }
            }
        }
    }

    func applicationWillTerminate(_: Notification) {
        updater.install()
        if notch.mic.muted { notch.mic.set(false) }
        AppleDock.restore(forget: false)
        LockPicture.restore()
        AppleDesktop.allCases.forEach { $0.set(false) }
    }

    // MARK: Keeping up

    @objc private func tick() {
        let now = Date()
        model.readPodium()
        if now.timeIntervalSince(slowRead) > 1800 {
            slowRead = now
            Task { await model.readWeather(); await model.readCloset(); apply() }
            if Prefs.on("autoUpdate") { Task { await updater.check() } }
        }
        if now.timeIntervalSince(dayRead) > 60 {
            dayRead = now
            model.readPodium(always: true) // the days left and this week's hours move on without a save
            Task { await model.readDay(asking: !testing) }
        }
        if Prefs.on("away"), !away.isShown, !focusing, Away.idleSeconds > Prefs.number("awayMinutes") * 60 { showAway() }
        notch.tick()
        apply()
    }

    /// Settings, power and window notices can arrive on any thread.
    @objc nonisolated private func somethingChanged() { Task { @MainActor in apply() } }
    @objc private func appsChanged() { if !(focusing && Prefs.on("focusHides")) { placeWidgets() } }

    private var focusing: Bool { Prefs.on("focus") && model.podium?.focusStart != nil }

    private func scenery(locked: Bool) -> Scenery {
        let now = Date(), middle = Calendar.current.startOfDay(for: now)
        let rise = model.weather?.sunrise ?? middle.addingTimeInterval(7 * 3600), set = model.weather?.sunset ?? middle.addingTimeInterval(18 * 3600)
        let snowing = Prefs.text("snow") == "Always" || (Prefs.text("snow") == "When it snows" && isSnow(model.weather?.code ?? 0))
        let aurora = Prefs.text("aurora"), weather = rain(model.weather?.code ?? 0), wet = Prefs.text("rain")
        let raining = !snowing && (wet == "Always" || wet == "Always, with lightning" || (wet == "When it rains" && weather.falling))
        return Scenery(wall: Wall(rawValue: Prefs.text("wall")) ?? .mountain, sky: Sky(rawValue: Prefs.text("sky")) ?? sky(at: now, sunrise: rise, sunset: set),
                       focus: !locked && focusing && Prefs.on("focusSky"), stars: Prefs.on("stars"), moon: Prefs.on("moon"), mist: Prefs.on("mist"),
                       aurora: aurora == "Every night" || (locked && aurora.hasPrefix("On the lock")), snow: snowing ? Prefs.number("snowAmount") : 0,
                       rain: raining ? 0.5 : 0, storm: wet == "Always, with lightning" || (wet == "When it rains" && weather.thunder),
                       phase: Prefs.on("moonPhase") ? (moonPhase(now) * 60).rounded() / 60 : 0.5,
                       clock: locked || (Prefs.on("clockDesktop") && !focusing) ? .chosen : nil, photoVersion: photoVersion)
    }

    private var ridge: RidgeLine? {
        if focusing, let start = model.podium?.focusStart {
            return RidgeLine(done: Date().timeIntervalSince(start) / (max(Prefs.number("focusMinutes"), 1) * 60), color: "#f1ecff", glow: "#b9a5ff",
                             climber: Prefs.on("climber"), lamp: true, solid: true)
        }
        guard Prefs.on("ridge") else { return nil }
        let from = Int(Prefs.number("ridgeStart")), to = Int(Prefs.number("ridgeEnd"))
        let early = Calendar.current.component(.hour, from: Date()) < from
        var goal: String?
        if Prefs.on("flag"), let p = model.podium, p.goal > 0, p.hours >= p.goal { goal = "\(p.goal.formatted()) hours" }
        return RidgeLine(done: dayProgress(Date(), from: from, to: to) ?? (early ? 0 : 1), marks: model.events, color: Prefs.text("ridgeColor"),
                         climber: Prefs.on("climber"), lamp: scenery(locked: false).sky != .day, flag: goal)
    }

    /// Makes everything on screen match the settings and the moment. Safe to call often: unchanged parts do nothing.
    private func apply() {
        if city != Prefs.text("city") { city = Prefs.text("city"); slowRead = .distantPast }
        time.setLocalizedDateFormatFromTemplate((Prefs.on("clock24") ? "HHmm" : "hmm") + (Prefs.on("clockSeconds") ? "ss" : ""))
        let hours = time.string(from: Date()).trimmingCharacters(in: .letters.union(.whitespaces)), today = day.string(from: Date())
        AppleDesktop.allCases.forEach { $0.set(Prefs.on($0.rawValue)) }
        snapper.match()
        installer.match(folder: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
        key(2, kVK_ANSI_N, Prefs.on("notch") && Prefs.on("notchKey")) { [weak self] in self?.notch.toggle() }
        key(3, kVK_ANSI_M, Prefs.on("micKey")) { [weak self] in self?.notch.flipMic() }
        let desktop = scenery(locked: false), still = isStill, line = ridge
        for wall in walls {
            wall.setFade(Prefs.on("fade"))
            wall.stage.show(desktop)
            wall.stage.setClock(hours, today)
            wall.stage.setRidge(line)
            wall.stage.setPaused(still || !wall.occlusionState.contains(.visible))
        }
        if away.isShown {
            let locked = scenery(locked: true)
            for stage in away.stages {
                stage.show(locked)
                stage.setClock(hours, today)
            }
        }
        let hide = focusing && Prefs.on("focusHides")
        show("podium", Prefs.on("podium") && !hide)
        show("closet", Prefs.on("closet") && !hide)
        show("wave", (Prefs.on("vantage") || Prefs.on("media")) && !focusing)
        show("focus", focusing)
        let look = ["dockExtras", "dockAway", "dockClear"].map(Prefs.on)
        if hide || !Prefs.on("dock") { dock.hide() } else if !dock.isShown || look != dockLook { placeWidgets() }
        dockLook = look
        if Prefs.on("lockPicture") {
            var plain = scenery(locked: true) // Apple draws its own clock over this one
            plain.clock = nil
            plain.snow = 0 // falling snow has no still picture
            plain.storm = false
            LockPicture.match(plain)
        } else { LockPicture.restore() }
    }

    /// A Control Option shortcut that follows its setting.
    private func key(_ id: UInt32, _ code: Int, _ on: Bool, _ action: @escaping () -> Void) {
        guard on != keysOn.contains(id) else { return }
        if on { keysOn.insert(id); HotKeys.set(id, code, controlKey | optionKey, action) } else { keysOn.remove(id); HotKeys.clear(id) }
    }

    private func show(_ name: String, _ on: Bool) {
        guard let panel = panels[name], panel.isVisible != on else { return }
        if on { panel.orderFront(nil) } else { panel.orderOut(nil) }
    }

    /// Still when the battery matters or the person has asked macOS for less motion.
    private var isStill: Bool {
        if testing { return false }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled { return true }
        guard Prefs.on("pauseOnBattery"), let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return source as String == "Battery Power"
    }

    @objc private func layOut() {
        walls.forEach { $0.close() }
        walls = NSScreen.screens.map { WallpaperWindow(screen: $0) }
        placeWidgets()
        notch.layOut()
        apply()
    }

    private func placeWidgets() {
        dock.refresh()
        guard let area = NSScreen.screens.first?.visibleFrame else { return }
        let low = area.minY + 28 + (Prefs.on("dock") ? dock.lift : 0)
        for (name, frame) in ["podium": NSRect(x: area.minX + 40, y: low, width: 340, height: 320),
                              "closet": NSRect(x: area.maxX - 440, y: low, width: 400, height: 240),
                              "wave": NSRect(x: area.midX - 160, y: area.minY + 88, width: 320, height: 110),
                              "focus": NSRect(x: area.midX - 300, y: area.minY + 96, width: 600, height: 90)] where panels[name]?.frame != frame {
            panels[name]?.setFrame(frame, display: true)
        }
    }

    // MARK: Menu bar

    private func addStatusItem() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(size: NSSize(width: 18, height: 14), flipped: true) { _ in
            let line = NSBezierPath()
            line.move(to: NSPoint(x: 1, y: 12.5))
            for (x, y) in [(7, 3), (10.2, 8), (12, 5.5), (17, 12.5)] { line.line(to: NSPoint(x: x, y: y)) }
            line.lineWidth = 1.4
            line.lineJoinStyle = .round
            line.lineCapStyle = .round
            NSColor.black.setStroke()
            line.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Ridgeline"
        status.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
    }

    /// Never seen, but Command-C, V, X, A and Z only work in text boxes when a menu holds them.
    private func addEditMenu() {
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector((action)), keyEquivalent: key)
        }
        let main = NSMenu()
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, on: Bool = false, value: String? = nil) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = on ? .on : .off
            item.representedObject = value
        }
        for wall in Wall.allCases { add(wall.rawValue, #selector(pickWall), on: wall.rawValue == Prefs.text("wall"), value: wall.rawValue) }
        menu.addItem(.separator())
        add("Day on the Ridge", #selector(flip), on: Prefs.on("ridge"), value: "ridge")
        add("Clock on the Desktop", #selector(flip), on: Prefs.on("clockDesktop"), value: "clockDesktop")
        add("Show Lock Screen Clock", #selector(showAway))
        add("Open Launcher  ⌃⌥Space", #selector(openLauncher))
        add("Clean the Keyboard…", #selector(cleanKeys))
        menu.addItem(.separator())
        if let version = updater.ready { add("Restart to Update to \(version)", #selector(restartToUpdate)) }
        add("Settings…", #selector(openSettings))
        add("Open at Login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Ridgeline", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @objc private func pickWall(_ item: NSMenuItem) {
        guard let name = item.representedObject as? String else { return }
        if name == Wall.photo.rawValue, !FileManager.default.fileExists(atPath: Pictures.ownPhoto.path) { return choosePhoto() }
        Prefs.store.set(name, forKey: "wall")
    }

    @objc private func flip(_ item: NSMenuItem) {
        guard let key = item.representedObject as? String else { return }
        Prefs.store.set(!Prefs.on(key), forKey: key)
    }

    @objc private func showAway() {
        away.show()
        apply()
    }

    @objc private func restartToUpdate() {
        updater.reopens = true
        NSApp.terminate(nil)
    }

    @objc private func cleanKeys() { clean.start() }

    @objc private func openLauncher() { launcher.toggle() }

    @objc private func openSettings() {
        if settings == nil {
            let named = CommandLine.arguments.firstIndex(of: "--page").flatMap { CommandLine.arguments.dropFirst($0 + 1).first }
            let view = SettingsView(page: named.flatMap(SettingsPage.init) ?? .sky, updater: updater, look: { [weak self] in self?.preview($0) ?? (Scenery(), nil) },
                                    restart: { [weak self] in self?.restartToUpdate() },
                                    choosePhoto: { [weak self] in self?.choosePhoto() }, showLock: { [weak self] in self?.showAway() })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Ridgeline Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.backgroundColor = NSColor(hex: "#10151d")
            window.appearance = NSAppearance(named: .darkAqua)
            window.isReleasedWhenClosed = false
            window.setContentSize(SettingsView.size)
            window.center()
            settings = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    /// What the picture at the top of a settings page shows.
    private func preview(_ page: SettingsPage) -> (Scenery, RidgeLine?) {
        var picture = scenery(locked: page == .lock)
        picture.focus = page == .focus && Prefs.on("focusSky")
        picture.clock = page == .clock || page == .lock ? .chosen : nil
        let sample: [RidgeLine.Mark] = [.init(at: 0.32, title: "Class", time: "12:10 PM"), .init(at: 0.53, title: "Debate practice", time: "3:30 PM"), .init(at: 0.72, title: "Dinner", time: "6:30 PM")]
        switch page {
        case .focus: return (picture, RidgeLine(done: 0.6, color: "#f1ecff", glow: "#b9a5ff", climber: Prefs.on("climber"), lamp: true, solid: true))
        case .ridge: return (picture, Prefs.on("ridge") ? RidgeLine(done: 0.6, marks: Prefs.on("ridgeEvents") ? (model.events.isEmpty ? sample : model.events) : [], color: Prefs.text("ridgeColor"),
                                                                                   climber: Prefs.on("climber"), lamp: picture.sky != .day) : nil)
        default: return (picture, nil)
        }
    }

    private func choosePhoto() {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.image]
        NSApp.activate(ignoringOtherApps: true)
        guard open.runModal() == .OK, let url = open.url else { return }
        do {
            try Pictures.saveOwnPhoto(url)
            photoVersion += 1
            Prefs.store.set(Wall.photo.rawValue, forKey: "wall")
        } catch { NSAlert(error: error).runModal() }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
}

import AppKit
import IOKit.ps
import RidgelineCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import VantageCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = Model(), media = Media(), away = Away(), lockClock = LockClock(), updater = Updater(), snapper = Snapper(), voice = Voice(), clean = Clean(), campsite = Campsite()
    private let edge = Edge(), clips = Clips(), switcher = Switcher(), sheet = Sheet(), mixer = Mixer(), health = Health(), awake = Awake(), notices = Notices(), wheel = Wheel(), blocker = Blocker(), appLock = AppLock(), safeQuit = SafeQuit(), tidy = Tidy()
    private let emoji = Emoji(), snippets = Snippets(), wheelWay = WheelWay(), side = Side(), startup = Startup(), drowse = Drowse(), lastWindow = LastWindow(), remover = Remover()
    private let dimmer = Dimmer(), keyList = KeyList(), parking = Parking(), stickies = Stickies(), longJobs = LongJobs(), sweep = Sweep(), tourPlace = TourPlace(), captions = Captions(), night = NightCheck()
    private var levelKeys: LevelKeys!, dayBar: DayBar!, news: News!, finished: Int?
    private lazy var noticeCenter = Corner(look: { .black }) { [notices, model] corner in AnyView(CenterView(center: corner, notices: notices, model: model)) }
    private lazy var controls = Corner(look: { Prefs.on("clearControls") ? .clear : .fade }) { [weak self] corner in
        guard let self else { return AnyView(EmptyView()) }
        return AnyView(ControlsView(corner: corner, mixer: mixer, mic: notch.mic, awake: awake, media: media) { [weak self] act in corner.close(); self?.run(act) })
    }
    private var notch: Notch!, home: HomeScreen!, installer: Installer!
    private var walls: [WallpaperWindow] = [], panels: [String: NSPanel] = [:]
    private var dockLook: [Bool] = []
    private var dock: Dock!, launcher: Launcher!, status: NSStatusItem!, settings: NSWindow?
    private var slowRead = Date.distantPast, dayRead = Date.distantPast, city = "", photoVersion = 0
    private let testing = CommandLine.arguments.contains("--test") // for the build's own check: always moves, never asks for the calendar
    private let time = DateFormatter(), day = DateFormatter()

    func applicationDidFinishLaunching(_: Notification) {
        Prefs.store.register(defaults: Prefs.start)
        // Panels that came with 0.5 join the ones someone had already picked, once.
        if Prefs.store.object(forKey: "notchPanels") != nil, !Prefs.on("panels5") { Prefs.store.set(Prefs.text("notchPanels") + ",Updates,Translate,Scores,Wi-Fi,Phone", forKey: "notchPanels") }
        Prefs.store.set(true, forKey: "panels5")
        if let had = Prefs.store.string(forKey: "notchPanels"), !Prefs.on("panels7") { // and the ones from 0.7
            let new = ["Day", "To do", "Timer", "Claude"].filter { !had.split(separator: ",").contains(Substring($0)) }
            Prefs.store.set((had.split(separator: ",").map(String.init) + new).joined(separator: ","), forKey: "notchPanels")
        }
        Prefs.store.set(true, forKey: "panels7")
        if Prefs.store.object(forKey: "notchPanels") != nil, !Prefs.on("panelsDue"), !Prefs.text("notchPanels").contains("Due") { Prefs.store.set(Prefs.text("notchPanels") + ",Due", forKey: "notchPanels") }
        Prefs.store.set(true, forKey: "panelsDue")
        if Prefs.store.object(forKey: "fade") as? Bool == false { Prefs.store.set("Clear", forKey: "barLook"); Prefs.store.removeObject(forKey: "fade") } // what it was called before 0.4
        if Prefs.text("wheelActs").contains("App widgets") { Prefs.store.set(Prefs.text("wheelActs").replacingOccurrences(of: "App widgets", with: Act.board.rawValue), forKey: "wheelActs") } // what it was called before 0.7
        day.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        // The desktop comes first. Everything else waits until it's on screen.
        walls = NSScreen.screens.map { WallpaperWindow(screen: $0) }
        paint()
        walls.forEach { $0.orderFront(nil) }
        CATransaction.flush()
        DispatchQueue.main.async { self.furnish() }
    }

    /// The rest of Ridgeline, once the desktop can be seen.
    private func furnish() {
        panels = ["focus": desktopPanel(FocusWidget(model: model))]
        panels["focus"]?.ignoresMouseEvents = true
        dock = Dock()
        launcher = Launcher()
        notch = Notch(model: model, media: media, voice: voice)
        home = HomeScreen(model: model, media: media, voice: voice, notices: notices, notch: notch)
        home.lift = { [weak self] in self.flatMap { Prefs.on("dock") ? $0.dock.lift : 0 } ?? 0 }
        home.cover = { [weak self] on in
            guard let self else { return }
            if on { self.sheet.close(); self.notch.close(); self.campsite.zoom(false) }
            self.walls.forEach { $0.level = NSWindow.Level(rawValue: on ? 1 : Int(CGWindowLevelForKey(.desktopWindow))) }
            self.dock.floor = on ? NSWindow.Level(rawValue: 2) : desktopLevel
        }
        Files.say = { [weak self] in self?.notch.say($0, $1, $2) }
        Files.onHold { [weak self] in self?.notch.hold($0); self?.notch.show(.files) }
        snapper.say = { [weak self] in self?.notch.say($0, $1, $2) }
        notch.settings = { [weak self] in AnyView(self.map { $0.settingsView($0.notch.page, inNotch: true) }) }
        addVoice()
        campsite.files = { [weak self] in self?.notch.files ?? [] }
        campsite.hold = { [weak self] in self?.notch.hold($0); self?.notch.say($0.count == 1 ? "\($0[0].lastPathComponent) is in the tent" : "\($0.count) files are in the tent") }
        campsite.moved = { [weak self] in self?.somethingChanged() }
        campsite.open = { [weak self] in self?.notch.show(.files) }
        installer = Installer { [weak self] in self?.notch.say($0, $1, $2) }
        parking.say = { [weak self] in self?.notch.say($0, $1, $2) }
        snapper.park = { [weak self] in self?.parking.park($0, home: $1) }
        longJobs.say = { [weak self] in self?.notch.say($0, $1, $2) }
        dimmer.dockTop = { [weak self] in self.flatMap { me in me.dock.isShown ? (NSScreen.screens.first?.visibleFrame.minY ?? 0) + me.dock.lift + 8 : nil } ?? 0 }
        sweep.hold = { [weak self] in self?.notch.hold($0) }
        sweep.drop = { [weak self] in self?.notch.drop($0) }
        notch.report = { [weak self] in self?.run(.report) }
        notch.claude.changed = { [weak self] in self?.notch.claudeAsks() }
        notch.claude.finished = { [weak self] words, project, app in
            let said = words.count > 46 ? words.prefix(45) + "…" : Substring(words)
            guard app?.isActive != true else { return } // you're looking at it
            self?.notch.say("Claude is finished", app == nil ? nil : "Open", note: said.isEmpty ? project : String(said), icon: "Claude") { app?.activate() }
        }
        addStatusItem()
        addEditMenu()
        Due.shared.say = { [weak self] in self?.notch.say($0, "Show", note: $1, icon: "calendar.badge.exclamationmark", $2) }
        Due.shared.open = { [weak self] in self?.notch.show(.due) }
        Due.shared.connect = { [weak self] in Due.connecting = true; self?.showSettings(.notch) }
        levelKeys = LevelKeys { [weak self] in self?.notch.show($0) }
        dayBar = DayBar { [weak self] in self?.run(.notices) } switches: { [weak self] in self?.run(.controls) }
        BarIcons.hold = { [weak self] in self?.notch.held = $0 }
        news = News(model: model)
        news.say = { [weak self] in self?.notch.say($0, $1, $2) }
        notices.say = { [weak self] in self?.notch.say($0, $1, $2); self?.walls.forEach { $0.stage.hear() } }
        notices.reply = { [weak self] text in
            self?.notch.ask("Reply to \(text.who)", "Send") { line in
                let sent = await Library.reply(line, to: text.guid)
                self?.notch.answered()
                if sent { self?.notch.say("Sent to \(text.who)") } else {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(line, forType: .string)
                    self?.notch.say("Messages didn't take it. Your words are copied", "Open") { Library.open(text) }
                }
            }
        }
        sheet.opening = { [weak self] in self?.notch.close() }
        notch.opened = { [weak self] in self?.sheet.close() }
        notch.phone.say = { [weak self] in self?.notch.say($0, $1, $2) }
        notch.updates.say = { [weak self] in self?.notch.say($0, $1, $2) }
        notch.updates.install = { [weak self] in self?.installer.install($0) }
        notch.updates.open = { [weak self] in self?.notch.show(.updates) }
        drowse.say = { [weak self] in self?.notch.say($0, $1, $2) }
        emoji.say = { [weak self] in self?.notch.say($0) }
        clips.say = { [weak self] in self?.notch.say($0) }
        captions.say = { [weak self] in self?.notch.say($0) }
        blocker.say = { [weak self] in self?.notch.say($0) }
        safeQuit.say = { [weak self] in self?.notch.say($0) }
        wheel.run = { [weak self] in self?.run($0) }
        notch.launcher = launcher
        launcher.notch = ({ [weak self] in self?.notch.show(.find) }, { [weak self] in if self?.notch.open == .find { self?.notch.close() } })
        launcher.changed = { [weak self] in self?.notch.found() }
        night.downloads = { [weak self] in self?.news.running ?? [] }
        night.taken = { [weak self] in self.map { $0.notch.mic.inUse || !$0.sheet.showing.isEmpty || $0.notch.open != nil } ?? true }
        night.open = { [weak self] in if let self, self.sheet.showing != "night" { self.sheet.toggle("night", .whole) { NightView(night: self.night) } } }
        night.close = { [weak self] in if self?.sheet.showing == "night" { self?.sheet.close() } }
        launcher.act = { [weak self] in self?.run($0) }
        launcher.events = { [weak self] in self?.model.later() ?? [] }
        Shortcuts.shared.changed = { [weak self] in self?.apply() }
        Shortcuts.shared.say = { [weak self] words, id in self?.notch.say(words, "Change") { self?.showSettings(Shortcuts.page(id)) } }
        if !testing || CommandLine.arguments.contains("--lifeline") { Lifeline.hold() }
        if AppleDock.hidden { AppleDock.hide() }
        city = Prefs.text("city")
        placeWidgets()
        notch.layOut()
        apply()

        let center = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(layOut), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(somethingChanged), name: UserDefaults.didChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(somethingChanged), name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        center.addObserver(self, selector: #selector(somethingChanged), name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.addObserver(self, selector: #selector(somethingChanged), name: .powerChanged, object: nil)
        workspace.addObserver(self, selector: #selector(somethingChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] { workspace.addObserver(self, selector: #selector(frontChanged), name: name, object: nil) }
        workspace.addObserver(self, selector: #selector(appsChanged), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(appsChanged), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        func app(_ note: Notification) -> NSRunningApplication? { note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in MainActor.assumeIsolated { if let one = app(note) { if one.bundleIdentifier == "com.apple.finder" { Files.match(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Files.match() } }; self?.blocker.came(one); self?.appLock.came(one); self?.drowse.came(one) } } }
        }
        workspace.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] note in MainActor.assumeIsolated { if let one = app(note) { self?.appLock.went(one); self?.drowse.went(one) } } }
        workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in MainActor.assumeIsolated { if let one = app(note) { self?.appLock.quit(one) } } }
        workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { Night.refresh(); self?.night.wake() } }
        center.addObserver(forName: .powerChanged, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.edge.power() } }
        edge.power()
        if let source = IOPSNotificationCreateRunLoopSource({ _ in
            NotificationCenter.default.post(name: .powerChanged, object: nil)
        }, nil)?.takeRetainedValue() { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.away.close(); self?.lockClock.show(); self?.apply() } }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.lockClock.hide(); self?.apply(); if Prefs.on("flight"), !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { self?.walls.forEach { $0.stage.arrive() } } } }
        Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        let wild = Timer.scheduledTimer(withTimeInterval: 1200, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.wildlife() } }
        wild.tolerance = 600 // so it's a surprise
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in MainActor.assumeIsolated { self?.gaze() } }
        tick()
        showNews()
        askForPermissions()
        Shortcuts.shared.lookAgain()
        // `Ridgeline --show lock`, `settings` or `launcher` opens straight to that.
        if let at = CommandLine.arguments.firstIndex(of: "--show"), CommandLine.arguments.indices.contains(at + 1) {
            switch CommandLine.arguments[at + 1] {
            case "lock": showAway()
            case "settings": openSettings()
            case "files": Files.open(CommandLine.arguments.indices.contains(at + 2) ? URL(fileURLWithPath: CommandLine.arguments[at + 2]) : nil)
            case "launcher": openLauncher(); if CommandLine.arguments.indices.contains(at + 2) { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.launcher.query = CommandLine.arguments[at + 2] } }
            case "hidebar": Task { // and this
                let bar = BarIcons()
                @MainActor func say(_ when: String) { NSLog("\(when): \(bar.all.map { "\($0.name)\(BarIcons.isHidden($0) ? " hidden" : "")" })") }
                @MainActor func wait() async { while bar.moving { try? await Task.sleep(for: .seconds(0.5)) }; try? await Task.sleep(for: .seconds(1)) }
                await bar.look(); say("bar before")
                guard let one = bar.all.first(where: { $0.name == CommandLine.arguments.last }) else { return NSLog("that icon WAS NOT there") }
                bar.hide(one.id, true); await wait(); say("bar after hiding")
                if let now = bar.all.first(where: { $0.id == one.id }), !BarIcons.isHidden(now) { NSLog("the icon WAS NOT hidden") }
                try? await Task.sleep(for: .seconds(5))
                bar.hide(one.id, false); await wait(); say("bar after showing")
                if bar.all.first(where: { $0.id == one.id }).map(BarIcons.isHidden) != false { NSLog("the icon DID NOT come back") }
            }
            case "movebar": Task { // for the build's own check
                let bar = BarIcons()
                await bar.look()
                NSLog("menu bar: \(bar.icons.map(\.name))")
                bar.move(0, to: bar.icons.count - 1)
                try? await Task.sleep(for: .seconds(3))
                NSLog("menu bar after moving the first to the end: \(bar.icons.map(\.name)) \(bar.said)")
            }
            case "talk": DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.voice.talk.land(CommandLine.arguments[at + 2]) } // for the build's own check
            case "gmail": DispatchQueue.main.asyncAfter(deadline: .now() + 6) { Due.shared.connect() } // and this
            case "clean": cleanKeys()
            case "captions": captions.demo(URL(fileURLWithPath: CommandLine.arguments[at + 2]))
            case "hold": DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.keyList.demo() }
            case "pull": for step in 1...40 { DispatchQueue.main.asyncAfter(deadline: .now() + 6 + Double(step) / 20) { self.notch.pull(Double(step) * 3.2) } }; DispatchQueue.main.asyncAfter(deadline: .now() + 11) { self.notch.letGo() }
            case "arrive": DispatchQueue.main.asyncAfter(deadline: .now() + 8.2) { self.walls.forEach { $0.stage.arrive() } }
            case "flare": DispatchQueue.main.asyncAfter(deadline: .now() + 6) { Outside.fuel = 0.12; self.walls.forEach { $0.stage.feed(flare: false) } }
            case "claude": _ = ClaudeHooks.set(true); notch.claude.match()
            case "park": DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.parking.parkFront() }
            case "capture": DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.notch.capture() }
            case "drop": DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.notch.drag(.air) }
            case "side": side.held = true; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.side.show() }
            case "walk": Walk.shared.demo(.accessibility)
            case "zoom":
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.campsite.zoom(true) }
                if let who = CommandLine.arguments.firstIndex(of: "--visitor") { DispatchQueue.main.asyncAfter(deadline: .now() + 11) { self.walls.first?.stage.drop(by: CommandLine.arguments[who + 1]) } }
            case "convert": notch.convert(CommandLine.arguments.dropFirst(at + 3).map { URL(fileURLWithPath: $0) }, to: CommandLine.arguments[at + 2]) // for the build's own check
            case "charge": DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.edge.charge(47) } // these are for the build's own check
            case "low": DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.edge.low(9) }
            case "levels": for wait in [6.0, 7, 8, 9] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self.notch.show(Notch.Level(bright: wait == 9, part: 0.62, off: false)) } }
            case "switcher": DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.switcher.demo() }
            case "wheel": DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.wheel.demo() }
            case let animal where animal == "eagle" || animal == "goat": DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.walls.forEach { $0.stage.visit(animal == "eagle" ? .eagle : .goat) } }
            case "star": DispatchQueue.main.asyncAfter(deadline: .now() + 8.5) { self.walls.forEach { $0.stage.shoot() } }
            case let name where Act(rawValue: name) != nil: DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.run(Act(rawValue: name)!) }
            case let name: if let panel = Notch.Panel(rawValue: name) { notch.show(panel) }
            }
        }
    }

    func applicationWillTerminate(_: Notification) {
        guard notch != nil else { return }
        parking.empty()
        notch.claude.stop()
        updater.install()
        drowse.wakeAll()
        switcher.giveBack()
        mixer.stop()
        captions.stop()
        Night.set(0)
        if notch.mic.muted { notch.mic.set(false) }
        AppleDock.restore(forget: false)
        LockPicture.restore()
        Takeover.giveBack()
        AppleDesktop.allCases.forEach { $0.set(false) }
    }

    // MARK: Keeping up

    @objc private func tick() {
        let now = Date()
        if Front.look() { apply() }
        if now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) < 1 { notch.makeRoom() }
        captions.match() // a full-screen video is what they're for
        if Front.quiet { return notch.tick() } // only the timer you started carries on
        model.readPodium()
        if now.timeIntervalSince(slowRead) > 1800 {
            slowRead = now
            Task { await model.readWeather(); await model.readCloset(); apply() }
            if Prefs.on("autoUpdate") { Task { await updater.check() } }
        }
        if now.timeIntervalSince(dayRead) > 60 {
            dayRead = now
            model.readPodium(always: true) // the days left and this week's hours move on without a save
            Task { await model.readDay(); await model.readPeek(); rainComing() }
        }
        if !lockClock.stages.isEmpty, !LockClock.locked { lockClock.hide() } // in case macOS never said it was unlocked
        if Prefs.on("away"), !away.isShown, lockClock.stages.isEmpty, !focusing, Away.idleSeconds > Prefs.number("awayMinutes") * 60 { showAway() }
        longJobs.tick()
        notch.tick()
        notch.phone.match()
        drowse.tick()
        lastWindow.tick()
        Files.match()
        notices.tick()
        news.tick()
        night.tick()
        Due.shared.tick()
        notch.loading(news.load)
        blocker.match(focusing: model.podium?.focusStart != nil)
        appLock.tick()
        if !mixer.levels.isEmpty, Int(now.timeIntervalSinceReferenceDate) % 2 == 0 { mixer.look() }
        if let done = model.podium?.finished {
            if let finished, done > finished, Prefs.on("star") { walls.forEach { $0.stage.shoot() } }
            finished = done
        }
        apply()
    }

    /// Settings, power and window notices can arrive on any thread.
    @objc nonisolated private func somethingChanged() { Task { @MainActor in apply() } }
    /// The new app's menus take a moment to come up.
    @objc private func frontChanged() {
        for wait in [0.1, 0.7] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in if Front.look() { self?.apply() }; self?.notch.makeRoom() } }
    }
    @objc private func appsChanged() {
        if !campsite.isNear { placeWidgets() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Shortcuts.shared.lookAgain() } // once it has taken its shortcuts
    }

    /// Eagles keep to clear daylight. Goats don't mind.
    private func wildlife() {
        guard Prefs.on("wildlife"), !testing else { return }
        let now = scenery(locked: false), clear = now.sky != .night && now.rain == 0 && now.snow == 0
        let animal = clear ? Stage.Animal.allCases.randomElement()! : .goat
        walls.filter { $0.occlusionState.contains(.visible) }.forEach { $0.stage.visit(animal) }
    }

    private var focusing: Bool { Prefs.on("focus") && model.podium?.focusStart != nil }

    private func scenery(locked: Bool) -> Scenery {
        let now = Date(), middle = Calendar.current.startOfDay(for: now)
        let rise = model.weather?.sunrise ?? middle.addingTimeInterval(7 * 3600), set = model.weather?.sunset ?? middle.addingTimeInterval(18 * 3600)
        let snowing = Prefs.text("snow") == "Always" || (Prefs.text("snow") == "When it snows" && isSnow(model.weather?.code ?? 0))
        let aurora = Prefs.text("aurora"), weather = rain(model.weather?.code ?? 0), wet = Prefs.text("rain")
        let lit = !locked && focusing && Prefs.text("focusLook") == "Northern lights"
        let raining = !snowing && (wet == "Always" || wet == "Always, with lightning" || (wet == "When it rains" && weather.falling))
        return Scenery(wall: Wall(rawValue: Prefs.text("wall")) ?? .mountain, peak: Peak(rawValue: Prefs.text("peak")) ?? .first, sky: Sky(rawValue: Prefs.text("sky")) ?? sky(at: now, sunrise: rise, sunset: set),
                       focus: !locked && focusing && Prefs.on("focusSky"), stars: Prefs.on("stars"), moon: Prefs.on("moon"), mist: Prefs.on("mist"),
                       aurora: lit || aurora == "Every night" || (locked && aurora.hasPrefix("On the lock")), snow: snowing ? Prefs.number("snowAmount") : 0,
                       rain: raining ? 0.5 : 0, storm: wet == "Always, with lightning" || (wet == "When it rains" && weather.thunder),
                       season: locked || focusing ? nil : dressed(now),
                       phase: Prefs.on("moonPhase") ? (moonPhase(now) * 60).rounded() / 60 : 0.5,
                       clock: locked || (Prefs.on("clockDesktop") && !focusing) ? .chosen : nil, photoVersion: photoVersion,
                       heaven: Prefs.on("realStars") ? NightSky.Spot(lat: model.here?.lat ?? 40, lon: model.here?.lon ?? Double(TimeZone.current.secondsFromGMT()) / 240) : nil, // the time zone is a fair guess
                       clear: 1 - ((model.weather?.cloud ?? 0) * 8.5).rounded() / 10, lastLight: Prefs.on("lastLight"), wind: Prefs.on("wind") ? (Outside.wind * 10).rounded() / 10 : 0)
    }

    /// How far the last light has climbed, while the sun goes down. A sky you picked yourself has no sunset.
    private var light: Double? {
        guard Prefs.on("lastLight") else { return nil }
        if let at = CommandLine.arguments.firstIndex(of: "--light") { return Double(CommandLine.arguments[at + 1]) }
        guard !testing, Prefs.text("sky") == Prefs.followSun, let set = model.weather?.sunset else { return nil }
        return RidgelineCore.lastLight(Date(), sunset: set)
    }

    private var fuelled: Bool? // whether the charger was in
    /// Brings what's drawn on the mountain up to date with the wind, the sun and the battery.
    private func lookOutside() {
        Outside.wind = CommandLine.arguments.firstIndex(of: "--wind").flatMap { Double(CommandLine.arguments[$0 + 1]) } ?? (Prefs.on("wind") ? gust(model.weather?.wind ?? 0) : 0)
        Outside.south = (model.here?.lat ?? 40) < 0
        Outside.cold = CommandLine.arguments.contains("--cold") || (model.peek?.now ?? 60) < 28
        Outside.evening = light.map(Outside.color)
        for wall in walls { wall.stage.turn(Date(), light: light) }
        guard CommandLine.arguments.last != "flare" else { return }
        let battery = Prefs.on("fireBattery") ? Battery.now : nil, fuel = Double(battery?.percent ?? 100) / 100, plugged = battery?.plugged ?? true
        let flare = plugged && fuelled == false
        guard flare || fuel != Outside.fuel || fuelled == nil else { return fuelled = plugged }
        fuelled = plugged
        Outside.fuel = fuel
        walls.forEach { $0.stage.feed(flare: flare) }
    }

    private var gazed = Date.distantPast
    /// Names the constellation under the pointer, on open desktop only.
    private func gaze() {
        guard Prefs.on("realStars"), !Front.quiet, Date().timeIntervalSince(gazed) > 0.08 else { return }
        gazed = Date()
        let at = NSEvent.mouseLocation
        for wall in walls {
            var open = wall.frame.contains(at)
            if open {
                let top = NSWindow.windowNumber(at: at, belowWindowWithWindowNumber: 0)
                let about = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(max(top, 0))) as? [[String: Any]])?.first
                open = top <= 0 || (about?[kCGWindowLayer as String] as? Int ?? 0) < 0
            }
            wall.stage.look(open ? CGPoint(x: at.x - wall.frame.minX, y: at.y - wall.frame.minY) : nil)
        }
    }

    private func dressed(_ now: Date) -> Season? {
        if testing { return CommandLine.arguments.firstIndex(of: "--season").flatMap { Season(rawValue: CommandLine.arguments[$0 + 1]) } }
        return season(now).flatMap { Prefs.on($0.key) ? $0 : nil }
    }

    private var rainTold = Date.distantPast
    private func rainComing() {
        guard Prefs.on("sayRain"), let news = model.peek?.news(), news.starts, news.minutes <= 45, Date().timeIntervalSince(rainTold) > 7200 else { return }
        rainTold = Date()
        notch.say(news.words)
    }

    private var trail: Bool { !Prefs.on("climber") || Prefs.on("trail") } // without a climber the line is all there is

    private var ridge: RidgeLine? {
        if focusing, let start = model.podium?.focusStart {
            return RidgeLine(done: Date().timeIntervalSince(start) / (max(Prefs.number("focusMinutes"), 1) * 60), color: "#f1ecff", glow: "#b9a5ff",
                             climber: Prefs.on("climber"), lamp: true, solid: true)
        }
        guard Prefs.on("ridge") else { return nil }
        let from = Int(Prefs.number("ridgeStart")), to = Int(Prefs.number("ridgeEnd"))
        var goal: String?
        if Prefs.on("flag"), let p = model.podium, p.goal > 0, p.hours >= p.goal { goal = "\(p.goal.formatted()) hours" }
        let pace = Prefs.on("climber") ? Pace(rawValue: Prefs.text("climbPace")) ?? .day : .day
        return RidgeLine(done: climbed(Date(), pace: pace, from: from, to: to), marks: pace == .day ? model.events : [], color: Prefs.text("ridgeColor"), // events belong to today's hours
                         climber: Prefs.on("climber"), lamp: scenery(locked: false).sky != .day, trail: trail, wind: (Outside.wind * 10).rounded() / 10, cold: Outside.cold, flag: goal)
    }

    /// Fog for the first 15 minutes after the Mac is first used in the morning.
    private var foggy: Bool {
        guard Prefs.on("fog"), !focusing else { return false }
        if testing { return CommandLine.arguments.contains("fog") && Date().timeIntervalSince(opened) < 11 }
        let now = Date(), start = Date(timeIntervalSinceReferenceDate: Prefs.number("fogStart"))
        if Calendar.current.isDate(start, inSameDayAs: now) { return now.timeIntervalSince(start) < 900 }
        guard (5..<12).contains(Calendar.current.component(.hour, from: now)), Away.idleSeconds < 60 else { return false }
        Prefs.store.set(now.timeIntervalSinceReferenceDate, forKey: "fogStart")
        return true
    }
    private let opened = Date()

    /// Once, the first time a new version runs. A Mac that never had Ridgeline gets the tour instead.
    private func showNews() {
        let last = Prefs.store.string(forKey: "lastVersion")
        guard last != Updater.current else { return }
        Prefs.store.set(Updater.current, forKey: "lastVersion")
        guard last != nil || Prefs.on("toured") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in if self?.sheet.showing == "" { self?.run(.news) } }
    }

    /// Takes you to each settings page that still needs you, then says if Vantage doesn't know you yet.
    private func askForPermissions() {
        guard !testing else { return }
        let walk = Walk.shared
        walk.turned = { [weak self] page in
            if page == .location { self?.slowRead = .distantPast }
            if page == .calendar { Model.calendar.reset(); self?.dayRead = .distantPast }
        }
        walk.finished = { [weak self] in
            walk.finished = {}
            guard let self, self.voice.assistantOn, self.voice.assistant.isUnsure else { return }
            self.notch.say("Vantage doesn't know your voice yet", "Teach it") { [weak self] in self?.showSettings(.voice) }
        }
        @MainActor func begin() { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if self?.sheet.showing == "news" { begin() } else { walk.beginIfNeeded() } } }
        begin()
        guard !Prefs.on("toured") else { return }
        Prefs.store.set(true, forKey: "toured")
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.notch.say("See what's new in a short tour", "Show Me") { self?.run(.tour) } }
    }

    /// Everything the wheel, the launcher and the shortcuts can do.
    func run(_ act: Act) {
        let close: () -> Void = { [weak self] in self?.sheet.close() }
        switch act {
        case .mic: notch.flipMic()
        case .clips: sheet.toggle("clips", .foot, keys: { [weak self] in self?.clips.key($0, close) ?? false }) { ClipsView(clips: clips, close: close) }
        case .controls: sheet.close(); noticeCenter.close(); controls.toggle()
        case .health: sheet.toggle("health", .whole) { HealthView(health: health, run: { [weak self] act in close(); self?.run(act) }) }
        case .board: home.toggle()
        case .notices: sheet.close(); controls.close(); noticeCenter.toggle()
        case .day: sheet.toggle("day", .corner) { DayView(model: model).padding(EdgeInsets(top: 34, leading: 20, bottom: 20, trailing: 34)) }
        case .left: snapper.press(.leftHalf)
        case .right: snapper.press(.rightHalf)
        case .fill: snapper.press(.maximize)
        case .words: Pickers.words { [weak self] in self?.notch.say($0) }
        case .color: Pickers.color { [weak self] in self?.notch.say($0) }
        case .podium: openApp("Podium")
        case .notes: notch.show(.notes)
        case .timer: notch.show(.timer)
        case .mirror: notch.show(.mirror)
        case .files: notch.show(.files)
        case .warmth:
            let on = !Prefs.on("nightNow")
            Prefs.store.set(on, forKey: "nightNow")
            if on { Prefs.store.set(true, forKey: "night") }
        case .awake: awake.flip(); notch.say(awake.on ? "Staying awake until you turn this off" : "Sleeping as usual again")
        case .clean: cleanKeys()
        case .capture: notch.capture()
        case .emoji: sheet.toggle("emoji", .tall, keys: { [weak self] in self?.emoji.key($0, close) ?? false }) { EmojiView(emoji: emoji, close: close) }
        case .side: side.show()
        case .startup: sheet.toggle("startup", .whole) { StartupView(startup: startup) }
        case .remover: sheet.toggle("remover", .whole) { RemoverView(remover: remover) }
        case .updates: notch.show(.updates)
        case .translate: notch.translate(ScreenActions.selectedText() ?? "")
        case .scores: notch.show(.scores)
        case .wifi: notch.show(.wifi)
        case .phone: notch.show(.phone)
        case .due: notch.show(.due)
        case .talk: voice.assistant.wake()
        case .captions: captions.toggle()
        case .sleep: night.sleep()
        case .lock: showAway()
        case .settings: openSettings()
        case .browse: Files.open()
        case .dim: Prefs.store.set(!Prefs.on("dim"), forKey: "dim")
        case .park: parking.parkFront()
        case .sticky: Prefs.store.set(true, forKey: "stickies"); stickies.match(); stickies.toggle()
        case .sweep: sweep.begin(); sheet.toggle("sweep", .whole, keys: { [weak self] in self?.sweep.key($0) ?? false }) { SweepView(sweep: sweep) }
        case .report: report()
        case .news: sheet.toggle("news", .whole) { NewsView(close: close) }
        case .tour: tourPlace.start(); sheet.toggle("tour", .whole, keys: { [weak self] in self?.tourKey($0) ?? false }) { TourView(run: { [weak self] act in close(); self?.run(act) }, close: close, place: tourPlace) }
        case .shot: NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"))
        }
    }

    private func tourKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 124, 36: if !tourPlace.go(1) { sheet.close() }
        case 123: tourPlace.go(-1)
        default: return false
        }
        return true
    }

    /// The picture is taken first, so it shows what you were looking at and not the question.
    private func report() {
        notch.close()
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            let picture = await Task.detached { Report.picture() }.value
            notch.ask("What went wrong?", "Save") { [weak self] words in
                self?.notch.answered()
                do {
                    let file = try Report.save(words, picture)
                    self?.notch.say("Report saved in Downloads. Drop it in your chat with Claude", "Show") { Files.reveal([file]) }
                } catch { self?.notch.say("The report couldn't be saved") }
            }
        }
    }

    /// The desktop itself.
    @discardableResult private func paint() -> (Scenery, RidgeLine?, String, String) {
        time.setLocalizedDateFormatFromTemplate((Prefs.on("clock24") ? "HHmm" : "hmm") + (Prefs.on("clockSeconds") ? "ss" : ""))
        let hours = time.string(from: Date()).trimmingCharacters(in: .letters.union(.whitespaces)), today = day.string(from: Date())
        let desktop = scenery(locked: false), still = isStill || !(desktop.rain > 0 || desktop.snow > 0) && restsOnBattery, line = ridge // rain and snow keep falling on battery
        let moved = ridgeHeights != desktop.peak.edge
        ridgeHeights = desktop.peak.edge
        let picks = Self.skyKeys.map { "\(Prefs.store.object(forKey: $0) ?? "")" }, seconds = blend(from: lastDesktop, to: desktop, picked: picks != lastPicks)
        (lastPicks, lastDesktop) = (picks, desktop)
        for wall in walls {
            if moved { wall.stage.redraw() }
            wall.setBar(Prefs.text("barLook"))
            wall.stage.show(desktop, over: seconds)
            wall.stage.setClock(hours, today)
            wall.stage.setRidge(line)
            wall.stage.setFog(foggy)
            let seen = wall.occlusionState.contains(.visible) && !Front.quiet
            wall.stage.setPaused(still || !seen)
            wall.rest(!seen)
        }
        return (desktop, line, hours, today)
    }

    /// Makes everything on screen match the settings and the moment. Safe to call often: unchanged parts do nothing.
    private func apply() {
        showStatusItem()
        if city != Prefs.text("city") { city = Prefs.text("city"); slowRead = .distantPast }
        AppleDesktop.allCases.forEach { $0.set(Prefs.on($0.rawValue) && ($0 != .snapDrag || Snapper.allowed && !Snapper.rivalIsOpen)) } // Apple's own edges stay on until Ridgeline can move windows
        Takeover.match(Prefs.on("ownFiles") && (!testing || CommandLine.arguments.contains("--takeover")))
        snapper.match()
        installer.match(folder: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
        let keys = Shortcuts.shared
        keys.match(1, "launcher", true) { [weak self] in self?.openLauncher() }
        keys.match(2, "notch", Prefs.on("notch") && Prefs.on("notchKey")) { [weak self] in self?.notch.toggle() }
        keys.match(3, "mic", Prefs.on("micKey")) { [weak self] in self?.notch.flipMic() }
        keys.match(4, "talk", Prefs.on("voice")) { [weak self] in self?.voice.assistant.wake() }
        keys.match(5, "memo", Prefs.on("voiceMemo"), released: { [weak self] in self?.voice.releaseMemo() }) { [weak self] in self?.voice.holdMemo() }
        keys.match(6, "clips", Prefs.on("clips")) { [weak self] in self?.run(.clips) }
        keys.match(7, "controls", Prefs.on("controlsKey")) { [weak self] in self?.run(.controls) }
        keys.match(8, "health", Prefs.on("healthKey")) { [weak self] in self?.run(.health) }
        keys.match(9, "board", Prefs.on("widgetsKey")) { [weak self] in self?.run(.board) }
        keys.match(10, "notices", Prefs.on("noticesKey")) { [weak self] in self?.run(.notices) }
        keys.match(11, "translate", Prefs.on("translateKey")) { [weak self] in self?.run(.translate) }
        keys.match(12, "capture", Prefs.on("captureKey")) { [weak self] in self?.run(.capture) }
        keys.match(13, "emoji", Prefs.on("emojiKey")) { [weak self] in self?.run(.emoji) }
        keys.match(14, "park", Prefs.on("park") && Prefs.on("parkKey")) { [weak self] in self?.run(.park) }
        keys.match(15, "sticky", Prefs.on("stickies") && Prefs.on("stickyKey")) { [weak self] in self?.run(.sticky) }
        keys.match(20, "captions", Prefs.on("captionKey")) { [weak self] in self?.run(.captions) }
        captions.match()
        dimmer.match()
        keyList.match()
        stickies.match()
        notch.claude.match()
        lookOutside()
        snippets.match()
        wheelWay.match()
        side.match()
        clips.match()
        switcher.match()
        levelKeys.match()
        wheel.match()
        safeQuit.match()
        dayBar.match()
        tidy.match()
        if !testing || CommandLine.arguments.contains("lamps") { Folders.match() }
        let middle = Calendar.current.startOfDay(for: Date())
        Night.match(sunrise: model.weather?.sunrise ?? middle.addingTimeInterval(7 * 3600), sunset: model.weather?.sunset ?? middle.addingTimeInterval(18 * 3600))
        voice.match(quietly: testing || Front.quiet)
        voice.talk.match()
        let (desktop, line, hours, today) = paint()
        campsite.match(walls.first, on: desktop.wall == .mountain && line?.climber == true)
        if away.isShown || !lockClock.stages.isEmpty {
            let locked = scenery(locked: true)
            for stage in away.stages + lockClock.stages {
                stage.show(locked)
                stage.setClock(hours, today)
            }
        }
        let near = campsite.isNear
        home.match(!near, focusing: focusing)
        show("focus", focusing && !near)
        let look = ["dockExtras", "dockAway"].map(Prefs.on) + [Prefs.text("dockIcons") == "Full color"]
        if near || !Prefs.on("dock") { dock.hide() } else if !dock.isShown || look != dockLook { placeWidgets() }
        dockLook = look
        if Prefs.on("lockPicture") {
            var plain = scenery(locked: true) // Apple draws its own clock over this one
            plain.clock = nil
            plain.snow = 0 // falling snow has no still picture
            plain.storm = false
            plain.wind = 0 // or every gust would draw it again
            LockPicture.match(plain)
        } else { LockPicture.restore() }
    }

    private static let skyKeys = ["wall", "peak", "sky", "snow", "rain", "moonPhase", "snowAmount", "aurora", "stars", "moon", "mist", "realStars", "lastLight", "wind", "focus", "focusSky", "focusLook", "city"] + Season.allCases.map(\.key)
    private var lastPicks: [String] = [], lastDesktop: Scenery?
    /// The sun and the weather change slowly, as they do outside. What you pick yourself shows right away.
    private func blend(from old: Scenery?, to new: Scenery, picked: Bool) -> Double {
        if let at = CommandLine.arguments.firstIndex(of: "--blend") { return Double(CommandLine.arguments[at + 1]) ?? 90 }
        guard let old, !picked else { return 1.2 }
        if old.focus != new.focus { return 4 }
        return old.sky != new.sky || (old.rain > 0) != (new.rain > 0) || (old.snow > 0) != (new.snow > 0) ? 90 : 12
    }

    // MARK: Voice

    /// What the assistant asks Ridgeline to do, or to tell it.
    private func addVoice() {
        voice.changed = { [weak self] in MainActor.assumeIsolated { self?.notch.heard() } }
        voice.remind = { [weak self] note in MainActor.assumeIsolated { self?.notch.say(note.title, note.actionName, note.action) } }
        voice.trouble = { [weak self] words in MainActor.assumeIsolated { self?.notch.say(words) } }
        voice.playing = { [weak self] in
            MainActor.assumeIsolated {
                guard let media = self?.media, let track = media.track, track.player != nil else { return nil }
                return Voice.Playing(title: track.title, artist: track.artist, id: media.id, playing: track.playing, changed: media.changed)
            }
        }
        voice.house = { [weak self] order in MainActor.assumeIsolated { self?.answer(order) ?? .no } }
    }

    private func answer(_ order: Order) -> Voice.Answer {
        func power() -> String { Battery.now.map { "Battery is at \($0.percent) percent\($0.charging ? " and charging" : $0.plugged ? " and plugged in" : "")." } ?? "This Mac doesn't have a battery." }
        switch order {
        case .launcher: openLauncher(); return .done("Type an app's name")
        case .battery: return .say(power())
        case .cpu:
            let memory = MacLoad.memory
            return .say("The processor is at \(Int(MacLoad.processor * 100)) percent and memory at \(Int(memory.used / memory.all * 100)). \(power())")
        case .nextEvent:
            guard let next = model.coming.first else { return .say("Nothing else today.") }
            return .say("\(next.title), at \(next.date.formatted(date: .omitted, time: .shortened)).")
        case .weather:
            guard let weather = model.weather, let low = weather.lows.first, let high = weather.highs.first else { return .say("I don't know where you are yet. Set your city in Ridgeline's Sky settings.") }
            let shown = [low, high].map { Int((model.celsius ? ($0 - 32) / 1.8 : $0).rounded()) }
            let sky = isSnow(weather.code) ? "Snow" : rain(weather.code).thunder ? "Thunderstorms" : rain(weather.code).falling ? "Rain" : weather.code == 0 ? "Clear skies" : "Some cloud"
            return .say("\(sky). It feels like \(shown[0]) to \(shown[1]) degrees today.")
        case .nowPlaying:
            guard let track = media.track else { return .say("Nothing is playing.") }
            return .say(track.artist.isEmpty ? track.title : "\(track.title), by \(track.artist).")
        case .debate(let on): on ? notch.show(.timer) : notch.close(); return .done(nil)
        case .speech(let seconds):
            notch.startTimer(Double(seconds))
            return .done("Clock running")
        case .pauseClock: notch.pauseTimer(); return .done("Clock stopped")
        case .prep: notch.startTimer(Prefs.number("prepMinutes") * 60); return .done("Prep running")
        case .clearNotices: notch.hush(); return .done(nil)
        default: return .no
        }
    }

    private var onShow: Set<String> = []
    private func show(_ name: String, _ on: Bool) {
        guard let panel = panels[name], onShow.contains(name) != on else { return }
        if on { onShow.insert(name); panel.alphaValue = 0; panel.orderFront(nil) } else { onShow.remove(name) }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; panel.animator().alphaValue = on ? 1 : 0 }) { [weak self] in
            MainActor.assumeIsolated { if self?.onShow.contains(name) == false { panel.orderOut(nil) } }
        }
    }

    /// Still when the battery matters or the person has asked macOS for less motion.
    private var isStill: Bool {
        if testing { return CommandLine.arguments.contains("--still") }
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    private var restsOnBattery: Bool {
        guard !testing, Prefs.on("pauseOnBattery"), let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return source as String == "Battery Power"
    }

    @objc private func layOut() {
        home.finish()
        walls.forEach { $0.close() }
        walls = NSScreen.screens.map { WallpaperWindow(screen: $0) }
        placeWidgets()
        notch.layOut()
        apply()
        walls.forEach { $0.orderFront(nil) }
        Night.refresh()
    }

    private func placeWidgets() {
        dock.refresh()
        home.sync()
        guard let area = NSScreen.screens.first?.visibleFrame else { return }
        panels["focus"]?.setFrame(NSRect(x: area.midX - 300, y: area.minY + 96, width: 600, height: 90), display: true)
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
        notch.menu = menu
    }

    /// The mountain can be hidden, but only while the notch is there to hold its menu.
    private func showStatusItem() {
        let on = Prefs.on("menuIcon") || !Prefs.on("notch")
        if status.isVisible != on { status.isVisible = on }
    }

    /// Opening Ridgeline again while it's running goes to its settings, whatever is hidden.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows: Bool) -> Bool { if notch != nil { showSettings(nil) }; return false }

    /// What other apps ask Finder to show comes here while Takeover is on.
    func application(_: NSApplication, open urls: [URL]) {
        let isFolder = { (one: URL) in let about = try? one.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]); return about?.isDirectory == true && about?.isPackage != true }
        for folder in urls.filter(isFolder) { Files.open(folder) }
        let files = urls.filter { $0.isFileURL && !isFolder($0) }
        if !files.isEmpty { Files.reveal(files) }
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
        add("Search Everything  \(Shortcuts.keys("launcher").shown)", #selector(openLauncher))
        menu.addItem(.separator())
        for (act, id) in [(Act.board, "board"), (.controls, "controls"), (.health, "health"), (.notices, "notices"), (.clips, "clips")] { add("\(act.rawValue)  \(Shortcuts.keys(id).shown)", #selector(pickAct), value: act.rawValue) }
        for act in [Act.sleep, .news, .tour, .report, .dim, .sweep, .sticky, .park, .capture, .words, .color, .emoji, .startup, .remover, .awake, .warmth, .clean] { add(act.rawValue, #selector(pickAct), on: act == .awake ? awake.on : act == .dim ? Prefs.on("dim") : act == .warmth && Prefs.on("nightNow"), value: act.rawValue) }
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

    @objc private func pickAct(_ item: NSMenuItem) { if let act = (item.representedObject as? String).flatMap(Act.init) { run(act) } }

    @objc private func openStartup() { run(.startup) }
    @objc private func openRemover() { run(.remover) }
    @objc private func showPhone() { settings?.close(); Prefs.store.set(true, forKey: "phoneSync"); Prefs.store.set(false, forKey: "phoneSeen"); notch.phone.match(); notch.show(.phone) }
    @objc private func editWidgets() { settings?.close(); notch.close(); home.edit(nil) }
    @objc private func forgetPhones() { notch.phone.forget(); notch.say("Connected phones are forgotten") }
    @objc private func arrangeBar() { tidy.arrange(true) }
    @objc private func arrangedBar() { tidy.arrange(false) }
    @objc private func flip(_ item: NSMenuItem) {
        guard let key = item.representedObject as? String else { return }
        Prefs.store.set(!Prefs.on(key), forKey: key)
    }

    @objc private func showAway() {
        sheet.close()
        away.show(Prefs.on("lockWidgets") ? AwayView(model: model, media: media, notices: notices) : nil)
        apply()
    }

    @objc private func restartToUpdate() {
        updater.reopens = true
        NSApp.terminate(nil)
    }

    @objc private func cleanKeys() { clean.start() }

    @objc private func openLauncher() { launcher.toggle() }

    @objc private func openSettings() { showSettings(nil) }
    private func settingsView(_ page: SettingsPage, inNotch: Bool) -> SettingsView {
        SettingsView(page: page, updater: updater, voice: voice, look: { [weak self] in self?.preview($0) ?? (Scenery(), nil) }, pieces: { [weak self] in self?.pieces($0) ?? [] }, restart: { [weak self] in self?.restartToUpdate() },
                     choosePhoto: { [weak self] in self?.choosePhoto() }, showLock: { [weak self] in self?.notch.close(); self?.showAway() }, inNotch: inNotch, picked: { [weak self] in self?.notch.page = $0 })
    }

    /// Everything is set from the notch. With the notch turned off, the same pages come in a window.
    private func showSettings(_ page: SettingsPage?) {
        let named = CommandLine.arguments.firstIndex(of: "--page").flatMap { CommandLine.arguments.dropFirst($0 + 1).first }.flatMap(SettingsPage.init)
        if let next = page ?? (settings == nil ? named : nil) { notch.page = next }
        guard !Prefs.on("notch") else { return notch.show(.settings) }
        if settings == nil {
            let view = settingsView(notch.page, inNotch: false)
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
        if picture.focus { picture.aurora = Prefs.text("focusLook") == "Northern lights" }
        picture.clock = page == .clock || page == .lock ? .chosen : nil
        let sample: [RidgeLine.Mark] = [.init(at: 0.32, title: "Class", time: "12:10 PM"), .init(at: 0.53, title: "Debate practice", time: "3:30 PM"), .init(at: 0.72, title: "Dinner", time: "6:30 PM")]
        switch page {
        case .focus: return (picture, RidgeLine(done: 0.6, color: "#f1ecff", glow: "#b9a5ff", climber: Prefs.on("climber"), lamp: true, solid: true))
        case .ridge: return (picture, Prefs.on("ridge") ? RidgeLine(done: 0.6, marks: Prefs.on("ridgeEvents") ? (model.events.isEmpty ? sample : model.events) : [], color: Prefs.text("ridgeColor"),
                                                                                   climber: Prefs.on("climber"), lamp: picture.sky != .day, trail: trail) : nil)
        default: return (picture, nil)
        }
    }

    /// The dock and the widgets as they look right now, for the picture at the top of their settings.
    private func pieces(_ page: SettingsPage) -> [DeskPiece] {
        guard let screen = NSScreen.screens.first?.frame, screen.width > 0 else { return [] }
        return ([dock.window] + home.windows).compactMap { window in
            guard window.isVisible, let view = window.contentView, let picture = view.pictured() else { return nil }
            let f = window.frame
            return DeskPiece(picture: picture, frame: CGRect(x: (f.minX - screen.minX) / screen.width, y: (screen.maxY - f.maxY) / screen.height, width: f.width / screen.width, height: f.height / screen.height))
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

import AppKit
import RidgelineCore

// `Ridgeline --stills folder` draws every scene to a file and quits. The build uses it to check the wallpaper.
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--stills" {
    var scenes = Sky.allCases.map { ($0.rawValue, Scenery(sky: $0)) }
    scenes += Wall.allCases.dropFirst(2).map { ($0.rawValue, Scenery(wall: $0)) }
    scenes += [("Focus", Scenery(focus: true)), ("Aurora", Scenery(sky: .night, aurora: true, clock: ClockFace())), ("Storm", Scenery(rain: 0.5)), ("Waning", Scenery(sky: .night, phase: 0.7)), ("Crescent", Scenery(sky: .night, phase: 0.12)), ("Lock", Scenery(sky: .dusk, clock: ClockFace()))]
    for (name, scenery) in scenes {
        let picture = Stage.still(scenery, size: Stage.size) { stage in
            stage.setClock("10:40", "Tuesday, December 29")
            if name == "Night" { stage.setRidge(RidgeLine(done: 0.78, climber: true, lamp: true, flag: "10 hours")) }
            if name == "Dawn" { stage.setRidge(RidgeLine(done: 0.3, marks: [.init(at: 0.6, title: "Debate practice", time: "3:30 PM")], climber: true)) }
            if name == "Day" { stage.setRidge(RidgeLine(done: 0.6, marks: [.init(at: 0.1, title: "Class", time: "8:30 AM"), .init(at: 0.53, title: "Debate practice", time: "3:30 PM")])) }
        }
        guard let picture, let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) else { print("Could not draw \(name)"); exit(1) }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("\(name).png"))
    }
    for day in Season.allCases {
        if let picture = Stage.still(Scenery(sky: [.valentine, .spring, .thanksgiving].contains(day) ? .day : .night, season: day), size: CGSize(width: 960, height: 600)), let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) { try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("Day \(day.key).png")) }
    }
    for sky in [Sky.night, .day] {
        let picture = Stage.still(Scenery(sky: sky), size: Stage.size) { stage in
            stage.setRidge(RidgeLine(done: 0.7, climber: true, lamp: sky == .night))
            stage.setPaused(true)
            stage.zoom(true)
        }
        if let picture, let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) { try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent("Close \(sky.rawValue).png")) }
    }
    exit(0)
}

// `Ridgeline --restore` puts back what Ridgeline changed on this Mac. Lifeline runs it when Ridgeline has crashed.
if CommandLine.arguments.last == "--restore" {
    MainActor.assumeIsolated { Lifeline.restore() }
    exit(0)
}

// `Ridgeline --cut photo to` takes the background out of one photo and quits. Photo.cutOut runs it.
if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--cut" {
    var photo = try Photo(URL(fileURLWithPath: CommandLine.arguments[2]))
    try photo.cut()
    try photo.save(URL(fileURLWithPath: CommandLine.arguments[3]))
    exit(0)
}

let delegate = MainActor.assumeIsolated { AppDelegate() }
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()

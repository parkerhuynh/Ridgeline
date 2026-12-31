import SwiftUI

/// One thing at a time over the whole screen, for a look and away again. Clicking anywhere else or pressing Escape closes it, and the app you were in stays in front.
@MainActor final class Sheet {
    enum Shade { case whole, corner, foot, tall }
    private(set) var showing = ""
    var opening: () -> Void = {}
    private var panel: SheetPanel?

    private final class SheetPanel: KeyPanel {
        var leave: () -> Void = {}, pressed: (NSEvent) -> Bool = { _ in false }
        override func cancelOperation(_ sender: Any?) { leave() }
        override func sendEvent(_ event: NSEvent) {
            if event.type == .keyDown, event.keyCode == 53 { return leave() }
            if event.type == .keyDown, pressed(event) { return }
            super.sendEvent(event)
        }
    }

    func toggle<V: View>(_ name: String, _ shade: Shade, keys: @escaping (NSEvent) -> Bool = { _ in false }, @ViewBuilder _ view: () -> V) {
        if showing == name { return close() }
        close()
        opening()
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.screens.first else { return }
        let next = SheetPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        next.isReleasedWhenClosed = false
        next.level = .mainMenu // under the menu bar's own icons, over every window
        next.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        next.backgroundColor = .clear
        next.isOpaque = false
        next.hasShadow = false
        next.hidesOnDeactivate = false
        next.leave = { [weak self] in self?.close() }
        next.pressed = keys
        let holder = MistRoom(shade, ClickThroughHost(rootView: Backdrop(shade: shade, top: screen.frame.maxY - screen.visibleFrame.maxY, leave: { [weak self] in self?.close() }, content: view())
            .font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain).environment(\.colorScheme, .dark).tint(warm)))
        next.contentView = holder
        next.setFrame(screen.frame, display: true)
        // Everything is drawn once, too faint to see, before anything moves. Otherwise the time it takes to draw eats the whole movement.
        next.alphaValue = 0.01
        next.makeKeyAndOrderFront(nil)
        holder.layoutSubtreeIfNeeded()
        next.displayIfNeeded()
        CATransaction.flush()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard self?.panel === next else { return }
            holder.drift(in: true)
            NSAnimationContext.runAnimationGroup { $0.duration = Mist.on ? 0.34 : 0.2; $0.timingFunction = CAMediaTimingFunction(name: .easeOut); next.animator().alphaValue = 1 }
        }
        panel = next
        showing = name
    }

    func close() {
        guard let last = panel else { return }
        panel = nil
        showing = ""
        last.ignoresMouseEvents = true
        (last.contentView as? MistRoom)?.drift(in: false)
        NSAnimationContext.runAnimationGroup({ $0.duration = Mist.on ? 0.3 : 0.16; last.animator().alphaValue = 0 }, completionHandler: { last.orderOut(nil); Pictures.forgetClouds() })
    }
}

private struct Backdrop<V: View>: View {
    let shade: Sheet.Shade, top: CGFloat, leave: () -> Void
    let content: V
    var body: some View {
        ZStack(alignment: shade == .corner ? .topTrailing : shade == .foot || shade == .tall ? .bottom : .center) {
            Group {
                switch shade {
                case .whole: Frost().overlay(Color(nsColor: NSColor(hex: "#04080f")).opacity(0.55))
                case .corner: HStack(spacing: 0) { Color.black.opacity(0.012); LinearGradient(colors: [dark(0.012), dark(0.9), dark(0.95), dark(0.96)], startPoint: .leading, endPoint: .trailing).frame(width: 760) }
                case .foot, .tall: VStack(spacing: 0) { Color.black.opacity(0.012); LinearGradient(colors: [dark(0.012), dark(shade == .tall ? 0.92 : 0.82), dark(0.94)], startPoint: .top, endPoint: .bottom).frame(height: shade == .tall ? 720 : 460) }
                }
            }
            .contentShape(Rectangle()).onTapGesture(perform: leave).accessibilityLabel("Close").accessibilityAddTraits(.isButton)
            content.padding(.top, shade == .foot || shade == .tall ? 0 : top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityAction(.escape, leave)
    }
    private func dark(_ part: Double) -> Color { Color(nsColor: NSColor(hex: "#04080f")).opacity(part) }
}

@MainActor private enum Mist {
    static var on: Bool { Prefs.on("mistMenus") && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

/// Holds a panel and slides it into place while mist drifts across. The panel is drawn once and macOS moves the finished picture, so it stays smooth however much is on it.
private final class MistRoom: NSView {
    private final class Air: NSView { override func hitTest(_: NSPoint) -> NSView? { nil } }
    /// Small copies, already unpacked. The big ones take longer to unpack than the panel takes to open.
    private static let puffs: [String: CGImage] = Dictionary(uniqueKeysWithValues: ["cloud1", "cloud2"].compactMap { name in
        guard let big = Pictures.cloud(name), let sheet = CGContext(data: nil, width: 640, height: 640 * big.height / big.width, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        sheet.interpolationQuality = .high
        sheet.draw(big, in: CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
        return sheet.makeImage().map { (name, $0) }
    })
    private let host: NSView, air = Air(), shade: Sheet.Shade

    init(_ shade: Sheet.Shade, _ host: NSView) {
        (self.shade, self.host) = (shade, host)
        super.init(frame: .zero)
        _ = Self.puffs
        wantsLayer = true
        for view in [host, air] { view.wantsLayer = true; view.autoresizingMask = [.width, .height]; addSubview(view) }
    }
    required init?(coder: NSCoder) { nil }

    func drift(in coming: Bool) {
        guard Mist.on, let room = air.layer, let body = host.layer else { return }
        // From the edge it lives at. One that fills the screen only comes a little closer.
        let away: CATransform3D = switch shade {
        case .corner: CATransform3DMakeTranslation(90, 0, 0)
        case .foot, .tall: CATransform3DMakeTranslation(0, -70, 0)
        case .whole: CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-bounds.midX, -bounds.midY, 0), CATransform3DMakeScale(1.04, 1.04, 1)), CATransform3DMakeTranslation(bounds.midX, bounds.midY, 0))
        }
        let slide = CABasicAnimation(keyPath: "transform")
        slide.fromValue = coming ? away : CATransform3DIdentity
        slide.toValue = coming ? CATransform3DIdentity : away
        slide.duration = coming ? 0.5 : 0.32
        slide.timingFunction = coming ? CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1) : CAMediaTimingFunction(name: .easeIn)
        slide.fillMode = .forwards
        slide.isRemovedOnCompletion = coming
        body.add(slide, forKey: "slide")

        room.sublayers?.forEach { $0.removeFromSuperlayer() }
        let area = switch shade {
        case .corner: CGRect(x: bounds.maxX - 760, y: bounds.maxY - 900, width: 860, height: 900)
        case .foot, .tall: CGRect(x: bounds.midX - 800, y: -120, width: 1600, height: 620)
        case .whole: bounds.insetBy(dx: -80, dy: 0)
        }
        for (at, (name, thick, by)) in [("cloud1", 0.5, 230.0), ("cloud2", 0.42, -300), ("cloud1", 0.3, 420)].enumerated() {
            let bank = CALayer(), move = CABasicAnimation(keyPath: "position.x"), show = CAKeyframeAnimation(keyPath: "opacity"), both = CAAnimationGroup()
            bank.contents = Self.puffs[name]
            bank.frame = area.insetBy(dx: -area.width * 0.22, dy: -60).offsetBy(dx: 0, dy: Double(at - 1) * area.height * 0.2)
            bank.opacity = 0
            move.fromValue = bank.position.x - (coming ? by : 0)
            move.toValue = bank.position.x + (coming ? by * 0.35 : by * 0.8)
            show.values = coming ? [0, thick, thick * 0.6, 0] : [0, thick, 0]
            show.keyTimes = coming ? [0, 0.2, 0.5, 1] : [0, 0.4, 1]
            both.animations = [move, show]
            both.duration = coming ? 1.1 : 0.32
            both.timingFunction = CAMediaTimingFunction(name: .easeOut)
            room.addSublayer(bank)
            bank.add(both, forKey: "drift")
        }
    }
}

/// Everything behind, out of focus.
struct Frost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .fullScreenUI
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A round button with a picture, a name and a second line, lit while it's on.
struct Toggler: View {
    let icon: String, name: String, note: String, on: Bool, action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16)).frame(width: 42, height: 42).foregroundStyle(on ? Color(nsColor: NSColor(hex: "#14181f")) : bright).background(Circle().fill(on ? warm : .white.opacity(0.13)))
                VStack(alignment: .leading, spacing: 1) { Text(name).fontWeight(.semibold); if !note.isEmpty { Text(note).foregroundStyle(quiet) } }.lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel(name).accessibilityValue(on ? "On" : "Off")
    }
}

/// A big thin number over a line that fills.
struct Dial: View {
    let part: Double, name: String
    var low = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 1) { Text("\(Int((part * 100).rounded()))").font(.system(size: 28, weight: .light)).monospacedDigit(); Text("%").foregroundStyle(quiet) }
            Fill(part: part, tint: low ? Color(nsColor: NSColor(hex: "#ff9a62")) : warm)
            Text(name).foregroundStyle(quiet).lineLimit(1)
        }
    }
}

struct Fill: View {
    let part: Double, tint: Color
    var body: some View {
        GeometryReader { area in Capsule().fill(.white.opacity(0.2)).overlay(alignment: .leading) { Capsule().fill(tint).frame(width: area.size.width * min(max(part, 0), 1)) } }.frame(height: 2)
    }
}

/// Runs a tool that comes with macOS and gives back what it says. Not for the main thread.
func ask(_ tool: String, _ words: [String]) -> Data {
    let task = Process(), pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: tool)
    task.arguments = words
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    task.standardInput = FileHandle.nullDevice
    guard (try? task.run()) != nil else { return Data() }
    let said = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    return said
}

/// One of macOS's own functions that has no public name, or nil when this version doesn't have it.
func hidden<T>(_ name: String, in framework: String, as kind: T.Type) -> T? {
    guard let library = dlopen("/System/Library/\(framework)", RTLD_LAZY), let found = dlsym(library, name) else { return nil }
    return unsafeBitCast(found, to: T.self)
}

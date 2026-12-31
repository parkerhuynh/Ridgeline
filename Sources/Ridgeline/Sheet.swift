import SwiftUI

/// One thing at a time over the whole screen, for a look and away again. Clicking anywhere else or pressing Escape closes it, and the app you were in stays in front.
@MainActor final class Sheet {
    enum Shade { case whole, corner, foot, tall }
    private(set) var showing = ""
    var opening: () -> Void = {}
    private var panel: SheetPanel?, shade = Shade.whole
    /// How far off it starts, toward the edge it lives at.
    private func away(_ shade: Shade) -> CGPoint {
        guard Prefs.on("slidePanels"), !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return .zero }
        return switch shade { case .corner: CGPoint(x: 90, y: 0); case .foot, .tall: CGPoint(x: 0, y: -70); case .whole: .zero }
    }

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
        let holder = ClickThroughHost(rootView: Backdrop(shade: shade, top: screen.frame.maxY - screen.visibleFrame.maxY, leave: { [weak self] in self?.close() }, content: view())
            .font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain).environment(\.colorScheme, .dark).tint(warm))
        next.contentView = holder
        next.setFrame(screen.frame.offsetBy(dx: away(shade).x, dy: away(shade).y), display: true)
        // Everything is drawn once, too faint to see, before anything moves. Otherwise the time it takes to draw eats the whole movement.
        next.alphaValue = 0.01
        next.makeKeyAndOrderFront(nil)
        holder.layoutSubtreeIfNeeded()
        next.displayIfNeeded()
        CATransaction.flush()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard self?.panel === next else { return }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.45; $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1); next.animator().setFrame(screen.frame, display: false); next.animator().alphaValue = 1 }
        }
        panel = next
        self.shade = shade
        showing = name
    }

    func close() {
        guard let last = panel else { return }
        panel = nil
        showing = ""
        last.ignoresMouseEvents = true
        let end = last.frame.offsetBy(dx: away(shade).x, dy: away(shade).y)
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; $0.timingFunction = CAMediaTimingFunction(name: .easeIn); last.animator().setFrame(end, display: false); last.animator().alphaValue = 0 }, completionHandler: { last.orderOut(nil); Pictures.forgetClouds() })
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

/// Everything behind, out of focus.
struct Frost: NSViewRepresentable {
    /// How much of macOS's own dark tint stays. Less lets more of what's behind through.
    var tint: Float = 1

    private final class Thin: NSVisualEffectView {
        var tint: Float = 1
        override func updateLayer() { super.updateLayer(); thin() }
        override func layout() { super.layout(); thin() }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); DispatchQueue.main.async { [weak self] in self?.thin() } }
        /// The blur is one layer and the tints lie over it, so the tints can fade without the blur going sharp.
        private func thin() {
            guard tint < 1 else { return }
            func each(_ layer: CALayer) {
                for one in layer.sublayers ?? [] {
                    if !String(describing: type(of: one)).contains("Backdrop"), one.sublayers?.isEmpty != false { one.opacity = tint }
                    each(one)
                }
            }
            if let layer { each(layer) }
        }
    }
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = Thin()
        view.tint = tint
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

import RidgelineCore
import SwiftUI

let quiet = Color(nsColor: NSColor(hex: "#c3ccd8"))
let bright = Color(nsColor: NSColor(hex: "#e6eaf0"))
/// The accent, in the color of the evening sun while it sets.
var warm: Color { Outside.accent("#ffe3b8") }
let amber = "#ffb454"

/// Clicks count even though this app is never in front.
final class ClickThroughHost<Content: View>: NSHostingView<Content>, NSHostingViewLike {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Just above the desktop icons, so it can be clicked, and under every window.
let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

@MainActor func desktopPanel<Content: View>(_ content: Content, fits: Bool = true) -> NSPanel {
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.level = desktopLevel
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.canHide = false
    let host = ClickThroughHost(rootView: content.font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain)
        .shadow(color: .black.opacity(0.55), radius: 4).environment(\.colorScheme, .dark))
    if !fits { host.sizingOptions = [] } // the panel's size is set by hand
    panel.contentView = host
    return panel
}

func openApp(_ name: String) {
    for folder in ["/Applications", NSHomeDirectory() + "/Applications"] {
        let url = URL(fileURLWithPath: "\(folder)/\(name).app")
        if FileManager.default.fileExists(atPath: url.path) { return NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }
    NSSound.beep()
}

struct FocusWidget: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(spacing: 2) {
            if let start = model.podium?.focusStart {
                Text(start, style: .timer).font(.system(size: 44, weight: .light)).monospacedDigit().multilineTextAlignment(.center)
                Text(model.podium?.focusLabel ?? "").font(.system(size: 15)).foregroundStyle(quiet).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

/// Bars moved by Core Animation, so they cost almost nothing.
struct Wave: NSViewRepresentable {
    enum Motion { case still, quiet, playing }
    var motion: Motion, progress: Double?, seed: String, size: CGFloat = 1, seek: (Double) -> Void

    func makeNSView(context: Context) -> Bars { Bars() }
    func updateNSView(_ view: Bars, context: Context) { view.show(self) }

    final class Bars: NSView {
        private var bars: [CALayer] = [], motion: Motion?, seed = "", size: CGFloat = 0, seek: (Double) -> Void = { _ in }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { seek(convert(event.locationInWindow, from: nil).x / bounds.width) }

        func show(_ wave: Wave) {
            seek = wave.seek
            if layer == nil {
                wantsLayer = true
                bars = (0..<52).map { _ in CALayer() }
                bars.forEach { $0.cornerRadius = 1; layer?.addSublayer($0) }
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if seed != wave.seed || motion != wave.motion || size != wave.size {
                seed = wave.seed
                size = wave.size
                motion = wave.motion
                let start = seed.unicodeScalars.reduce(7.0) { ($0 * 31 + Double($1.value)).truncatingRemainder(dividingBy: 9973) }
                for (i, bar) in bars.enumerated() {
                    let noise = abs(sin(Double(i) * 12.9898 + start) * 43758.5453).truncatingRemainder(dividingBy: 1), mid = 1 - abs(Double(i) - 25.5) / 26
                    let tall = wave.progress == nil ? 2 + mid * mid * (8 + 26 * noise) : 5 + 27 * noise * (0.55 + 0.45 * sin(Double(i) * 0.32 + 1))
                    bar.bounds = CGRect(x: 0, y: 0, width: 2 * size, height: tall * size)
                    bar.position = CGPoint(x: (Double(i) * 5 + 1) * size, y: 20 * size)
                    bar.removeAllAnimations()
                    guard motion != .still, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { continue }
                    let breathe = CABasicAnimation(keyPath: "transform.scale.y")
                    breathe.fromValue = 0.45
                    breathe.toValue = 1
                    breathe.duration = (motion == .playing ? 0.5 : 1.6) + noise * (motion == .playing ? 0.7 : 1.8)
                    breathe.autoreverses = true
                    breathe.repeatCount = .infinity
                    breathe.isRemovedOnCompletion = false
                    breathe.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                    bar.add(breathe, forKey: "breathe")
                }
            }
            for (i, bar) in bars.enumerated() {
                let mid = 1 - abs(Double(i) - 25.5) / 26, past = wave.progress.map { Double(i) / 52 <= $0 }
                bar.backgroundColor = cgColor(past ?? (mid > 0.72) ? amber : "#e6eaf0")
                bar.opacity = Float(past.map { $0 ? 1 : 0.38 } ?? 0.2 + mid * 0.75)
            }
            CATransaction.commit()
        }
    }
}

extension View {
    /// Like `onHover`, but also works while another app is in front, which here is always.
    func whileHovered(_ change: @escaping (Bool) -> Void) -> some View { overlay(HoverArea(change: change)) }
}

private struct HoverArea: NSViewRepresentable {
    let change: (Bool) -> Void
    func makeNSView(context: Context) -> HoverView { HoverView() }
    func updateNSView(_ view: HoverView, context: Context) { view.change = change }

    final class HoverView: NSView {
        var change: (Bool) -> Void = { _ in }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil } // clicks belong to the button underneath
        override func mouseEntered(with event: NSEvent) { change(true) }
        override func mouseExited(with event: NSEvent) { change(false) }
    }
}

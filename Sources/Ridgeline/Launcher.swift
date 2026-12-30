import Carbon.HIToolbox
import RidgelineCore
import SwiftUI

struct Hit: Identifiable {
    let name: String, url: URL
    var id: URL { url }
}

@MainActor final class Launcher: ObservableObject {
    @Published var query = "" { didSet { search() } }
    @Published var hits: [Hit] = []
    @Published var selected = 0
    private var items: [Hit] = []
    private var panel: LauncherPanel!

    init() {
        panel = LauncherPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.launcher = self
        panel.isReleasedWhenClosed = false
        panel.level = .modalPanel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: LauncherView(launcher: self))
    }

    func toggle() {
        if panel.isVisible { return close() }
        items = installedApps()
        query = ""
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        let size = NSSize(width: 560, height: 280)
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - screen.frame.height * 0.21 - size.height,
                              width: size.width, height: size.height), display: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() { panel.orderOut(nil) }

    func open(_ hit: Hit) {
        close()
        NSWorkspace.shared.open(hit.url)
    }

    /// true when the key was for the list and not for the text.
    func handle(key: Int) -> Bool {
        switch key {
        case kVK_Escape: close()
        case kVK_DownArrow: selected = min(selected + 1, max(hits.count - 1, 0))
        case kVK_UpArrow: selected = max(selected - 1, 0)
        case kVK_Return, kVK_ANSI_KeypadEnter: if hits.indices.contains(selected) { open(hits[selected]) }
        default: return false
        }
        return true
    }

    private func search() {
        hits = rank(query, in: items.map(\.name)).prefix(5).map { items[$0] }
        selected = 0
    }

    private func installedApps() -> [Hit] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var found: [Hit] = []
        for folder in ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                       "\(home)/Applications", "/System/Library/CoreServices/Finder.app"] {
            let url = URL(fileURLWithPath: folder)
            let inside = url.pathExtension == "app" ? [url]
                : (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            for item in inside {
                if item.pathExtension == "app" {
                    found.append(Hit(name: item.deletingPathExtension().lastPathComponent, url: item))
                } else if folder == "/Applications", item.hasDirectoryPath { // suites such as Adobe's keep apps one folder down
                    let nested = (try? FileManager.default.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)) ?? []
                    found += nested.filter { $0.pathExtension == "app" }
                        .map { Hit(name: $0.deletingPathExtension().lastPathComponent, url: $0) }
                }
            }
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.url.path).inserted }
    }
}

final class LauncherPanel: NSPanel {
    weak var launcher: Launcher?
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        // While an input method is composing text, Return and the arrows belong to it.
        let composing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
        if event.type == .keyDown, !composing, launcher?.handle(key: Int(event.keyCode)) == true { return }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        launcher?.close()
    }
}

private struct LauncherView: View {
    @ObservedObject var launcher: Launcher
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField("Open", text: $launcher.query)
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.white)
                .focused($typing)
                .padding(.horizontal, 14)
                .frame(height: 48)
            ForEach(Array(launcher.hits.enumerated()), id: \.element.id) { index, hit in
                Button { launcher.open(hit) } label: {
                    HStack {
                        Text(hit.name).foregroundStyle(bright)
                        Spacer()
                        Image(nsImage: NSWorkspace.shared.icon(forFile: hit.url.path)).resizable().frame(width: 22, height: 22)
                    }
                    .lineLimit(1)
                    .font(.system(size: 13))
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(index == launcher.selected ? 0.09 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .whileHovered { if $0 { launcher.selected = index } }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.06, green: 0.09, blue: 0.12).opacity(0.94)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.1)))
        .environment(\.colorScheme, .dark)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { typing = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in typing = true }
    }
}

extension Notification.Name {
    static let launcherKey = Notification.Name("RidgelineLauncherKey")
    static let powerChanged = Notification.Name("RidgelinePowerChanged")
}

/// Control-Option-Return, from anywhere. Returns false when another app already owns it.
func registerLauncherKey() -> Bool {
    var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
        NotificationCenter.default.post(name: .launcherKey, object: nil)
        return noErr
    }, 1, &kind, nil, nil)
    var key: EventHotKeyRef?
    return RegisterEventHotKey(UInt32(kVK_Return), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x5249_4447, id: 1),
                               GetApplicationEventTarget(), 0, &key) == noErr
}

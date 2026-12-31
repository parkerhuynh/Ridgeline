import RidgelineCore
import SwiftUI
import WebKit

/// A web page on the desktop, or one part of it. Sign-ins are shared by all of them and stay in Ridgeline.
struct SiteTile: View {
    let tile: Tile
    var body: some View {
        let wide = tile.width * tile.scale, part = tile.text("part")
        if let url = siteAddress(tile.text("address")) {
            SiteView(url: url, part: part, every: SiteView.waits[tile.text("every")] ?? 0, zoom: tile.number("zoom"), usable: tile.on("usable"))
                .frame(width: wide, height: wide * tile.number("tall"))
                .clipShape(RoundedRectangle(cornerRadius: tile.number("corner") * tile.scale, style: .continuous))
                .accessibilityLabel("\(url.host() ?? "Website")")
        } else {
            VStack(spacing: tile.at(8)) { Image(systemName: "globe").font(tile.font(28)); Text("Right-click and choose Change to type a website") }.foregroundStyle(tile.soft).frame(width: wide, height: wide * 0.6)
        }
    }
}

@MainActor private func freshPage() -> WKWebView {
    let setup = WKWebViewConfiguration()
    setup.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15" // some sites turn away browsers they can't name
    setup.mediaTypesRequiringUserActionForPlayback = .all
    return WKWebView(frame: .zero, configuration: setup)
}

struct SiteView: NSViewRepresentable {
    static let waits: [String: Double] = ["Every 5 minutes": 300, "Every 30 minutes": 1800, "Every hour": 3600]
    let url: URL, part: String, every: Double, zoom: Double, usable: Bool
    func makeNSView(context: Context) -> Page { Page() }
    func updateNSView(_ view: Page, context: Context) { view.show(self) }
    static func dismantleNSView(_ view: Page, coordinator: ()) { view.stop() }

    /// The page is laid out at a desktop's width and shrunk to fit, with the chosen part filling the widget.
    /// When it isn't always live, the page is closed again once its picture has been taken.
    final class Page: NSView, WKNavigationDelegate {
        private var now: SiteView?, web: WKWebView?, timer: Timer?, spot = CGRect(x: 0, y: 0, width: 1100, height: 700), looks = 0, failed = false
        private let picture = NSImageView(), holder = Holder()
        private final class Holder: NSView { override var isFlipped: Bool { true } }
        static let wide: CGFloat = 1100
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            layer?.backgroundColor = cgColor("#10151d")
            picture.imageScaling = .scaleAxesIndependently
            addSubview(holder)
            addSubview(picture)
        }
        required init?(coder: NSCoder) { nil }

        func show(_ next: SiteView) {
            let old = now
            now = next
            guard old?.url == next.url, old?.part == next.part, old?.every == next.every else { return load() }
            if old?.zoom != next.zoom { fit() }
        }
        func stop() { timer?.invalidate(); timer = nil; web?.stopLoading(); web?.removeFromSuperview(); web = nil }

        private func load() {
            guard let now else { return }
            stop()
            let page = freshPage()
            page.configuration.userContentController.addUserScript(WKUserScript(source: "document.documentElement.appendChild(document.createElement('style')).textContent = 'html { scrollbar-width: none !important } ::-webkit-scrollbar { display: none }'", injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
            page.navigationDelegate = self
            page.frame = CGRect(x: 0, y: 0, width: Self.wide, height: 700)
            holder.addSubview(page)
            picture.isHidden = now.every == 0 || picture.image == nil
            (web, looks, failed) = (page, 0, false)
            page.load(URLRequest(url: now.url))
            if now.every > 0 { timer = .scheduledTimer(withTimeInterval: now.every, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.load() } } }
        }

        // The Mac was asleep or offline: try again in a minute.
        private func retry() {
            guard !failed else { return }
            failed = true
            timer?.invalidate()
            timer = .scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.load() } }
        }
        func webView(_ web: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { if (error as NSError).code != NSURLErrorCancelled { retry() } }
        func webView(_ web: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { if (error as NSError).code != NSURLErrorCancelled { retry() } }
        func webViewWebContentProcessDidTerminate(_ web: WKWebView) { retry() }
        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) { looks = 0; look() }

        /// Pages keep moving for a while after they've loaded, so the part is looked for a few times.
        private func look() {
            guard let web, let now else { return }
            looks += 1
            let round = looks
            Task { [weak self] in
                if !now.part.isEmpty, let found = try? await web.callAsyncJavaScript(SitePicker.find, arguments: ["path": now.part], contentWorld: .defaultClient) as? [Double], found.count == 4, found[2] > 8, found[3] > 8 { self?.spot = CGRect(x: found[0], y: found[1], width: found[2], height: found[3]) }
                else if now.part.isEmpty { self?.spot = CGRect(x: 0, y: 0, width: Self.wide, height: 700) }
                guard let self, self.web === web else { return }
                self.fit()
                try? await Task.sleep(for: .seconds(round < 3 ? 1.5 : 6))
                guard self.web === web, self.looks == round else { return }
                if round < 5 { self.look() }
                if round == 3, now.every > 0 { self.freeze(web) }
            }
        }

        private func freeze(_ web: WKWebView) {
            let shot = WKSnapshotConfiguration()
            shot.rect = convert(bounds, to: web).intersection(web.bounds)
            guard !shot.rect.isEmpty else { return }
            web.takeSnapshot(with: shot) { [weak self] image, _ in
                MainActor.assumeIsolated {
                    guard let self, self.web === web, let image else { return }
                    (self.picture.image, self.picture.isHidden, self.web) = (image, false, nil)
                    web.removeFromSuperview()
                }
            }
        }

        override func layout() { super.layout(); fit() }
        private func fit() {
            picture.frame = bounds
            guard let web, let now, bounds.width > 1 else { return }
            let k = bounds.width / spot.width * max(now.zoom, 0.2)
            // The holder is scaled, not the page: a page zoomed out keeps its text at 9 points or more, and falls apart.
            holder.frame = bounds
            holder.bounds = CGRect(x: spot.minX, y: 0, width: bounds.width / k, height: bounds.height / k)
            web.frame = CGRect(x: 0, y: 0, width: Self.wide, height: bounds.height / k)
            web.evaluateJavaScript("scrollTo(0, \(Int(spot.minY)))", completionHandler: nil)
        }

        // Unless it's to be used in place, clicking it opens the page in your browser.
        override func hitTest(_ point: NSPoint) -> NSView? { now?.usable == true && picture.isHidden ? super.hitTest(point) : frame.contains(point) ? self : nil }
        override func mouseUp(with event: NSEvent) { if let now { NSWorkspace.shared.open(now.url) } }
    }
}

/// A window with the page in it. Point at a part and click it, or sign in first if the page needs that.
@MainActor final class SitePicker: NSObject, WKScriptMessageHandler, NSWindowDelegate, ObservableObject {
    static let shared = SitePicker()
    @Published private(set) var choosing = false
    private var window: NSWindow?, web: WKWebView?, picked: (String) -> Void = { _ in }

    /// Where a part is on the page now.
    static let find = "const e = document.querySelector(path); if (!e) return null; const r = e.getBoundingClientRect(); return [r.left + scrollX, r.top + scrollY, r.width, r.height]"
    private static let point = """
    (() => {
      const box = document.createElement('div'); let on = null;
      box.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;border:3px solid #ffb454;border-radius:6px;background:rgba(255,180,84,.18);display:none';
      document.documentElement.appendChild(box);
      const path = e => { const parts = []; while (e && e.nodeType === 1 && e !== document.documentElement) {
        if (e.id && document.querySelectorAll('#' + CSS.escape(e.id)).length === 1) { parts.unshift('#' + CSS.escape(e.id)); return parts.join(' > '); }
        let n = 1, s = e; while ((s = s.previousElementSibling)) if (s.tagName === e.tagName) n++;
        parts.unshift(e.tagName.toLowerCase() + ':nth-of-type(' + n + ')'); e = e.parentElement; } return ['html'].concat(parts).join(' > '); };
      addEventListener('mousemove', v => { if (!window.ridgelineChoosing) { box.style.display = 'none'; return; }
        let e = document.elementFromPoint(v.clientX, v.clientY); if (!e) return;
        while (e.parentElement && (e.getBoundingClientRect().width < 60 || e.getBoundingClientRect().height < 24)) e = e.parentElement;
        on = e; const r = e.getBoundingClientRect(); Object.assign(box.style, {display: 'block', left: r.left + 'px', top: r.top + 'px', width: r.width + 'px', height: r.height + 'px'}); }, true);
      for (const name of ['mousedown', 'mouseup', 'click']) addEventListener(name, v => { if (!window.ridgelineChoosing) return; v.preventDefault(); v.stopImmediatePropagation(); if (name === 'click' && on) webkit.messageHandlers.ridgeline.postMessage(path(on)); }, true);
    })();
    """

    func open(_ url: URL, _ picked: @escaping (String) -> Void) {
        close()
        self.picked = picked
        let page = freshPage(), words = page.configuration.userContentController
        words.add(self, contentWorld: .defaultClient, name: "ridgeline")
        words.addUserScript(WKUserScript(source: Self.point, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        web = page
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SiteView.Page.wide, height: 760), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = url.host() ?? "Website"
        window.level = .modalPanel
        window.appearance = NSAppearance(named: .darkAqua)
        window.delegate = self
        window.contentView = NSHostingView(rootView: PickerView(picker: self, web: page))
        window.center()
        self.window = window
        choosing = false
        page.load(URLRequest(url: url))
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    func close() {
        web?.configuration.userContentController.removeAllScriptMessageHandlers()
        let old = window
        (window, web) = (nil, nil)
        old?.close()
    }
    func start() { choosing = true; web?.evaluateJavaScript("window.ridgelineChoosing = true", in: nil, in: .defaultClient, completionHandler: nil) }
    func whole() { picked(""); close() }
    func windowWillClose(_ notification: Notification) { if window != nil { close() } }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard choosing, let path = message.body as? String, path.count < 4000 else { return }
        picked(path)
        close()
    }
}

private struct PickerView: View {
    @ObservedObject var picker: SitePicker
    let web: WKWebView
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(picker.choosing ? "Point at the part you want and click it" : "Sign in or go to the right spot first if you need to")
                Spacer()
                Button("Use the Whole Page") { picker.whole() }
                Button("Choose a Part") { picker.start() }.keyboardShortcut(.defaultAction).disabled(picker.choosing)
            }
            .padding(12)
            Holder(web: web)
        }
    }
    private struct Holder: NSViewRepresentable {
        let web: WKWebView
        func makeNSView(context: Context) -> WKWebView { web }
        func updateNSView(_ view: WKWebView, context: Context) {}
    }
}

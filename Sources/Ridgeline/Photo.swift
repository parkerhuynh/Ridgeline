import CoreImage
import RidgelineCore
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// A quick edit of one photo: crop, turn, resize or take out the background. It always saves a new file beside the original.
struct Photo: @unchecked Sendable {
    var image: CGImage
    private var type: UTType, facts: [CFString: Any] // the date, place and camera, which the copy keeps
    private var clear = false // parts of it are see-through now

    struct Problem: LocalizedError { let errorDescription: String? }

    static func opens(_ file: Entry) -> Bool { !file.folder && !file.away && UTType(filenameExtension: file.url.pathExtension)?.conforms(to: .image) == true && !["svg", "gif", "pdf"].contains(file.url.pathExtension.lowercased()) }

    init(_ file: URL) throws {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let wide = about[kCGImagePropertyPixelWidth] as? Int, let high = about[kCGImagePropertyPixelHeight] as? Int,
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: max(wide, high), kCGImageSourceShouldCacheImmediately: true] as CFDictionary) // full size, and the right way up
        else { throw Problem(errorDescription: "\(file.lastPathComponent) couldn't be opened") }
        image = picture
        facts = about
        for key in [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight] { facts[key] = nil }
        facts[kCGImagePropertyOrientation] = 1
        if var tiff = facts[kCGImagePropertyTIFFDictionary] as? [CFString: Any] { tiff[kCGImagePropertyTIFFOrientation] = 1; facts[kCGImagePropertyTIFFDictionary] = tiff }
        let writes = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [], own = (CGImageSourceGetType(source) as String?).flatMap { UTType($0) }
        type = own.flatMap { writes.contains($0.identifier) ? $0 : nil } ?? .png
    }

    /// The file's own ending, or png when its own kind can't be saved or can't be see-through.
    func ending(_ file: URL) -> String { (clear ? .png : type) == UTType(filenameExtension: file.pathExtension) ? file.pathExtension : (clear ? .png : type).preferredFilenameExtension ?? "png" }
    func save(_ to: URL) throws {
        guard let out = CGImageDestinationCreateWithURL(to as CFURL, (clear ? .png : type).identifier as CFString, 1, nil) else { throw Problem(errorDescription: "The copy couldn't be saved") }
        CGImageDestinationAddImage(out, image, facts.merging([kCGImageDestinationLossyCompressionQuality: 0.92]) { $1 } as CFDictionary)
        guard CGImageDestinationFinalize(out) else {
            try? FileManager.default.removeItem(at: to) // only what was half written just now
            throw Problem(errorDescription: "The copy couldn't be saved")
        }
    }

    /// Whoever or whatever the photo is of, without what's behind. It happens on this Mac, in a second copy of the app that quits after: finding things in a picture leaves over 200 MB in use.
    mutating func cutOut() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let from = folder.appendingPathComponent("from.png"), to = folder.appendingPathComponent("to.png")
        clear = true
        try save(from)
        let helper = Process()
        helper.executableURL = Bundle.main.executableURL
        helper.arguments = ["--cut", from.path, to.path]
        try helper.run()
        helper.waitUntilExit()
        guard helper.terminationStatus == 0 else { throw Problem(errorDescription: helper.terminationStatus == 2 ? "Nothing stands out from the background in this one" : "The background couldn't be removed") }
        image = try Photo(to).image
    }

    /// What that second copy does.
    mutating func cut() throws {
        let look = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([look])
        guard let found = look.results?.first, !found.allInstances.isEmpty else { exit(2) }
        let cut = CIImage(cvPixelBuffer: try found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: false))
        guard let picture = CIContext().createCGImage(cut, from: cut.extent, format: .RGBA8, colorSpace: image.colorSpace?.model == .rgb ? image.colorSpace : CGColorSpace(name: CGColorSpace.sRGB)) else { throw Problem(errorDescription: "The background couldn't be removed") }
        (image, clear) = (picture, true)
    }

    mutating func turn() throws {
        let wide = image.width, high = image.height
        try redraw(high, wide) { context in
            context.translateBy(x: 0, y: CGFloat(wide))
            context.rotate(by: -.pi / 2)
            return CGRect(x: 0, y: 0, width: wide, height: high)
        }
    }

    mutating func crop(_ box: CGRect, wide: Int, high: Int) throws {
        guard let part = image.cropping(to: dots(box, wide: image.width, high: image.height)) else { throw Problem(errorDescription: "That couldn't be cropped") }
        image = part
        if (part.width, part.height) != (wide, high) { try redraw(wide, high) { _ in CGRect(x: 0, y: 0, width: wide, height: high) } }
    }

    private mutating func redraw(_ wide: Int, _ high: Int, _ place: (CGContext) -> CGRect) throws {
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let solid: [CGImageAlphaInfo] = [.none, .noneSkipFirst, .noneSkipLast], see = !solid.contains(image.alphaInfo)
        guard let context = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: (see ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue) else { throw Problem(errorDescription: "That size is too big") }
        context.interpolationQuality = .high
        let area = place(context)
        context.draw(image, in: area)
        guard let picture = context.makeImage() else { throw Problem(errorDescription: "That size is too big") }
        image = picture
    }
}

// MARK: The window

@MainActor final class PhotoDesk: ObservableObject {
    @Published private(set) var photo: Photo?
    @Published var box = CGRect(x: 0, y: 0, width: 1, height: 1) { didSet { measure() } }
    @Published var wide = 0
    @Published var high = 0
    @Published private(set) var busy = "Opening…"
    @Published private(set) var said = ""
    let file: URL
    private var first: Photo?

    init(_ file: URL) {
        self.file = file
        run("Opening…") { try Photo(file) } then: { [weak self] in self?.first = $0 }
    }

    /// The width and height that the box holds, before any resizing.
    private var own: CGSize { photo.map { dots(box, wide: $0.image.width, high: $0.image.height).size } ?? .zero }
    private func measure() { (wide, high) = (Int(own.width), Int(own.height)) }
    /// Each keeps the shape by changing the other.
    func widen(_ to: Int) { wide = min(max(to, 1), 16000); high = max(Int((CGFloat(wide) * own.height / max(own.width, 1)).rounded()), 1) }
    func heighten(_ to: Int) { high = min(max(to, 1), 16000); wide = max(Int((CGFloat(high) * own.width / max(own.height, 1)).rounded()), 1) }

    var changed: Bool { photo != nil && (photo?.image !== first?.image || own != first.map { CGSize(width: $0.image.width, height: $0.image.height) } || CGSize(width: wide, height: high) != own) }
    func startOver() { photo = first; box = CGRect(x: 0, y: 0, width: 1, height: 1); said = "" }

    func turn() {
        guard var next = photo else { return }
        let was = box, size = (wide: high, high: wide)
        run("Turning…") { try next.turn(); return next } then: { [weak self] _ in
            guard let self else { return }
            self.box = CGRect(x: 1 - was.maxY, y: was.minX, width: was.height, height: was.width)
            (self.wide, self.high) = size
        }
    }
    func cutOut() {
        guard var next = photo else { return }
        let size = (wide, high)
        run("Removing the background…") { try next.cutOut(); return next } then: { [weak self] _ in if let self { (self.wide, self.high) = size } }
    }
    private func run(_ words: String, _ job: @escaping @Sendable () throws -> Photo, then: @escaping (Photo) -> Void) {
        busy = words
        said = ""
        Task {
            let done = await Task.detached { Result { try job() } }.value
            busy = ""
            switch done {
            case let .success(next): photo = next; box = box; then(next)
            case let .failure(problem): said = problem.localizedDescription
            }
        }
    }
    /// What to save, worked out only then.
    var finished: @Sendable () throws -> Photo {
        let photo = photo, box = box, wide = wide, high = high
        return {
            guard var one = photo else { throw Photo.Problem(errorDescription: "The photo isn't open yet") }
            try one.crop(box, wide: wide, high: high)
            return one
        }
    }
}

final class PhotoWindow: NSWindow, NSWindowDelegate {
    private static var windows: [PhotoWindow] = []

    static func open(_ file: URL, save: @escaping (@escaping @Sendable () throws -> Photo) -> Void) {
        let window = PhotoWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = file.lastPathComponent
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 720, height: 420)
        window.delegate = window
        let view = PhotoView(desk: PhotoDesk(file), save: { [weak window] in save($0); window?.close() }, close: { [weak window] in window?.close() })
        window.contentView = NSHostingView(rootView: view.font(.system(size: 13)).foregroundStyle(bright).buttonStyle(.plain).environment(\.colorScheme, .dark).tint(warm))
        window.center()
        windows.append(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_: Notification) { Self.windows.removeAll { $0 === self } }
}

private struct PhotoView: View {
    @StateObject var desk: PhotoDesk
    let save: (@escaping @Sendable () throws -> Photo) -> Void, close: () -> Void
    @State private var held: (box: CGRect, grip: (x: Int, y: Int))?

    init(desk: PhotoDesk, save: @escaping (@escaping @Sendable () throws -> Photo) -> Void, close: @escaping () -> Void) {
        _desk = StateObject(wrappedValue: desk)
        (self.save, self.close) = (save, close)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(desk.file.lastPathComponent).foregroundStyle(quiet).lineLimit(1).frame(height: 28).padding(.horizontal, 90)
            GeometryReader { area in
                if let image = desk.photo?.image {
                    let fit = min(area.size.width / CGFloat(image.width), area.size.height / CGFloat(image.height), 1), size = CGSize(width: CGFloat(image.width) * fit, height: CGFloat(image.height) * fit)
                    picture(image, size).frame(width: size.width, height: size.height).position(x: area.size.width / 2, y: area.size.height / 2)
                }
            }
            .padding(EdgeInsets(top: 20, leading: 28, bottom: 16, trailing: 28)) // clear of the title bar, which would move the window instead of the edge
            Text(desk.busy.isEmpty ? desk.said.isEmpty ? "Drag the edges to crop. Your original stays as it is." : desk.said : desk.busy).foregroundStyle(desk.busy.isEmpty && desk.said.isEmpty ? quiet : warm).font(.system(size: 12))
            tools.disabled(desk.photo == nil || !desk.busy.isEmpty).padding(EdgeInsets(top: 12, leading: 24, bottom: 20, trailing: 24))
        }
        .background(Frost().overlay(Color(nsColor: NSColor(hex: "#04080f")).opacity(0.62))).ignoresSafeArea()
        .background { Button("Close", action: close).keyboardShortcut("w").opacity(0).accessibilityHidden(true) }
    }

    private func picture(_ image: CGImage, _ size: CGSize) -> some View {
        let box = CGRect(x: desk.box.minX * size.width, y: desk.box.minY * size.height, width: desk.box.width * size.width, height: desk.box.height * size.height)
        return Image(decorative: image, scale: 1).resizable()
            .overlay { Path { $0.addRect(CGRect(origin: .zero, size: size)); $0.addRect(box) }.fill(.black.opacity(0.6), style: FillStyle(eoFill: true)) }
            .overlay { Path(box).stroke(.white.opacity(0.9), lineWidth: 1) }
            .overlay {
                Path { path in // a short bar at each corner
                    for x in [box.minX, box.maxX] { for y in [box.minY, box.maxY] {
                        let in_ = (x: x == box.minX ? 16.0 : -16.0, y: y == box.minY ? 16.0 : -16.0)
                        path.move(to: CGPoint(x: x + in_.x, y: y)); path.addLine(to: CGPoint(x: x, y: y)); path.addLine(to: CGPoint(x: x, y: y + in_.y))
                    } }
                }.stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            .contentShape(Rectangle().inset(by: -14))
            .gesture(DragGesture(minimumDistance: 1).onChanged { drag in
                let from = held ?? (desk.box, grip(box, at: drag.startLocation, within: 18))
                held = from
                desk.box = cropped(from.box, from.grip, by: CGSize(width: drag.translation.width / size.width, height: drag.translation.height / size.height))
            }.onEnded { _ in held = nil })
            .accessibilityElement().accessibilityLabel("The photo, cropped to \(desk.wide) by \(desk.high)")
    }

    private var tools: some View {
        HStack(spacing: 10) {
            Button("Turn") { desk.turn() }.buttonStyle(Pill()).help("A quarter turn to the right").keyboardShortcut("r")
            Button("Remove Background") { desk.cutOut() }.buttonStyle(Pill())
            HStack(spacing: 6) {
                SizeField(name: "Width", now: desk.wide) { desk.widen($0) }
                Text("×").foregroundStyle(quiet)
                SizeField(name: "Height", now: desk.high) { desk.heighten($0) }
            }
            .padding(.leading, 8)
            if desk.changed { Button("Start Over") { desk.startOver() }.foregroundStyle(quiet).padding(.leading, 8) }
            Spacer(minLength: 0)
            Button("Save a Copy") { save(desk.finished) }.buttonStyle(Pill(fill: .white, ink: .black)).keyboardShortcut("s").disabled(!desk.changed).opacity(desk.changed ? 1 : 0.4)
        }
    }
}

/// A width or height that counts as it's typed, so Save never misses the last number.
private struct SizeField: View {
    let name: String, now: Int, set: (Int) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        TextField(name, text: $text).textFieldStyle(.plain).labelsHidden().multilineTextAlignment(.center).monospacedDigit().focused($typing)
            .frame(width: 62, height: 34).background(Capsule().fill(.white.opacity(0.08))).contentShape(Capsule()).onTapGesture { typing = true }.accessibilityLabel(name)
            .onAppear { text = String(now) }
            .onChange(of: text) { if let size = Int(text), size != now { set(size) } }
            .onChange(of: now) { if Int(text) != now { text = String(now) } }
            .onChange(of: typing) { if !typing { text = String(now) } }
    }
}

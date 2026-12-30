import AppKit
import ScreenCaptureKit
import Vision

/// Reads the words in the window under the pointer. The picture stays in memory and is dropped at once.
enum ScreenReader {
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// macOS prepares its text reader the first time each version of an app uses it, which takes half a minute. Better before it is needed.
    static func warm() {
        Task.detached(priority: .utility) {
            let space = CGColorSpaceCreateDeviceGray()
            guard let blank = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: 0)?.makeImage() else { return }
            _ = try? words(in: blank)
        }
    }

    static func read() async throws -> String {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let pointer = CGEvent(source: nil)?.location ?? .zero
        // Front to back, which ScreenCaptureKit does not promise.
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = list.filter { $0[kCGWindowLayer as String] as? Int == 0 && $0[kCGWindowOwnerPID as String] as? Int32 != getpid() }
        func holds(_ w: [String: Any]) -> Bool {
            (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?.contains(pointer) == true
        }
        let id = (windows.first(where: holds) ?? windows.first)?[kCGWindowNumber as String] as? UInt32
        guard let window = content.windows.first(where: { $0.windowID == id }) else { return "" }
        let filter = SCContentFilter(desktopIndependentWindow: window), config = SCStreamConfiguration()
        config.width = Int(window.frame.width * 2) // small print needs the detail
        config.height = Int(window.frame.height * 2)
        config.showsCursor = false
        return try words(in: try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
    }

    static func words(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

import AppKit
import CoreImage
import ImageIO
import IOSurface
import RidgelineCore

/// The mountain photo, its cutout, and the versions of the cutout lit for each sky.
enum Pictures {
    static let folder = Bundle.main.resourceURL ?? URL(fileURLWithPath: "Resources")
    static func mountain(_ peak: Peak) -> CGImage? { load("mountain\(peak.file).jpg") }

    private struct Held { weak var art: IOSurface? }
    private static var shown: [String: Held] = [:]
    /// A picture ready for the screen, kept only while something shows it. macOS draws straight from this memory, where a CGImage would be there twice.
    static func art(_ key: String, _ make: () -> CGImage?) -> IOSurface? {
        if let art = shown[key]?.art { return art }
        shown = shown.filter { $0.value.art != nil }
        tidySoon()
        return autoreleasepool { draw(key, make) }
    }
    /// What was only needed to make the pictures goes back to macOS, which otherwise leaves it with Ridgeline for good.
    static func tidySoon() {
        guard !tidying else { return } // never put off, or a new picture every few seconds would mean it never happens
        tidying = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { tidying = false; malloc_zone_pressure_relief(nil, 0) }
    }
    private static var tidying = false
    private static func surface(_ width: Int, _ height: Int) -> IOSurface? {
        let art = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA])
        art?.setAttachment(CGColorSpace.sRGB, forKey: kIOSurfaceColorSpace as String)
        return art
    }
    private static func draw(_ key: String, _ make: () -> CGImage?) -> IOSurface? {
        guard let picture = make(), let art = surface(picture.width, picture.height) else { return nil }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        art.lock(options: [], seed: nil)
        defer { art.unlock(options: [], seed: nil) }
        guard let context = CGContext(data: art.baseAddress, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: art.bytesPerRow, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        shown[key] = Held(art: art)
        return art
    }

    private static func load(_ name: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(folder.appendingPathComponent(name) as CFURL, nil) else { return nil }
        // macOS 26 never gives back about 28 MB each time it draws the climber's sheet straight from the file. Copying the pixels out first doesn't have that.
        guard let lazy = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary), let pixels = lazy.dataProvider?.data, let space = lazy.colorSpace, let held = CGDataProvider(data: pixels) else { return nil }
        return CGImage(width: lazy.width, height: lazy.height, bitsPerComponent: lazy.bitsPerComponent, bitsPerPixel: lazy.bitsPerPixel, bytesPerRow: lazy.bytesPerRow, space: space,
                       bitmapInfo: lazy.bitmapInfo, provider: held, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Brightens or dims the cutout, then lays a colored light over the snow.
    static func peak(_ mountain: Peak, for sky: Sky, focus: Bool, aurora: Bool = false, rain: Bool = false) -> CGImage? {
        guard let peak = load("peak\(mountain.file).webp") else { return nil }
        typealias Stop = (at: CGFloat, color: CGColor)
        let (gain, from, to, stops): (CGFloat, CGPoint, CGPoint, [Stop]) = switch (focus, sky) {
        case (false, _) where rain: (0.78, .zero, CGPoint(x: 0, y: 1), [(0, cgColor("#5b6775", 0.35)), (1, cgColor("#5b6775", 0.35))])
        case (true, _) where aurora: (0.6, CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1),
                                      [(0.2, cgColor("#6dffc4", 0.75)), (0.45, cgColor("#3fa8a0", 0.5)), (0.8, cgColor("#0b1528", 0.4))])
        case (true, _): (0.74, CGPoint(x: 0, y: 0.4), CGPoint(x: 1, y: 0.6),
                         [(0.3, cgColor("#5a82ff", 0.5)), (0.62, cgColor("#aa78ff", 0.75)), (1, cgColor("#14b8a6", 0.4))])
        case (_, .dawn): (1.4, CGPoint(x: 0, y: 0.35), CGPoint(x: 1, y: 0.65),
                          [(0.46, cgColor("#ffaa6e", 0)), (0.62, cgColor("#ffa060", 0.8)), (0.92, cgColor("#ff965a", 0))])
        case (_, .day): (1, .zero, .zero, [])
        case (_, .dusk): (1.12, CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1),
                          [(0.2, cgColor("#ff6e5c", 0)), (0.27, cgColor("#ff705c", 0.95)), (0.44, cgColor("#f0606e", 0.55)), (0.62, cgColor("#c85078", 0))])
        case (_, .night): (0.82, CGPoint(x: 0, y: 0.4), CGPoint(x: 1, y: 0.6),
                           [(0.48, cgColor("#bed2ff", 0)), (0.66, cgColor("#bed2ff", 0.4)), (0.9, cgColor("#bed2ff", 0))])
        }
        if stops.isEmpty { return peak }

        let plain = CIContext(options: [.workingColorSpace: NSNull()])
        let input = CIImage(cgImage: peak)
        let bright = input.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0),
        ])
        let area = CGRect(x: 0, y: 0, width: peak.width, height: peak.height), space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let base = plain.createCGImage(bright, from: input.extent),
              let context = CGContext(data: nil, width: peak.width, height: peak.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let light = CGGradient(colorsSpace: space, colors: stops.map(\.color) as CFArray, locations: stops.map(\.at)) else { return peak }
        let place = { (p: CGPoint) in CGPoint(x: p.x * area.width, y: (1 - p.y) * area.height) }
        context.draw(base, in: area)
        context.setBlendMode(.softLight)
        context.drawLinearGradient(light, start: place(from), end: place(to), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.setBlendMode(.destinationIn) // the light stays on the mountain
        context.draw(peak, in: area)
        return context.makeImage()
    }

    /// The cutout in low sun of one color.
    static func sunlit(_ mountain: Peak, _ color: NSColor) -> CGImage? {
        guard let peak = load("peak\(mountain.file).webp") else { return nil }
        let bright = CIImage(cgImage: peak).applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 2.05 * color.redComponent, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 2.05 * pow(color.greenComponent, 2), z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 2.05 * pow(color.blueComponent, 2), w: 0),
        ])
        return mixer.createCGImage(bright, from: bright.extent)
    }

    private static var clouds: [String: CGImage] = [:]
    static func cloud(_ name: String) -> CGImage? {
        if clouds[name] == nil { clouds[name] = load(name + ".webp") }
        return clouds[name]
    }
    /// The clouds a panel came out of, once it has.
    static func forgetClouds() { clouds = [:] }

    private static let mixer = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false]) // one for all: each keeps its own memory

    /// The tent and the climber were drawn by moonlight, so they're brightened to match the sky. `scale` makes a sheet smaller when the screen can't show all of it.
    static func sprite(_ name: String, _ sky: Sky, scale: Double = 1, dim: Double = 1, change: ((String, CIImage) -> CIImage)? = nil) -> CGImage? {
        guard let picture = load(name + ".webp") else { return nil }
        return mixer.createCGImage(lit(name, picture, sky, scale, dim, change), from: CGRect(x: 0, y: 0, width: (Double(picture.width) * scale).rounded(), height: (Double(picture.height) * scale).rounded())) ?? picture
    }
    private static func lit(_ name: String, _ picture: CGImage, _ sky: Sky, _ scale: Double, _ dim: Double, _ change: ((String, CIImage) -> CIImage)?) -> CIImage {
        let (full, r, b) = [Sky.night: (1.5, 1.0, 1.0), .dawn: (2.0, 1.12, 0.92), .day: (2.6, 1.05, 0.96), .dusk: (1.7, 1.15, 0.9)][sky]!
        let plain = CIImage(cgImage: picture), gain = full * dim
        let bright = (change?(name, plain) ?? plain).applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: gain * r, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: gain * b, w: 0),
        ])
        return scale < 1 ? bright.transformed(by: CGAffineTransform(scaleX: scale, y: scale), highQualityDownsample: true) : bright
    }

    /// The climber in what they're wearing today.
    static func climber(_ name: String, _ sky: Sky, _ outfit: Wear, scale: Double = 1) -> CGImage? {
        sprite(name, sky, scale: scale, change: outfit == Wear() ? nil : { outfit.dress($0, $1) { load($0 + ".webp") } })
    }

    /// The same, straight into memory the screen draws from: these are up to 100 MB each, so there's no copy in between. Works on any thread; `art` is told about it on the main one.
    static func sheet(_ name: String, _ sky: Sky, _ outfit: Wear) -> IOSurface? {
        defer { malloc_zone_pressure_relief(nil, 0) } // what opening them took, up to 400 MB, goes back right away
        return autoreleasepool {
            defer { mixer.clearCaches() }
            guard let picture = load(name + ".webp"), let art = surface(picture.width, picture.height) else { return nil }
            let change = outfit == Wear() ? nil : { (name: String, plain: CIImage) in outfit.dress(name, plain) { load($0 + ".webp") } }
            mixer.render(lit(name, picture, sky, 1, 1, change), to: art, bounds: CGRect(x: 0, y: 0, width: picture.width, height: picture.height), colorSpace: nil)
            return art
        }
    }
    static func sheet(_ key: String, _ make: () -> IOSurface?) -> IOSurface? {
        if let art = shown[key]?.art { return art }
        shown = shown.filter { $0.value.art != nil }
        tidySoon()
        let art = make()
        shown[key] = Held(art: art)
        return art
    }

    private static func pixels(_ name: String) -> [UInt8]? {
        guard let picture = load(name + ".webp") else { return nil }
        var data = [UInt8](repeating: 0, count: picture.width * picture.height * 4)
        data.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        }
        return data
    }
    private static let moonColor = pixels("moon"), moonShape = pixels("moon-shape")
    private static var moonNow: (phase: Double, picture: CGImage)?

    /// NASA's map of the near side and the real heights of its craters, lit by the sun from where it is tonight. The dark part keeps the faint light Earth sends back.
    static func moon(_ phase: Double) -> CGImage? {
        if let now = moonNow, now.phase == phase { return now.picture }
        let side = 512, turn = phase * 2 * .pi
        guard let color = moonColor, let shape = moonShape, color.count == side * side * 4, shape.count == color.count else { return nil }
        let sun = (x: Float(sin(turn)), y: Float(0.03), z: Float(-cos(turn))), all = 1 - expf(-1.7 * 1.25)
        var out = [UInt8](repeating: 0, count: color.count)
        for row in 0..<side { for column in 0..<side {
            let i = (row * side + column) * 4, x = (Float(column) + 0.5) / Float(side) * 2 - 1, y = 1 - (Float(row) + 0.5) / Float(side) * 2, far = (x * x + y * y).squareRoot()
            let cover = min(max((1 - far) * Float(side) / 2 + 0.5, 0), 1)
            guard cover > 0 else { continue }
            let z = max(1 - far * far, 0).squareRoot(), rim = min(z / 0.25, 1) // right at the edge the heights are seen too flat to trust
            func bump(_ c: Int, _ plain: Float) -> Float { plain + (Float(shape[i + c]) / 127.5 - 1 - plain) * rim }
            let straight = max(bump(0, x) * sun.x + bump(1, y) * sun.y + bump(2, z) * sun.z, 0), day = min(max((x * sun.x + y * sun.y + z * sun.z) * 9 + 0.35, 0), 1)
            // Moon dust sends light back the way it came, so a full moon is as bright at its edge as in its middle.
            let light = straight / (straight + max(z, 0.02)) * 2 * day * 0.8 + straight * 0.2
            let gray = (Float(color[i]) + Float(color[i + 1]) + Float(color[i + 2])) / 765
            for (c, tint, earth) in [(0, Float(1.05), Float(0.03)), (1, 1, 0.04), (2, 0.93, 0.058)] {
                let dust = powf((gray * 0.55 + Float(color[i + c]) / 255 * 0.45) / 0.62, 1.35)
                out[i + c] = UInt8(min((1 - expf(-1.7 * 1.02 * dust * (light * tint + earth))) / all, 1) * cover * 255)
            }
            out[i + 3] = UInt8(cover * 255)
        } }
        guard let picture = CGDataProvider(data: Data(out) as CFData).flatMap({
            CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }) else { return nil }
        moonNow = (phase, picture)
        return picture
    }

    /// Curtains of light, small on purpose: stretching the picture is what makes them soft.
    static let aurora: CGImage? = {
        let (width, height) = (240, 100)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for x in 0..<width {
            let t = Double(x)
            let ray = pow(0.5 + 0.5 * sin(t * 0.33 + 3 * sin(t * 0.045)), 2) * (0.45 + 0.55 * sin(t * 0.021 + 0.6) * sin(t * 0.021 + 0.6))
            let foot = 78 + 10 * sin(t * 0.05) + 5 * sin(t * 0.13)
            for y in 0..<height {
                let up = (foot - Double(y)) / 62
                let strength = up < 0 ? max(0, 1 + up * 7) : max(0, 1 - up)
                let alpha = min(1, ray * strength * strength * 0.85), high = min(max(up, 0), 1)
                let color = [92 + 40 * high, 240 - 110 * high, 178 + 60 * high]
                for c in 0..<3 { pixels[(y * width + x) * 4 + c] = UInt8(min(255, color[c] * alpha)) }
                pixels[(y * width + x) * 4 + 3] = UInt8(255 * alpha)
            }
        }
        return CGDataProvider(data: Data(pixels) as CFData).flatMap {
            CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }()

    static let flake: CGImage? = {
        let context = CGContext(data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(.white)
        context?.fillEllipse(in: CGRect(x: 4, y: 4, width: 16, height: 16))
        return context?.makeImage()
    }()

    static let rainTall = 2000.0, rainLean = 320.0
    static func farRain() -> CGImage? { rain(400, length: 34, width: 0.9, alpha: 0.32) }
    static func nearRain() -> CGImage? { rain(110, length: 62, width: 1.5, alpha: 0.45) }

    /// A square of slanted drops. Ones that cross the bottom carry on at the top, so copies join without a seam.
    private static func rain(_ count: Int, length: CGFloat, width: CGFloat, alpha: CGFloat) -> CGImage? {
        let context = CGContext(data: nil, width: Int(rainTall), height: Int(rainTall), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setStrokeColor(CGColor(srgbRed: 0.87, green: 0.91, blue: 0.96, alpha: alpha))
        context?.setLineWidth(width)
        context?.setLineCap(.round)
        for _ in 0..<count {
            let x = CGFloat.random(in: 0...rainTall), y = CGFloat.random(in: 0...rainTall), long = length * .random(in: 0.7...1.3)
            for copy in [0.0, 1] { // measured from the bottom, leaning the way it falls
                context?.move(to: CGPoint(x: x + copy * rainLean, y: y + copy * rainTall))
                context?.addLine(to: CGPoint(x: x + copy * rainLean - long * rainLean / rainTall, y: y + copy * rainTall - long))
            }
        }
        context?.strokePath()
        return context?.makeImage()
    }

    // MARK: Your own photo

    /// Our own copy, so it survives the original being moved.
    static let ownPhoto = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Ridgeline/photo")

    static func saveOwnPhoto(_ url: URL) throws {
        let data = try Data(contentsOf: url)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0
        else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: ownPhoto.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: ownPhoto, options: .atomic)
    }

    static func loadOwnPhoto() -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(ownPhoto as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 4500,
        ] as CFDictionary)
    }
}

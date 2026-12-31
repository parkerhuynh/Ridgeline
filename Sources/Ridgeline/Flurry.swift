import AppKit
import Metal

/// Snow, petals, leaves and lanterns. The graphics chip draws every one of them from a single small picture in one go (GPU instancing),
/// and works out where each belongs from its number and the time, so nothing is stored or moved here.
final class Flurry: CAMetalLayer {
    /// One depth of the fall: near things are larger and faster. Laid out as the shader reads it.
    struct Depth {
        var count: Int
        var size, speed, alpha: Float
        var drift: Float = 0, sway: Float = 10, spin: Float = 0, tumble: Float = 0
    }
    private struct Kind { var size, speed, alpha, drift, sway, spin, tumble, up, top, height, tall, pictures: Float }
    private struct World { var size: SIMD2<Float>, time: Float }

    private static let chip = MTLCreateSystemDefaultDevice(), queue = chip?.makeCommandQueue()
    private static let line = DispatchQueue(label: "flurry", qos: .utility)
    private static let look: MTLRenderPipelineState? = {
        guard let chip, let code = try? chip.makeLibrary(source: shader, options: nil) else { return nil }
        let look = MTLRenderPipelineDescriptor()
        look.vertexFunction = code.makeFunction(name: "place")
        look.fragmentFunction = code.makeFunction(name: "paint")
        let color = look.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor) = (.one, .one)
        (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, .oneMinusSourceAlpha)
        return try? chip.makeRenderPipelineState(descriptor: look)
    }()

    private var kinds: [(Kind, Int)] = [], sheet: MTLTexture?, link: CADisplayLink?
    private let free = DispatchSemaphore(value: 1)

    /// Falls from `top` for `height`, or rises that far with `up`. The pictures must all be one size.
    init?(_ pictures: [CGImage?], _ depths: [Depth], up: Bool = false, top: Double = -40, height: Double = 980) {
        let pictures = pictures.compactMap { $0 }
        guard Self.look != nil, let first = pictures.first, let sheet = Self.sheet(pictures) else { return nil }
        super.init()
        self.sheet = sheet
        kinds = depths.map { (Kind(size: $0.size, speed: $0.speed, alpha: $0.alpha, drift: $0.drift, sway: $0.sway, spin: $0.spin, tumble: $0.tumble, up: up ? 1 : 0,
                                   top: Float(top), height: Float(height), tall: Float(first.height) / Float(first.width), pictures: Float(pictures.count)), $0.count) }
        device = Self.chip
        pixelFormat = .bgra8Unorm
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isOpaque = false
        framebufferOnly = true
        frame = CGRect(origin: .zero, size: Stage.size)
        drawableSize = CGSize(width: Stage.size.width * 1.5, height: Stage.size.height * 1.5)
        actions = ["contents": NSNull()]
        let link = MainActor.assumeIsolated { NSScreen.main?.displayLink(target: Pull(self), selector: #selector(Pull.pull)) }
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        link?.add(to: .main, forMode: .common)
        self.link = link
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }
    deinit { link?.invalidate() }

    /// The link holds on to what it calls, so it calls this and not the layer.
    private final class Pull: NSObject {
        weak var layer: Flurry?
        init(_ layer: Flurry) { self.layer = layer }
        @objc func pull() { layer?.draw() }
    }

    /// Keeps one frame while the scenery is still.
    var resting = false { didSet { link?.isPaused = resting; if resting { draw() } } }

    private func draw() {
        // Never waits for the screen: if the last frame is still being made, this one is skipped.
        guard let sheet, free.wait(timeout: .now()) == .success else { return }
        // The layer's own clock, so it stops and goes on with the scene around it.
        let world = World(size: SIMD2(Float(Stage.size.width), Float(Stage.size.height)), time: Float(convertTime(CACurrentMediaTime(), from: nil).truncatingRemainder(dividingBy: 20000)))
        let kinds = self.kinds, free = self.free
        Self.line.async { [weak self] in
            defer { free.signal() }
            var world = world
            guard let look = Self.look, let frame = self?.nextDrawable(), let work = Self.queue?.makeCommandBuffer() else { return }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = frame.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            guard let brush = work.makeRenderCommandEncoder(descriptor: pass) else { return }
            brush.setRenderPipelineState(look)
            brush.setVertexBytes(&world, length: MemoryLayout<World>.stride, index: 0)
            brush.setFragmentTexture(sheet, index: 0)
            for (kind, count) in kinds where count > 0 {
                var kind = kind
                brush.setVertexBytes(&kind, length: MemoryLayout<Kind>.stride, index: 1)
                brush.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
            }
            brush.endEncoding()
            work.present(frame)
            work.commit()
        }
    }

    private static func sheet(_ pictures: [CGImage]) -> MTLTexture? {
        let wide = pictures[0].width, high = pictures[0].height, plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: wide, height: high, mipmapped: true)
        plan.textureType = .type2DArray
        plan.arrayLength = pictures.count
        guard let sheet = chip?.makeTexture(descriptor: plan) else { return nil }
        for (n, picture) in pictures.enumerated() {
            guard let c = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            c.draw(picture, in: CGRect(x: 0, y: 0, width: wide, height: high))
            guard let data = c.data else { return nil }
            sheet.replace(region: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0, slice: n, withBytes: data, bytesPerRow: wide * 4, bytesPerImage: wide * high * 4)
        }
        let work = queue?.makeCommandBuffer(), copy = work?.makeBlitCommandEncoder()
        copy?.generateMipmaps(for: sheet)
        copy?.endEncoding()
        work?.commit()
        return sheet
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Kind { float size, speed, alpha, drift, sway, spin, tumble, up, top, height, tall, pictures; };
    struct World { float2 size; float time; };
    struct One { float4 at [[position]]; float2 uv; float alpha, light; uint picture [[flat]]; };

    static float luck(uint i, uint k) {
        uint h = i * 374761393u + k * 668265263u;
        h = (h ^ (h >> 13)) * 1274126177u;
        return float((h ^ (h >> 16)) & 0xffffffu) / 16777216.0;
    }

    vertex One place(uint corner [[vertex_id]], uint i [[instance_id]], constant World &w [[buffer(0)]], constant Kind &k [[buffer(1)]]) {
        float speed = k.speed * (0.7 + 0.6 * luck(i, 1)), way = luck(i, 3) + w.time * speed / k.height, along = fract(way);
        uint lap = i + uint(way) * 7919u;                          // a new place to start from each time around
        float age = along * k.height / speed, slide = k.drift * k.height / speed;
        float x = luck(lap, 4) * (w.size.x + 120 + abs(slide)) - 60 - max(slide, 0.0) + k.drift * age + sin(w.time * (0.4 + 0.5 * luck(i, 5)) + 6.283 * luck(i, 6)) * k.sway;
        float y = k.up > 0 ? k.top - along * k.height : k.top + along * k.height;
        float size = k.size * (0.6 + 0.8 * luck(i, 2)) * (k.up > 0 ? 1 - 0.35 * along : 1);
        float2 uv = float2(corner & 1, corner >> 1), p = (uv - 0.5) * size * float2(1, k.tall);
        float turn = 6.283 * luck(i, 9) + w.time * k.tumble * (0.6 + 0.8 * luck(i, 10)), lean = 6.283 * luck(i, 7) * (k.spin > 0 ? 1.0 : 0.0) + w.time * k.spin * (luck(i, 8) * 2 - 1);
        float face = k.tumble > 0 ? cos(turn) : 1;                 // turning over in the air
        p.y *= face;
        p = float2(p.x * cos(lean) - p.y * sin(lean), p.x * sin(lean) + p.y * cos(lean)) + float2(x, y);
        One o;
        o.at = float4(p.x / w.size.x * 2 - 1, 1 - p.y / w.size.y * 2, 0, 1);
        o.uv = uv;
        o.alpha = k.alpha * (0.75 + 0.25 * luck(i, 11)) * (k.up > 0 ? smoothstep(0.0, 0.03, along) * (1 - smoothstep(0.45, 1.0, along)) : 1);
        o.light = k.tumble > 0 ? 0.72 + 0.28 * abs(face) * (face > 0 ? 1.0 : 0.6) : 1;
        o.picture = uint(luck(i, 12) * k.pictures);
        return o;
    }

    fragment float4 paint(One o [[stage_in]], texture2d_array<float> sheet [[texture(0)]]) {
        constexpr sampler soft(filter::linear, mip_filter::linear);
        float4 c = sheet.sample(soft, o.uv, o.picture);
        return float4(c.rgb * o.light, c.a) * o.alpha;
    }
    """
}

import AppKit
import Metal

/// A layer the graphics chip draws again for every frame. It keeps the layer's own clock, so it stops and goes on with the scene around it.
class Live: CAMetalLayer {
    static let chip = MTLCreateSystemDefaultDevice(), queue = chip?.makeCommandQueue()
    static let line = DispatchQueue(label: "live", qos: .utility)
    private var link: CADisplayLink?
    private let free = DispatchSemaphore(value: 1)

    /// A way to draw, from Metal source. Colors come out multiplied by alpha.
    static func style(_ source: String, _ vertex: String, _ fragment: String) -> MTLRenderPipelineState? {
        guard let chip else { return nil }
        do {
            let code = try chip.makeLibrary(source: source, options: nil), look = MTLRenderPipelineDescriptor(), color = look.colorAttachments[0]!
            look.vertexFunction = code.makeFunction(name: vertex)
            look.fragmentFunction = code.makeFunction(name: fragment)
            color.pixelFormat = .bgra8Unorm
            color.isBlendingEnabled = true
            (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor) = (.one, .one)
            (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, .oneMinusSourceAlpha)
            return try chip.makeRenderPipelineState(descriptor: look)
        } catch { NSLog("The graphics chip can't draw \(fragment): \(error.localizedDescription)"); return nil }
    }

    init(_ frame: CGRect, sharp: CGFloat) {
        super.init()
        device = Self.chip
        pixelFormat = .bgra8Unorm
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isOpaque = false
        framebufferOnly = true
        self.frame = frame
        drawableSize = CGSize(width: frame.width * sharp, height: frame.height * sharp)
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
        weak var layer: Live?
        init(_ layer: Live) { self.layer = layer }
        @objc func pull() { layer?.draw() }
    }

    /// Keeps one frame while the scenery is still.
    var resting = false { didSet { link?.isPaused = resting; if resting { draw() } } }

    /// Work for the chip before the frame, then the frame itself. Both run away from the main thread.
    func prepare(_ work: MTLCommandBuffer, _ time: Float) {}
    func paint(_ brush: MTLRenderCommandEncoder, _ time: Float) {}

    private func draw() {
        // Never waits for the screen: if the last frame is still being made, this one is skipped.
        guard free.wait(timeout: .now()) == .success else { return }
        let time = Float(convertTime(CACurrentMediaTime(), from: nil).truncatingRemainder(dividingBy: 20000)), free = self.free
        Self.line.async { [weak self] in
            defer { free.signal() }
            guard let self, let frame = self.nextDrawable(), let work = Self.queue?.makeCommandBuffer() else { return }
            self.prepare(work, time)
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = frame.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            guard let brush = work.makeRenderCommandEncoder(descriptor: pass) else { return }
            self.paint(brush, time)
            brush.endEncoding()
            work.present(frame)
            work.commit()
        }
    }
}

/// Hot gas over burning wood, worked out as it burns: heat rises, pulls the air in after it, curls and cools. It never plays the same twice.
/// Every flame on screen shows the same gas, so it's only worked out once a frame.
private final class Gas {
    static let shared = Gas()
    static let wide = 128, tall = 224
    private struct Now { var time: Float, dt: Float }
    private let steps: [String: MTLComputePipelineState]
    private var flow: [MTLTexture] = [], heat: [MTLTexture] = [], push: [MTLTexture] = [], spread: MTLTexture?
    private var last = 0.0, time: Float = 0
    var picture: MTLTexture? { heat.first }

    private init?() {
        guard let chip = Live.chip, let code = try? chip.makeLibrary(source: Self.source, options: nil) else { NSLog("The graphics chip can't work out fire"); return nil }
        var steps: [String: MTLComputePipelineState] = [:]
        for name in ["burn", "curl", "swell", "press", "settle", "carry"] {
            guard let made = code.makeFunction(name: name).flatMap({ try? chip.makeComputePipelineState(function: $0) }) else { return nil }
            steps[name] = made
        }
        self.steps = steps
        func field(_ format: MTLPixelFormat) -> MTLTexture? {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: Self.wide, height: Self.tall, mipmapped: false)
            plan.usage = [.shaderRead, .shaderWrite, .renderTarget]
            plan.storageMode = .private
            return chip.makeTexture(descriptor: plan)
        }
        flow = (0..<2).compactMap { _ in field(.rg16Float) }
        heat = (0..<2).compactMap { _ in field(.r16Float) }
        push = (0..<2).compactMap { _ in field(.r16Float) }
        spread = field(.r16Float)
        guard flow.count + heat.count + push.count == 6, spread != nil, let work = Live.queue?.makeCommandBuffer() else { return nil }
        for one in flow + heat + push { // new memory holds whatever was there before
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = one
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            work.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        }
        // Two seconds of burning, so it's never seen being lit.
        for _ in 0..<120 { step(work) }
        work.commit()
    }

    func burn(_ work: MTLCommandBuffer) {
        let now = CACurrentMediaTime()
        guard now - last > 0.025 else { return } // another flame already did this frame
        last = now
        step(work)
        step(work)
    }

    private func step(_ work: MTLCommandBuffer) {
        guard let hand = work.makeComputeCommandEncoder() else { return }
        var now = Now(time: time, dt: 1.0 / 60)
        time += now.dt
        if time > 5000 { time = 0 }
        func run(_ name: String, _ fields: [MTLTexture?]) {
            hand.setComputePipelineState(steps[name]!)
            for (at, field) in fields.enumerated() { hand.setTexture(field, index: at) }
            hand.setBytes(&now, length: MemoryLayout<Now>.stride, index: 0)
            hand.dispatchThreadgroups(MTLSize(width: Self.wide / 8, height: Self.tall / 8, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        }
        run("burn", [flow[0], heat[0], flow[1], heat[1]])
        run("curl", [flow[1], flow[0]])
        run("swell", [flow[0], spread])
        for _ in 0..<12 { run("press", [push[0], spread, push[1]]); run("press", [push[1], spread, push[0]]) }
        run("settle", [flow[0], push[0], flow[1]])
        run("carry", [flow[1], heat[1], flow[0], heat[0]])
        hand.endEncoding()
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Now { float time, dt; };
    constant float2 size = float2(128, 224);
    typedef texture2d<float, access::read> In;
    typedef texture2d<float, access::write> Out;

    static float luck(int i, int j, uint k) {
        uint h = uint(i) * 374761393u + uint(j) * 1103515245u + k * 668265263u;
        h = (h ^ (h >> 13)) * 1274126177u;
        return float((h ^ (h >> 16)) & 0xffffffu) / 16777216.0;
    }
    static float noise(float x, float t, uint k) {
        float2 i = floor(float2(x, t)), f = float2(x, t) - i;
        f = f * f * (3 - 2 * f);
        int a = int(i.x), b = int(i.y);
        return mix(mix(luck(a, b, k), luck(a + 1, b, k), f.x), mix(luck(a, b + 1, k), luck(a + 1, b + 1, k), f.x), f.y);
    }
    static uint2 near(int2 p) { return uint2(clamp(p, int2(0), int2(size) - 1)); }
    // Fuel along the logs, in tongues that wander.
    static float fuel(float2 p, float t) {
        float a = (p.x - size.x / 2) / (size.x * 0.215), b = (p.y - 9) / 7, n = noise(p.x / 11, t * 3.2, 1) * 0.6 + noise(p.x / 5, t * 6, 2) * 0.4;
        return exp(-a * a * a * a) * exp(-b * b) * clamp(n * 2.5 - 0.45, 0.0, 1.35) * (0.85 + 0.3 * noise(0, t * 1.3, 5));
    }
    static float spin(In flow, int2 p) {
        return (flow.read(near(p + int2(1, 0))).y - flow.read(near(p - int2(1, 0))).y - flow.read(near(p + int2(0, 1))).x + flow.read(near(p - int2(0, 1))).x) / 2;
    }

    kernel void burn(In flow [[texture(0)]], In heat [[texture(1)]], Out flowOut [[texture(2)]], Out heatOut [[texture(3)]], constant Now &w [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
        float2 p = float2(at), v = flow.read(at).xy;
        float t = heat.read(at).x;
        t += (max(t, 1.15 * fuel(p, w.time)) - t) * min(1.0, w.dt * 26);
        v.y += w.dt * t * 540;
        v.x += w.dt * (noise(p.y / 38, w.time * 0.7, 9) - 0.5) * 60 * p.y / size.y;
        flowOut.write(float4(v, 0, 0), at);
        heatOut.write(float4(t), at);
    }
    // Small curls die out in a grid this size, so some of their spin is given back.
    kernel void curl(In flow [[texture(0)]], Out out [[texture(1)]], constant Now &w [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
        int2 p = int2(at);
        float s = spin(flow, p);
        float2 g = float2(abs(spin(flow, p + int2(1, 0))) - abs(spin(flow, p - int2(1, 0))), abs(spin(flow, p + int2(0, 1))) - abs(spin(flow, p - int2(0, 1)))) / 2;
        g /= length(g) + 1e-3;
        out.write(float4(flow.read(at).xy + w.dt * 3.2 * s * float2(g.y, -g.x), 0, 0), at);
    }
    kernel void swell(In flow [[texture(0)]], Out out [[texture(1)]], constant Now &w [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
        int2 p = int2(at);
        float d = (flow.read(near(p + int2(1, 0))).x - flow.read(near(p - int2(1, 0))).x + flow.read(near(p + int2(0, 1))).y - flow.read(near(p - int2(0, 1))).y) / 2;
        out.write(float4(d - fuel(float2(at), w.time) * 7), at);
    }
    static float pressed(In push, int2 p) { return p.x < 0 || p.x >= int(size.x) || p.y >= int(size.y) ? 0 : push.read(near(p)).x; } // open air, except the ground
    kernel void press(In push [[texture(0)]], In spread [[texture(1)]], Out out [[texture(2)]], uint2 at [[thread_position_in_grid]]) {
        int2 p = int2(at);
        out.write(float4((pressed(push, p + int2(1, 0)) + pressed(push, p - int2(1, 0)) + pressed(push, p + int2(0, 1)) + pressed(push, p - int2(0, 1)) - spread.read(at).x) / 4), at);
    }
    kernel void settle(In flow [[texture(0)]], In push [[texture(1)]], Out out [[texture(2)]], uint2 at [[thread_position_in_grid]]) {
        int2 p = int2(at);
        float2 v = flow.read(at).xy - float2(pressed(push, p + int2(1, 0)) - pressed(push, p - int2(1, 0)), pressed(push, p + int2(0, 1)) - pressed(push, p - int2(0, 1))) / 2;
        if (at.y == 0) v.y = 0;
        out.write(float4(v, 0, 0), at);
    }
    kernel void carry(texture2d<float, access::sample> flow [[texture(0)]], texture2d<float, access::sample> heat [[texture(1)]], Out flowOut [[texture(2)]], Out heatOut [[texture(3)]], constant Now &w [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
        constexpr sampler soft(filter::linear, address::clamp_to_zero);
        float2 here = float2(at) + 0.5, from = (here - w.dt * flow.sample(soft, here / size).xy) / size;
        float t = heat.sample(soft, from).x, high = clamp((float(at.y) / size.y - 0.45) / 0.5, 0.0, 1.0);
        t -= w.dt * (0.5 * t * t * t + 0.75 * sqrt(max(t, 0.0)) + 0.3 + 1.7 * high * high);
        flowOut.write(float4(clamp(flow.sample(soft, from).xy * 0.996, -900.0, 900.0), 0, 0), at);
        heatOut.write(float4(clamp(t, 0.0, 2.0)), at);
    }
    """
}

/// One view of the burning gas, with sparks that rise off it.
final class Flame: Live {
    private struct Shape { var size: SIMD2<Float>, wide: Float, time: Float, strength: Float, flip: Float, lean: Float = 0 }
    private static let gasLook = style(source, "whole", "glow"), sparkLook = style(source, "spark", "ember")
    private var shape = Shape(size: .zero, wide: 0, time: 0, strength: 1, flip: 0), sparks = 0

    /// `wide` is the width of the gas. It stands on the middle of the layer's bottom edge, with room around it for sparks.
    init?(wide: CGFloat, sharp: CGFloat, strength: Float = 1, mirrored: Bool = false, sparks: Int = 0) {
        guard Self.gasLook != nil, Self.sparkLook != nil, Gas.shared != nil else { return nil }
        let size = CGSize(width: wide * (sparks > 0 ? 2 : 1), height: wide * 1.75 * (sparks > 0 ? 1.5 : 1))
        super.init(CGRect(x: -size.width / 2, y: -size.height, width: size.width, height: size.height), sharp: sharp)
        shape = Shape(size: SIMD2(Float(size.width), Float(size.height)), wide: Float(wide), time: 0, strength: strength, flip: mirrored ? 1 : 0)
        self.sparks = sparks
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    override func prepare(_ work: MTLCommandBuffer, _ time: Float) { Gas.shared?.burn(work) }
    override func paint(_ brush: MTLRenderCommandEncoder, _ time: Float) {
        guard let gas = Self.gasLook, let spark = Self.sparkLook, let heat = Gas.shared?.picture else { return }
        shape.time = time
        shape.lean = Float(Outside.wind)
        brush.setVertexBytes(&shape, length: MemoryLayout<Shape>.stride, index: 0)
        brush.setFragmentBytes(&shape, length: MemoryLayout<Shape>.stride, index: 0)
        brush.setFragmentTexture(heat, index: 0)
        brush.setRenderPipelineState(gas)
        brush.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        guard sparks > 0 else { return }
        brush.setRenderPipelineState(spark)
        brush.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: sparks)
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Shape { float2 size; float wide, time, strength, flip, lean; };
    struct One { float4 at [[position]]; float2 uv; float light; };
    static float luck(uint i, uint k) {
        uint h = i * 374761393u + k * 668265263u;
        h = (h ^ (h >> 13)) * 1274126177u;
        return float((h ^ (h >> 16)) & 0xffffffu) / 16777216.0;
    }
    // Points measured from the middle of the bottom edge, going up.
    static float4 place(float2 p, constant Shape &s) { return float4(p.x / s.size.x * 2, p.y / s.size.y * 2 - 1, 0, 1); }

    vertex One whole(uint corner [[vertex_id]], constant Shape &s [[buffer(0)]]) {
        One o;
        o.uv = float2(corner & 1, corner >> 1);
        float gusts = s.lean * (0.75 + 0.25 * sin(s.time * 2.3) * sin(s.time * 0.9));
        o.at = place((o.uv - float2(0.5 - gusts * 0.42 * o.uv.y, 0)) * s.wide * float2(1, 1.75 - 0.35 * gusts), s);
        if (s.flip > 0) o.uv.x = 1 - o.uv.x;
        o.light = 1;
        return o;
    }
    // Hotter gas is yellower, then white, the way soot glows.
    fragment float4 glow(One o [[stage_in]], constant Shape &s [[buffer(0)]], texture2d<float> heat [[texture(0)]]) {
        constexpr sampler soft(filter::linear, address::clamp_to_zero);
        float x = clamp((heat.sample(soft, o.uv).x - 0.06) / 0.9, 0.0, 1.2);
        float3 c = 1 - exp(-2.1 * float3(3.0 * pow(x, 1.15), 1.75 * pow(x, 1.8), 0.8 * pow(x, 3.3)));
        return float4(c, pow(max(c.r, max(c.g, c.b)), 1.1) * 0.94) * s.strength;
    }

    vertex One spark(uint corner [[vertex_id]], uint i [[instance_id]], constant Shape &s [[buffer(0)]]) {
        float life = 1.1 + 1.6 * luck(i, 1), way = s.time / (life + 1.5 * luck(i, 2)) + luck(i, 3), along = fract(way) * (life + 1.5 * luck(i, 2)) / life;
        uint lap = i + uint(way) * 7919u;
        float up = along * (0.75 + 0.5 * luck(lap, 4)) * s.size.y, sway = sin(along * 7 + 6.28 * luck(lap, 6)) * 0.05 + (luck(lap, 7) - 0.5) * 0.45 * along + s.lean * 1.1 * along;
        float2 c = float2((luck(lap, 5) - 0.5) * 0.32 * s.wide + sway * s.wide, 0.12 * s.wide + up);
        One o;
        o.uv = float2(corner & 1, corner >> 1) * 2 - 1;
        o.at = place(c + o.uv * s.wide * (0.008 + 0.008 * luck(lap, 8)) * float2(1, 1.5), s);
        o.light = along > 1 || luck(lap, 9) > 0.55 ? 0 : (1 - along) * (0.55 + 0.45 * sin(s.time * 31 + 40 * luck(i, 10)));
        return o;
    }
    fragment float4 ember(One o [[stage_in]]) {
        float a = saturate(1 - length(o.uv)) * o.light;
        return float4(float3(1, 0.62, 0.22) * min(a * 1.8, 1.0), a);
    }
    """
}

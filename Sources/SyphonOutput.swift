import CoreVideo
import Foundation
import Metal
import QuartzCore

/// Sends the paced output straight to OBS (or any Syphon client) as a 1920×1080 picture, so OBS needs
/// no window capture. Window capture went through the screen and ScreenCaptureKit, and OBS's sampling
/// beat against both: ~10 % of the recorded frames were repeats. Syphon hands each frame over directly.
///
/// The output runs on its own clock (each frame at its display time), not on the window's display
/// link, so it keeps going when the window is covered, minimised or on another screen.
///
/// Built only when Syphon.framework is present at build time (see build.sh); otherwise this is a stub.
#if canImport(Syphon)
import Syphon

final class SyphonOutput: @unchecked Sendable {
    static let available = true

    private struct Item { let time: CFTimeInterval; let buffer: CVPixelBuffer }

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pso: MTLComputePipelineState
    private let server: SyphonMetalServer
    private let target: MTLTexture
    private var textureCache: CVMetalTextureCache?
    private let lock = NSLock()
    private var queue: [Item] = []
    private var running = true
    private var published = 0
    private var late = 0           // sent more than 4 ms after their time
    private var outOfOrder = 0     // arrived after a later frame was already sent: dropped
    private var lastSentTime: CFTimeInterval = 0
    private let finished = DispatchSemaphore(value: 0)

    init?(device: MTLDevice, name: String = "MacFrameGen", width: Int = 1920, height: Int = 1080) {
        guard let commandQueue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.shader, options: nil),
              let fn = library.makeFunction(name: "fitFlip"),
              let pso = try? device.makeComputePipelineState(function: fn) else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height,
                                                            mipmapped: false)
        desc.usage = [.shaderWrite, .shaderRead]
        desc.storageMode = .private
        // The initializer is non-failable in Swift but returns nil on failure (Objective-C); check it the way Tweencap does.
        let made: SyphonMetalServer? = SyphonMetalServer(name: name, device: device, options: nil)
        guard let target = device.makeTexture(descriptor: desc), let server = made else { return nil }
        self.device = device
        self.commandQueue = commandQueue
        self.pso = pso
        self.target = target
        self.server = server
        CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache)
        let t = Thread { [self] in loop() }
        t.name = "MacFrameGen Syphon"
        t.qualityOfService = .userInteractive
        t.start()
    }

    /// Same frames as the window: (display time, BGRA buffer). Kept sorted by time.
    func enqueue(_ batch: [(CFTimeInterval, CVPixelBuffer)]) {
        lock.withLock {
            for (time, buffer) in batch {
                let idx = queue.firstIndex { $0.time > time } ?? queue.count
                queue.insert(Item(time: time, buffer: buffer), at: idx)
            }
            if queue.count > 60 { queue.removeFirst(queue.count - 60) }
        }
    }

    var hasClients: Bool { server.hasClients }

    /// Frames sent since the last call.
    func takePublishedCount() -> Int { lock.withLock { defer { published = 0 }; return published } }

    /// (late, out-of-order) frames since the last call.
    func takeTimingStats() -> (Int, Int) {
        lock.withLock { defer { late = 0; outOfOrder = 0 }; return (late, outOfOrder) }
    }

    func stop() {
        let wasRunning = lock.withLock { defer { running = false; queue.removeAll() }; return running }
        guard wasRunning else { return }
        _ = finished.wait(timeout: .now() + 0.3)
    }

    private func loop() {
        while true {
            let now = CACurrentMediaTime()
            var nextTime: CFTimeInterval?
            let due: Item? = lock.withLock {
                guard running else { return nil }
                // Far behind (a hitch): skip to the newest due frame; otherwise one frame per wake-up,
                // oldest first, so generated and real frames keep their own 1/60 s slots.
                while queue.count >= 2, queue[1].time <= now, queue[0].time < now - 0.04 { queue.removeFirst() }
                // A generated frame that finished after the next real frame went out would make the
                // picture step back: drop it.
                while let first = queue.first, first.time <= lastSentTime { queue.removeFirst(); outOfOrder += 1 }
                var item: Item?
                if let first = queue.first, first.time <= now {
                    item = queue.removeFirst()
                    lastSentTime = first.time
                    if now - first.time > 0.004 { late += 1 }
                }
                nextTime = queue.first?.time
                return item
            }
            if !lock.withLock({ running }) { break }
            if let due { publish(due.buffer) }
            // Sleep until the next frame is due, precisely (mach_wait_until, as Tweencap does), at most
            // 2 ms so newly queued frames are picked up quickly.
            let target = min(max(nextTime ?? .infinity, CACurrentMediaTime() + 0.0003), CACurrentMediaTime() + 0.002)
            mach_wait_until(UInt64(target * Self.ticksPerSecond))
        }
        server.stop()
        finished.signal()
    }

    private func publish(_ buffer: CVPixelBuffer) {
        guard server.hasClients, let cache = textureCache else { return }
        var cvTex: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, .bgra8Unorm,
                                                  CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &cvTex)
        guard let cvTex, let src = CVMetalTextureGetTexture(cvTex),
              let cb = commandQueue.makeCommandBuffer(), let enc = cb.makeComputeCommandEncoder() else { return }
        enc.setComputePipelineState(pso)
        enc.setTexture(src, index: 0)
        enc.setTexture(target, index: 1)
        enc.dispatchThreads(MTLSize(width: target.width, height: target.height, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: pso.threadExecutionWidth, height: 8, depth: 1))
        enc.endEncoding()
        // Syphon expects the picture bottom-up (OpenGL order): the shader flips it, as Tweencap does.
        server.publishFrameTexture(target, on: cb, imageRegion: NSRect(x: 0, y: 0, width: target.width, height: target.height),
                                   flipped: false)
        let keep = (buffer, cvTex)
        cb.addCompletedHandler { _ in _ = keep }
        cb.commit()
        lock.withLock { published += 1 }
    }

    private static let ticksPerSecond: Double = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return 1e9 * Double(tb.denom) / Double(tb.numer)
    }()

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    // Aspect-fit the frame into the 1920×1080 output, upside down (Syphon's order); black bars outside.
    kernel void fitFlip(texture2d<float, access::sample> src [[texture(0)]],
                        texture2d<float, access::write> dst [[texture(1)]],
                        uint2 gid [[thread_position_in_grid]]) {
        float dw = dst.get_width(), dh = dst.get_height();
        if (gid.x >= uint(dw) || gid.y >= uint(dh)) return;
        float sw = src.get_width(), sh = src.get_height();
        float s = min(dw / sw, dh / sh);
        float2 size = float2(sw, sh) * s;
        float2 origin = (float2(dw, dh) - size) * 0.5;
        float2 p = float2(gid.x, dh - 1 - gid.y) + 0.5;
        float2 uv = (p - origin) / size;
        constexpr sampler lin(coord::normalized, filter::linear, address::clamp_to_zero);
        float4 c = (any(uv < 0.0) || any(uv > 1.0)) ? float4(0, 0, 0, 1) : src.sample(lin, uv);
        dst.write(float4(c.rgb, 1), gid);
    }
    """
}
#else
final class SyphonOutput {
    static let available = false
    init?(device: AnyObject) { return nil }
    func enqueue(_ batch: [(CFTimeInterval, CVPixelBuffer)]) {}
    var hasClients: Bool { false }
    func takePublishedCount() -> Int { 0 }
    func takeTimingStats() -> (Int, Int) { (0, 0) }
    func stop() {}
}
#endif

import MetalKit
import simd

/// Metal renderer for draw lists produced by translated modules. GPU work is
/// real (instanced quads + a procedural backdrop); there is no CPU raster path.
final class Renderer {
    struct QuadInstance { var rect: SIMD4<Float>; var color: SIMD4<Float> }
    struct Uniforms { var worldSize: SIMD2<Float>; var viewport: SIMD2<Float>; var letterbox: SIMD4<Float>; var time: Float; var pad: SIMD3<Float> = .zero }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let quadPipeline: MTLRenderPipelineState
    private let backdropPipeline: MTLRenderPipelineState
    private let maxQuads = 256
    private var buffers: [MTLBuffer] = []
    private var bufferIndex = 0
    private let inflight = DispatchSemaphore(value: 3)
    private(set) var gpuTimeMs: Double = 0

    init?(view: MTKView) {
        guard let device = view.device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else {
            logError("gpu", "Metal device or shader library unavailable")
            return nil
        }
        self.device = device
        self.queue = queue
        view.colorPixelFormat = .bgra8Unorm_srgb

        func pipeline(_ v: String, _ f: String, blend: Bool) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: v)
            d.fragmentFunction = library.makeFunction(name: f)
            d.colorAttachments[0].pixelFormat = view.colorPixelFormat
            if blend {
                let a = d.colorAttachments[0]!
                a.isBlendingEnabled = true
                a.sourceRGBBlendFactor = .one
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                a.sourceAlphaBlendFactor = .one
                a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }
        do {
            quadPipeline = try pipeline("quad_vertex", "quad_fragment", blend: true)
            backdropPipeline = try pipeline("backdrop_vertex", "backdrop_fragment", blend: false)
        } catch {
            logError("gpu", "pipeline creation failed: \(error.localizedDescription)")
            return nil
        }
        for _ in 0..<3 {
            guard let b = device.makeBuffer(length: MemoryLayout<QuadInstance>.stride * maxQuads, options: .storageModeShared) else { return nil }
            buffers.append(b)
        }
        logInfo("gpu", "Metal ready on \(device.name)")
    }

    static func color(_ rgba: UInt32) -> SIMD4<Float> {
        func lin(_ c: UInt32) -> Float { let s = Float(c) / 255; return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4) }
        return SIMD4(lin((rgba >> 24) & 0xFF), lin((rgba >> 16) & 0xFF), lin((rgba >> 8) & 0xFF), Float(rgba & 0xFF) / 255)
    }

    /// Letterboxed world rectangle in drawable pixels.
    static func letterbox(drawable: CGSize, world: CGSize, integer: Bool) -> CGRect {
        var scale = min(drawable.width / world.width, drawable.height / world.height)
        if integer && scale >= 1 { scale = floor(scale) }
        let w = world.width * scale, h = world.height * scale
        return CGRect(x: (drawable.width - w) / 2, y: (drawable.height - h) / 2, width: w, height: h)
    }

    func draw(in view: MTKView, quads: UnsafeBufferPointer<NDQuad>, world: CGSize, integerScaling: Bool, time: Float) {
        inflight.wait()
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer() else { inflight.signal(); return }
        let buffer = buffers[bufferIndex]
        bufferIndex = (bufferIndex + 1) % buffers.count
        let count = min(quads.count, maxQuads)
        let dst = buffer.contents().bindMemory(to: QuadInstance.self, capacity: maxQuads)
        for i in 0..<count {
            let q = quads[i]
            dst[i] = QuadInstance(rect: SIMD4(Float(q.x), Float(q.y), Float(q.w), Float(q.h)), color: Renderer.color(q.rgba))
        }
        let size = view.drawableSize
        let box = Renderer.letterbox(drawable: size, world: world, integer: integerScaling)
        var u = Uniforms(worldSize: SIMD2(Float(world.width), Float(world.height)),
                         viewport: SIMD2(Float(size.width), Float(size.height)),
                         letterbox: SIMD4(Float(box.minX), Float(box.minY), Float(box.width), Float(box.height)),
                         time: time)
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { inflight.signal(); return }
        enc.setRenderPipelineState(backdropPipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if count > 0 {
            // world content never draws into the pillarbox/letterbox bars
            let sx = max(0, Int(box.minX.rounded(.up))), sy = max(0, Int(box.minY.rounded(.up)))
            let sw = min(Int(size.width) - sx, Int(box.width.rounded(.down))), sh = min(Int(size.height) - sy, Int(box.height.rounded(.down)))
            if sw > 0 && sh > 0 { enc.setScissorRect(MTLScissorRect(x: sx, y: sy, width: sw, height: sh)) }
            enc.setRenderPipelineState(quadPipeline)
            enc.setVertexBuffer(buffer, offset: 0, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: count)
        }
        enc.endEncoding()
        cmd.present(drawable)
        let sem = inflight
        cmd.addCompletedHandler { [weak self] cb in
            let ms = (cb.gpuEndTime - cb.gpuStartTime) * 1000
            if ms > 0 { self?.gpuTimeMs = ms }
            sem.signal()
        }
        cmd.commit()
    }
}

import Foundation
import Metal

final class LightRenderer: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    /// Half floats allow peaks past white on EDR-capable displays.
    static let format = MTLPixelFormat.rgba16Float

    init?(format: MTLPixelFormat = LightRenderer.format) {
        // Prefer the low-power GPU so dual-GPU Intel Macs don't wake the discrete GPU.
        guard let device = MTLCopyAllDevices().first(where: \.isLowPower) ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return nil
        }

        // Load the precompiled metallib built from ChargeLight.metal (no runtime shader compile).
        let library: MTLLibrary
        if let bundled = try? device.makeDefaultLibrary(bundle: Bundle(for: LightRenderer.self)) {
            library = bundled
        } else if let fallback = device.makeDefaultLibrary() {
            library = fallback
        } else {
            return nil
        }

        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "lightVertex")
        desc.fragmentFunction = library.makeFunction(name: "lightFragment")
        desc.colorAttachments[0].pixelFormat = format

        guard let pipeline = try? device.makeRenderPipelineState(descriptor: desc) else {
            return nil
        }

        self.device = device
        self.queue = queue
        self.pipeline = pipeline
    }

    func encode(_ uniforms: LightUniforms, into texture: MTLTexture, _ buffer: MTLCommandBuffer) {
        var u = uniforms
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store

        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<LightUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }
}

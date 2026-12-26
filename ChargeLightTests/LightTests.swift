import Metal
import XCTest
@testable import ChargeLight

final class LightTests: XCTestCase {
    private func makeBaseUniforms() -> LightUniforms {
        var base = LightUniforms()
        base.W = 1440
        base.H = 900
        base.pillX = 720
        base.pillW = 190
        base.pillH = 32
        base.pillR = 12
        return base
    }

    private func uniforms(for reaction: LightScore.Reaction, at t: Double, side: ChargerSide = .left) -> LightUniforms {
        var u = makeBaseUniforms()
        u.side = side.rawValue
        LightScore.apply(reaction, at: t, to: &u)
        return u
    }

    func testUniformLayoutMatchesMetalStruct() {
        XCTAssertEqual(MemoryLayout<LightUniforms>.size, 22 * MemoryLayout<Float>.size)
        XCTAssertEqual(MemoryLayout<LightUniforms>.stride, 22 * MemoryLayout<Float>.stride)
        XCTAssertEqual(MemoryLayout<LightUniforms>.alignment, MemoryLayout<Float>.alignment)
    }

    func testTimingCurves() {
        let rail = LightScore.railLength(uniforms(for: .plugIn, at: 0))
        XCTAssertLessThan(uniforms(for: .plugIn, at: 0).plug, 1)
        XCTAssertEqual(uniforms(for: .plugIn, at: 0.6).plug, rail, accuracy: 1)
        XCTAssertGreaterThan(uniforms(for: .plugIn, at: LightScore.arrival).plug, rail * 0.95)
        XCTAssertGreaterThan(uniforms(for: .unplug, at: 0).unplug, rail * 0.99)
        XCTAssertLessThan(uniforms(for: .unplug, at: 0.5).unplug, rail * 0.02)

        for reaction in [LightScore.Reaction.plugIn, .unplug, .glow(warm: false), .glow(warm: true)] {
            XCTAssertLessThanOrEqual(LightScore.duration(reaction), 1.5)
        }
    }

    func testChargerSideDetection() {
        XCTAssertTrue(ChargerSide.portsOnlyOnLeft(model: "MacBookPro17,1"))
        XCTAssertTrue(ChargerSide.portsOnlyOnLeft(model: "Mac14,2"))
        XCTAssertFalse(ChargerSide.portsOnlyOnLeft(model: "MacBookPro18,3"))
        XCTAssertEqual(ChargerSide.current(on: 0, override: "right"), .right)
        XCTAssertEqual(ChargerSide.current(on: 0, override: "left"), .left)
        XCTAssertEqual(ChargerSide.current(on: 0, override: "both"), .both)
    }

    @MainActor
    func testIdleCleanup() {
        LivingLight.shared.finish()
        XCTAssertTrue(LivingLight.shared.isIdle)
    }

    func testMetalOffscreenRendering() throws {
        guard let renderer = LightRenderer(format: .bgra8Unorm) else {
            throw XCTSkip("No Metal device available")
        }

        let width = 1440
        let height = 900
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.renderTarget]
        desc.storageMode = renderer.device.hasUnifiedMemory ? .shared : .managed
        let texture = try XCTUnwrap(renderer.device.makeTexture(descriptor: desc))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        func render(_ u: LightUniforms) {
            let buffer = renderer.queue.makeCommandBuffer()!
            renderer.encode(u, into: texture, buffer)
            if texture.storageMode == .managed {
                let blit = buffer.makeBlitCommandEncoder()!
                blit.synchronize(resource: texture)
                blit.endEncoding()
            }
            buffer.commit()
            buffer.waitUntilCompleted()
            texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }

        func brightest(_ xs: Range<Int>, _ ys: Range<Int>) -> Int {
            ys.reduce(0) { maxAlpha, y in
                xs.reduce(maxAlpha) { max($0, Int(pixels[(y * width + $1) * 4 + 3])) }
            }
        }

        render(uniforms(for: .plugIn, at: 0.12, side: .left))
        XCTAssertGreaterThan(brightest(0..<40, 300..<900), 150)
        XCTAssertEqual(brightest(1300..<1440, 0..<900), 0)
        XCTAssertEqual(brightest(112..<1440, 112..<900), 0)

        render(uniforms(for: .plugIn, at: 0.12, side: .right))
        XCTAssertGreaterThan(brightest(1400..<1440, 300..<900), 150)
        XCTAssertEqual(brightest(0..<100, 200..<900), 0)

        render(uniforms(for: .plugIn, at: 0.12, side: .both))
        XCTAssertGreaterThan(brightest(0..<40, 300..<900), 150)
        XCTAssertGreaterThan(brightest(1400..<1440, 300..<900), 150)

        for reaction in [LightScore.Reaction.plugIn, .unplug, .glow(warm: true)] {
            render(uniforms(for: reaction, at: LightScore.duration(reaction) - 0.001))
            XCTAssertLessThanOrEqual(brightest(0..<width, 0..<height), 6)
        }
    }
}

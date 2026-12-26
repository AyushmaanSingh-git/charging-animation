import CoreGraphics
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
        XCTAssertEqual(MemoryLayout<LightUniforms>.size, 25 * MemoryLayout<Float>.size)
        XCTAssertEqual(MemoryLayout<LightUniforms>.stride, 25 * MemoryLayout<Float>.stride)
        XCTAssertEqual(MemoryLayout<LightUniforms>.alignment, MemoryLayout<Float>.alignment)
    }

    func testTimingCurves() {
        let rail = LightScore.railLength(uniforms(for: .plugIn, at: 0))
        XCTAssertLessThan(uniforms(for: .plugIn, at: 0).plug, 1)
        XCTAssertEqual(uniforms(for: .plugIn, at: 0.6).plug, rail, accuracy: 1)
        XCTAssertGreaterThan(uniforms(for: .plugIn, at: LightScore.arrival).plug, rail * 0.95)
        XCTAssertGreaterThan(uniforms(for: .unplug, at: 0).unplug, rail * 0.99)
        XCTAssertLessThan(uniforms(for: .unplug, at: 0.5).unplug, rail * 0.02)

        for style in WakeStyle.allCases {
            XCTAssertEqual(uniforms(for: .wake(style), at: 0).wake, 0)
            XCTAssertEqual(uniforms(for: .wake(style), at: LightScore.duration(.wake(style)) - 0.1).wake, 1)
        }

        let allReactions: [LightScore.Reaction] = [.plugIn, .unplug, .glow(warm: false), .glow(warm: true)]
            + WakeStyle.allCases.map { .wake($0) }
        for reaction in allReactions {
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

    func testLowBatteryTransitionLogic() {
        XCTAssertTrue(PowerMonitor.shouldTriggerLowBattery(
            previous: PowerState(plugged: false, level: 21),
            current: PowerState(plugged: false, level: 20)
        ))
        XCTAssertFalse(PowerMonitor.shouldTriggerLowBattery(
            previous: PowerState(plugged: false, level: 20),
            current: PowerState(plugged: false, level: 19)
        ))
        XCTAssertFalse(PowerMonitor.shouldTriggerLowBattery(
            previous: PowerState(plugged: true, level: 25),
            current: PowerState(plugged: false, level: 18)
        ))
        XCTAssertFalse(PowerMonitor.shouldTriggerLowBattery(
            previous: PowerState(plugged: true, level: 21),
            current: PowerState(plugged: true, level: 20)
        ))
    }

    func testVorssaintIslandDetection() {
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let compactMusic: [String: Any] = [
            kCGWindowOwnerName as String: "Vorssaint",
            kCGWindowLayer as String: 26,
            kCGWindowAlpha as String: 1.0,
            kCGWindowBounds as String: CGRect(x: 575, y: 0, width: 320, height: 34).dictionaryRepresentation,
        ]
        let expandedCard: [String: Any] = [
            kCGWindowOwnerName as String: "Vorssaint",
            kCGWindowLayer as String: 26,
            kCGWindowAlpha as String: 1.0,
            kCGWindowBounds as String: CGRect(x: 435, y: 0, width: 600, height: 220).dictionaryRepresentation,
        ]
        let menuBarIcon: [String: Any] = [
            kCGWindowOwnerName as String: "Vorssaint",
            kCGWindowLayer as String: 25,
            kCGWindowAlpha as String: 1.0,
            kCGWindowBounds as String: CGRect(x: 1120, y: 0, width: 32, height: 24).dictionaryRepresentation,
        ]
        let hiddenIsland: [String: Any] = [
            kCGWindowOwnerName as String: "Vorssaint",
            kCGWindowLayer as String: 26,
            kCGWindowAlpha as String: 0.0,
            kCGWindowBounds as String: CGRect(x: 500, y: 0, width: 470, height: 34).dictionaryRepresentation,
        ]

        let detected = ScreenGeometry.detectIslandRect(
            screenFrame: screen,
            primaryTop: 956,
            notchCenterX: 735,
            in: [expandedCard, menuBarIcon, hiddenIsland, compactMusic]
        )
        let shoulder: CGFloat = min(14, 34 * 0.19)
        XCTAssertEqual(detected?.rect.minX ?? 0, 575 + shoulder, accuracy: 0.01)
        XCTAssertEqual(detected?.rect.minY ?? 0, 922, accuracy: 0.01)
        XCTAssertEqual(detected?.rect.width ?? 0, 320 - shoulder * 2, accuracy: 0.01)
        XCTAssertEqual(detected?.rect.height ?? 0, 34, accuracy: 0.01)
        XCTAssertEqual(detected?.cornerRadius ?? 0, 34 * 0.34, accuracy: 0.01)

        let floatingCapsule: [String: Any] = [
            kCGWindowOwnerName as String: "Vorssaint",
            kCGWindowLayer as String: 26,
            kCGWindowAlpha as String: 1.0,
            kCGWindowBounds as String: CGRect(x: 575, y: 4, width: 320, height: 28).dictionaryRepresentation,
        ]
        let floating = ScreenGeometry.detectIslandRect(
            screenFrame: screen,
            primaryTop: 956,
            notchCenterX: 735,
            in: [floatingCapsule]
        )
        XCTAssertEqual(floating?.rect, CGRect(x: 575, y: 924, width: 320, height: 28))
        XCTAssertEqual(floating?.cornerRadius ?? 0, 14, accuracy: 0.01)

        let none = ScreenGeometry.detectIslandRect(
            screenFrame: screen,
            primaryTop: 956,
            notchCenterX: 735,
            in: [expandedCard, menuBarIcon, hiddenIsland]
        )
        XCTAssertNil(none)
    }

    @MainActor
    func testIdleCleanup() {
        LivingLight.shared.uncover()
        LivingLight.shared.failsafe()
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

        func alpha(_ x: Int, _ y: Int) -> Int {
            Int(pixels[(y * width + x) * 4 + 3])
        }

        func brightest(_ xs: Range<Int>, _ ys: Range<Int>) -> Int {
            ys.reduce(0) { maxAlpha, y in
                xs.reduce(maxAlpha) { max($0, alpha($1, y)) }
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

        for style in WakeStyle.allCases {
            render(uniforms(for: .wake(style), at: 0))
            var least = 255
            for y in stride(from: 33, to: height, by: 3) {
                for x in stride(from: 0, to: width, by: 3) {
                    least = min(least, alpha(x, y))
                }
            }
            XCTAssertGreaterThanOrEqual(least, 252, "\(style.rawValue) should cover the screen at t=0")
        }

        let fadeChecks: [LightScore.Reaction] = [.plugIn, .unplug, .glow(warm: true)]
            + WakeStyle.allCases.map { .wake($0) }
        for reaction in fadeChecks {
            render(uniforms(for: reaction, at: LightScore.duration(reaction) - 0.001))
            XCTAssertLessThanOrEqual(brightest(0..<width, 0..<height), 6, "\(reaction) should fade out cleanly")
        }
    }
}

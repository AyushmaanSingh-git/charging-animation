import AppKit
import CoreGraphics
import Metal
import QuartzCore

private final class LightPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages the transient edge-light overlay. Nothing exists between reactions:
/// the window, Metal layers, and display link live only for the ~0.9-1.45s animation.
@MainActor
final class LivingLight: NSObject {
    static let shared = LivingLight()

    static let stripDepth: CGFloat = 112

    private var renderer: LightRenderer?
    private var preparing = false
    private var pendingReaction: (reaction: LightScore.Reaction, ignoreFullscreen: Bool)?
    private var panel: LightPanel?
    private var strips: [CAMetalLayer] = []
    private var link: CADisplayLink?
    private var started: CFTimeInterval?
    private var reaction: LightScore.Reaction?
    private var base = LightUniforms()
    private var run = 0
    private var awake: NSObjectProtocol?

    var isIdle: Bool {
        panel == nil && link == nil && strips.isEmpty && pendingReaction == nil
    }

    /// Loads the precompiled Metal pipeline off the main thread so the first plug-in is instant.
    func prepare() {
        guard renderer == nil, !preparing else { return }
        preparing = true
        DispatchQueue.global(qos: .utility).async {
            let loaded = LightRenderer()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let light = LivingLight.shared
                    light.renderer = loaded
                    light.preparing = false
                    if let pending = light.pendingReaction {
                        light.pendingReaction = nil
                        if loaded != nil {
                            light.startReaction(pending.reaction, ignoreFullscreen: pending.ignoreFullscreen)
                        }
                    }
                }
            }
        }
    }

    func powerChanged(plugged: Bool) {
        if !plugged && !Preferences.unplugAnimation { return }
        let reaction: LightScore.Reaction = Preferences.reduceMotion
            ? .glow(warm: !plugged)
            : (plugged ? .plugIn : .unplug)
        startReaction(reaction, ignoreFullscreen: Preferences.allowFullscreen)
    }

    func preview(plugged: Bool) {
        let reaction: LightScore.Reaction = Preferences.reduceMotion
            ? .glow(warm: !plugged)
            : (plugged ? .plugIn : .unplug)
        startReaction(reaction, ignoreFullscreen: true)
    }

    func previewGlow(warm: Bool) {
        startReaction(.glow(warm: warm), ignoreFullscreen: true)
    }

    private func startReaction(_ r: LightScore.Reaction, ignoreFullscreen: Bool) {
        guard !ScreenGeometry.isScreenLocked,
              let screen = ScreenGeometry.targetScreen(),
              CGDisplayIsAsleep(ScreenGeometry.displayID(screen)) == 0 else {
            return
        }
        if !ignoreFullscreen && ScreenGeometry.isFullscreen(on: screen) {
            return
        }
        guard let renderer else {
            pendingReaction = (r, ignoreFullscreen)
            prepare()
            return
        }
        play(r, on: screen, using: renderer)
    }

    private func play(_ r: LightScore.Reaction, on screen: NSScreen, using renderer: LightRenderer) {
        finish()

        let size = screen.frame.size
        let p = makePanel(on: screen)
        guard let root = p.contentView?.layer, let view = p.contentView else {
            finish()
            return
        }

        // Prevent App Nap from delaying frames during this short ~1s animation.
        awake = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "ChargeLight animation"
        )

        let (pill, cornerRadius) = ScreenGeometry.pillRect(on: screen)
        base = LightUniforms()
        base.W = Float(size.width)
        base.H = Float(size.height)
        base.pillX = Float(pill.midX - screen.frame.minX)
        base.pillY = Float(screen.frame.maxY - pill.maxY)
        base.pillW = Float(pill.width)
        base.pillH = Float(pill.height)
        base.pillR = Float(cornerRadius)
        base.side = ChargerSide.current(on: ScreenGeometry.displayID(screen)).rawValue
        base.peak = Float(pow(min(max(screen.maximumPotentialExtendedDynamicRangeColorComponentValue, 1), 3), 1 / 2.2))

        // Strip rects in top-left screen points: draw only the screen edges.
        let d = Self.stripDepth
        let top = CGRect(x: 0, y: 0, width: size.width, height: d)
        let left = CGRect(x: 0, y: d, width: d, height: max(0, size.height - d))
        let right = CGRect(x: size.width - d, y: d, width: d, height: max(0, size.height - d))
        let rects: [CGRect]
        switch r {
        case .glow:
            rects = [top]
        case .plugIn, .unplug:
            rects = [top]
                + (base.side != ChargerSide.right.rawValue ? [left] : [])
                + (base.side != ChargerSide.left.rawValue ? [right] : [])
        }

        let scale = screen.backingScaleFactor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strips = rects.map { rect in
            let layer = CAMetalLayer()
            layer.device = renderer.device
            layer.pixelFormat = LightRenderer.format
            layer.colorspace = CGColorSpace(name: CGColorSpace.extendedDisplayP3)
            layer.wantsExtendedDynamicRangeContent = base.peak > 1
            layer.isOpaque = false
            layer.framebufferOnly = true
            layer.contentsScale = scale
            layer.frame = CGRect(
                x: rect.minX,
                y: size.height - rect.maxY,
                width: rect.width,
                height: rect.height
            )
            layer.drawableSize = CGSize(
                width: (rect.width * scale).rounded(),
                height: (rect.height * scale).rounded()
            )
            root.addSublayer(layer)
            return layer
        }
        CATransaction.commit()

        reaction = r
        started = nil
        p.orderFrontRegardless()

        let dl = view.displayLink(target: self, selector: #selector(tick(_:)))
        dl.add(to: .main, forMode: .common)
        link = dl

        // Guarantee cleanup if the display stops requesting frames (e.g. lid closed).
        run += 1
        let currentRun = run
        DispatchQueue.main.asyncAfter(deadline: .now() + LightScore.duration(r) + 1.0) {
            MainActor.assumeIsolated {
                if LivingLight.shared.run == currentRun, LivingLight.shared.reaction != nil {
                    LivingLight.shared.finish()
                }
            }
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let r = reaction, let renderer else {
            finish()
            return
        }
        let now = link.targetTimestamp
        let begin = started ?? now
        started = begin
        let t = now - begin
        guard t < LightScore.duration(r) else {
            finish()
            return
        }

        LightScore.apply(r, at: t, to: &base)
        guard let buffer = renderer.queue.makeCommandBuffer() else { return }
        for layer in strips {
            guard let drawable = layer.nextDrawable() else { continue }
            var u = base
            u.scale = Float(layer.contentsScale)
            u.ox = Float(layer.frame.minX)
            u.oy = base.H - Float(layer.frame.maxY)
            renderer.encode(u, into: drawable.texture, buffer)
            buffer.present(drawable)
        }
        buffer.commit()
    }

    private func makePanel(on screen: NSScreen) -> LightPanel {
        let p = LightPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.setAccessibilityElement(false)
        p.contentView?.wantsLayer = true
        p.setFrame(screen.frame, display: false)
        panel = p
        return p
    }

    private func stopDrawing() {
        link?.invalidate()
        link = nil
        if let awake {
            ProcessInfo.processInfo.endActivity(awake)
            self.awake = nil
        }
        strips.forEach { $0.removeFromSuperlayer() }
        strips = []
        reaction = nil
    }

    func finish() {
        pendingReaction = nil
        stopDrawing()
        panel?.orderOut(nil)
        panel = nil
    }
}

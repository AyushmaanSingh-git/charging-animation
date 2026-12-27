import AppKit
import CoreGraphics
import Metal
import QuartzCore

private final class LightPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages Veylit's transient Living Light animations (plug-in, unplug, wake/unlock
/// silk/ripple/sunrise, and ambient glow moments). Nothing stays allocated between
/// reactions except the precompiled Metal pipeline.
@MainActor
final class LivingLight: NSObject {
    static let shared = LivingLight()

    static let stripDepth: CGFloat = 112

    private var renderer: LightRenderer?
    private var preparing = false
    private var pending: PendingReaction?
    private var panel: LightPanel?
    private var strips: [CAMetalLayer] = []
    private var link: CADisplayLink?
    private var started: CFTimeInterval?
    private var reaction: LightScore.Reaction?
    private var base = LightUniforms()
    private var activeScreen: NSScreen?
    private var targetPill = CGRect.zero
    private var targetRadius: CGFloat = 0
    private var lastPillProbe: CFTimeInterval = 0
    private var lastTickTime: CFTimeInterval?
    private var suppressWakeHalo = false
    private var frames = 0
    private var run = 0
    private var awake: NSObjectProtocol?
    private(set) var coveredAt: Date?
    private var coveredScreen: NSScreen?
    private var failsafeMonitor: Any?

    private enum PendingReaction {
        case play(LightScore.Reaction, ignoreFullscreen: Bool)
        case wakePreview(WakeStyle?)
    }

    var isIdle: Bool {
        panel == nil && link == nil && strips.isEmpty && pending == nil
            && coveredAt == nil && failsafeMonitor == nil && activeScreen == nil
    }

    /// Loads the precompiled Metal pipeline off the main thread so the first reaction is instant.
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
                    if let pending = light.pending {
                        light.pending = nil
                        guard loaded != nil else { return }
                        switch pending {
                        case .play(let r, let ignoreFullscreen):
                            light.startReaction(r, ignoreFullscreen: ignoreFullscreen)
                        case .wakePreview(let style):
                            light.previewWake(style: style)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Triggers

    func powerChanged(plugged: Bool) {
        guard coveredAt == nil else { return }
        if !plugged && !Preferences.unplugAnimation { return }
        let reaction: LightScore.Reaction = Preferences.reduceMotion
            ? .glow(warm: !plugged)
            : (plugged ? .plugIn : .unplug)
        startReaction(reaction, ignoreFullscreen: Preferences.allowFullscreen)
    }

    /// Soft breath of light around the notch for headphones connecting (cool) or low battery (warm).
    func moment(warm: Bool) {
        let enabled = warm ? Preferences.lowBatteryGlow : Preferences.headphonesGlow
        guard enabled, coveredAt == nil, panel == nil, !ScreenGeometry.isScreenLocked else { return }
        startReaction(.glow(warm: warm), ignoreFullscreen: Preferences.allowFullscreen)
    }

    /// Puts a black veil up while the display is off or locked so the desktop never flashes first.
    func cover() {
        guard Preferences.wakeAnimation, !Preferences.reduceMotion, coveredAt == nil, renderer != nil,
              let screen = ScreenGeometry.targetScreen() else {
            return
        }
        finish()
        let p = makePanel(on: screen)
        p.backgroundColor = .black
        p.orderFrontRegardless()
        coveredAt = Date()
        coveredScreen = screen
        // Install a temporary mouse-move failsafe ONLY while covered (zero idle cost).
        failsafeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
            MainActor.assumeIsolated {
                LivingLight.shared.failsafe()
            }
        }
    }

    /// Lifts the veil with the chosen wake animation. Safe to call at any time.
    func uncover() {
        guard coveredAt != nil else { return }
        removeFailsafeMonitor()
        coveredAt = nil
        coveredScreen = nil
        guard Preferences.wakeAnimation, !Preferences.reduceMotion,
              let screen = ScreenGeometry.targetScreen(),
              let renderer else {
            finish()
            return
        }
        play(.wake(nextWake()), on: screen, using: renderer)
    }

    /// Ensures the black veil can never outlive the lock screen even if macOS drops a notification.
    func failsafe() {
        guard let since = coveredAt, Date().timeIntervalSince(since) > 1, !ScreenGeometry.isScreenLocked else { return }
        if let screen = coveredScreen, CGDisplayIsAsleep(ScreenGeometry.displayID(screen)) != 0 { return }
        uncover()
    }

    // MARK: - Previews

    func preview(plugged: Bool) {
        let reaction: LightScore.Reaction = Preferences.reduceMotion
            ? .glow(warm: !plugged)
            : (plugged ? .plugIn : .unplug)
        startReaction(reaction, ignoreFullscreen: true)
    }

    func previewGlow(warm: Bool) {
        startReaction(.glow(warm: warm), ignoreFullscreen: true)
    }

    /// Dims the screen first, then reveals it with the requested (or configured) wake animation.
    func previewWake(style: WakeStyle? = nil) {
        guard !ScreenGeometry.isScreenLocked,
              let screen = ScreenGeometry.targetScreen(),
              CGDisplayIsAsleep(ScreenGeometry.displayID(screen)) == 0 else {
            return
        }
        if Preferences.reduceMotion {
            previewGlow(warm: false)
            return
        }
        guard let renderer else {
            pending = .wakePreview(style)
            prepare()
            return
        }
        guard coveredAt == nil else { return }
        finish()
        let chosen = style ?? nextWake()
        let p = makePanel(on: screen)
        p.backgroundColor = .black
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            p.animator().alphaValue = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            MainActor.assumeIsolated {
                let light = LivingLight.shared
                guard light.panel === p, light.coveredAt == nil else { return }
                p.alphaValue = 1
                light.play(.wake(chosen), on: screen, using: renderer)
            }
        }
    }

    // MARK: - Drawing

    private func nextWake() -> WakeStyle {
        if let picked = WakeStyle(rawValue: Preferences.wakeStyle) {
            return picked
        }
        let defaults = UserDefaults.standard
        let turn = defaults.integer(forKey: "wakeTurn")
        defaults.set((turn + 1) % WakeStyle.allCases.count, forKey: "wakeTurn")
        return WakeStyle.allCases[abs(turn) % WakeStyle.allCases.count]
    }

    private func startReaction(_ r: LightScore.Reaction, ignoreFullscreen: Bool) {
        guard !ScreenGeometry.isScreenLocked,
              let screen = ScreenGeometry.targetScreen(),
              CGDisplayIsAsleep(ScreenGeometry.displayID(screen)) == 0 else {
            return
        }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        if !ignoreFullscreen && ScreenGeometry.isFullscreen(on: screen, windows: windows) {
            return
        }
        guard let renderer else {
            pending = .play(r, ignoreFullscreen: ignoreFullscreen)
            prepare()
            return
        }
        play(r, on: screen, using: renderer, windows: windows)
    }

    private func play(_ r: LightScore.Reaction, on screen: NSScreen, using renderer: LightRenderer, windows: [[String: Any]]? = nil) {
        let reuse = r.isWake ? panel : nil
        if reuse == nil {
            finish()
        } else {
            stopDrawing()
        }

        let size = screen.frame.size
        let p = reuse ?? makePanel(on: screen)
        p.setFrame(screen.frame, display: false)
        guard let root = p.contentView?.layer, let view = p.contentView else {
            finish()
            return
        }

        // Prevent App Nap from delaying frames during this short ~1s animation.
        awake = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "ChargeLight animation"
        )

        let snapshot = windows ?? (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]])
        let (pill, cornerRadius) = ScreenGeometry.pillRect(on: screen, windows: snapshot)
        activeScreen = screen
        targetPill = pill
        targetRadius = cornerRadius
        lastPillProbe = 0
        lastTickTime = nil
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
        suppressWakeHalo = r.isWake && ScreenGeometry.isFullscreen(on: screen, windows: snapshot)

        // Strip rects in top-left screen points: edges only for power/glow, whole screen at 1x for wake.
        let d = Self.stripDepth
        let whole = CGRect(origin: .zero, size: size)
        let top = CGRect(x: 0, y: 0, width: size.width, height: d)
        let left = CGRect(x: 0, y: d, width: d, height: max(0, size.height - d))
        let right = CGRect(x: size.width - d, y: d, width: d, height: max(0, size.height - d))
        let rects: [CGRect]
        switch r {
        case .wake:
            rects = [whole]
        case .glow:
            rects = [top]
        case .plugIn, .unplug:
            rects = [top]
                + (base.side != ChargerSide.right.rawValue ? [left] : [])
                + (base.side != ChargerSide.left.rawValue ? [right] : [])
        }

        let scale = r.isWake ? 1 : screen.backingScaleFactor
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
        frames = 0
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
        let dt = lastTickTime.map { min(max(now - $0, 0), 0.1) } ?? (1.0 / 60.0)
        lastTickTime = now
        let t = now - begin
        guard t < LightScore.duration(r) else {
            finish()
            return
        }

        // Follow Vorssaint's island as its Plugged in / On battery banner opens (only while animating).
        if !r.isWake,
           Preferences.autoDetectIsland,
           Preferences.islandWidth == nil,
           let screen = activeScreen,
           screen.frame.size == CGSize(width: CGFloat(base.W), height: CGFloat(base.H)) {
            if now - lastPillProbe >= 0.05 {
                lastPillProbe = now
                let updated = ScreenGeometry.pillRect(on: screen)
                targetPill = updated.rect
                targetRadius = updated.cornerRadius
            }
            let alpha = Float(1.0 - exp(-dt * 16.0))
            base.pillX += (Float(targetPill.midX - screen.frame.minX) - base.pillX) * alpha
            base.pillY += (Float(screen.frame.maxY - targetPill.maxY) - base.pillY) * alpha
            base.pillW += (Float(targetPill.width) - base.pillW) * alpha
            base.pillH += (Float(targetPill.height) - base.pillH) * alpha
            base.pillR += (Float(targetRadius) - base.pillR) * alpha
        }

        LightScore.apply(r, at: t, to: &base)
        if suppressWakeHalo { base.halo = 0 }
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
        frames += 1
        // Drop the plain black backdrop once drawn wake frames are on screen.
        if frames == 3, r.isWake {
            panel?.backgroundColor = .clear
        }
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

    private func removeFailsafeMonitor() {
        if let monitor = failsafeMonitor {
            NSEvent.removeMonitor(monitor)
            failsafeMonitor = nil
        }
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
        activeScreen = nil
        lastTickTime = nil
    }

    func finish() {
        pending = nil
        removeFailsafeMonitor()
        stopDrawing()
        coveredAt = nil
        coveredScreen = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

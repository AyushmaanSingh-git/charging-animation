import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let powerMonitor = PowerMonitor()
    private let audioMonitor = AudioDeviceMonitor()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        LivingLight.shared.prepare()

        powerMonitor.onPowerChange = { plugged in
            LivingLight.shared.powerChanged(plugged: plugged)
        }
        powerMonitor.onLowBattery = {
            LivingLight.shared.moment(warm: true)
        }
        powerMonitor.start()

        audioMonitor.onHeadphonesConnected = {
            LivingLight.shared.moment(warm: false)
        }
        audioMonitor.start()

        installObservers()

        let args = ProcessInfo.processInfo.arguments
        if args.contains("--preview-wake") {
            LivingLight.shared.previewWake()
        } else if args.contains("--preview-unplug") {
            LivingLight.shared.preview(plugged: false)
        } else if args.contains("--preview") {
            LivingLight.shared.preview(plugged: true)
        }
    }

    private func installObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        let dnc = DistributedNotificationCenter.default()

        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ block: @escaping @MainActor () -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { block() }
            }
            observers.append((center, token))
        }

        observe(ws, NSWorkspace.screensDidSleepNotification) {
            LivingLight.shared.cover()
        }
        observe(ws, NSWorkspace.screensDidWakeNotification) {
            if !ScreenGeometry.isScreenLocked {
                LivingLight.shared.uncover()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                MainActor.assumeIsolated { LivingLight.shared.failsafe() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                MainActor.assumeIsolated { LivingLight.shared.failsafe() }
            }
        }
        observe(ws, NSWorkspace.didWakeNotification) {
            if !ScreenGeometry.isScreenLocked {
                LivingLight.shared.uncover()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                MainActor.assumeIsolated { LivingLight.shared.failsafe() }
            }
        }
        observe(dnc, Notification.Name("com.apple.screenIsLocked")) {
            LivingLight.shared.cover()
        }
        observe(dnc, Notification.Name("com.apple.screenIsUnlocked")) {
            LivingLight.shared.uncover()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard url.scheme?.lowercased() == "chargelight" else { continue }
            let action = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
            let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            func query(_ name: String) -> String? {
                queryItems?.first(where: { $0.name == name })?.value?.lowercased()
            }

            switch action {
            case "plugin", "preview":
                LivingLight.shared.preview(plugged: true)
            case "unplug":
                LivingLight.shared.preview(plugged: false)
            case "wake":
                let style = query("style").flatMap(WakeStyle.init(rawValue:))
                LivingLight.shared.previewWake(style: style)
            case "glow":
                LivingLight.shared.previewGlow(warm: query("warm") == "1")
            case "quit":
                NSApp.terminate(nil)
            default:
                break
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        LivingLight.shared.preview(plugged: true)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        for (center, token) in observers {
            center.removeObserver(token)
        }
        observers.removeAll()
        audioMonitor.stop()
        powerMonitor.stop()
        LivingLight.shared.finish()
    }
}

import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let powerMonitor = PowerMonitor()
    private var sleepObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        LivingLight.shared.prepare()

        powerMonitor.onPowerChange = { plugged in
            LivingLight.shared.powerChanged(plugged: plugged)
        }
        powerMonitor.start()

        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                LivingLight.shared.finish()
            }
        }

        let args = ProcessInfo.processInfo.arguments
        if args.contains("--preview-unplug") {
            LivingLight.shared.preview(plugged: false)
        } else if args.contains("--preview") {
            LivingLight.shared.preview(plugged: true)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard url.scheme?.lowercased() == "chargelight" else { continue }
            let action = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
            switch action {
            case "plugin", "preview":
                LivingLight.shared.preview(plugged: true)
            case "unplug":
                LivingLight.shared.preview(plugged: false)
            case "glow":
                let warm = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?
                    .first(where: { $0.name == "warm" })?
                    .value == "1"
                LivingLight.shared.previewGlow(warm: warm)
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
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }
        powerMonitor.stop()
        LivingLight.shared.finish()
    }
}

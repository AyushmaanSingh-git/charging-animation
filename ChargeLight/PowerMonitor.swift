import Foundation
import IOKit.ps

@MainActor
private enum PowerEventRouter {
    static var monitor: PowerMonitor?
}

/// Pure kernel event-driven AC power listener. Zero timers, zero polling.
@MainActor
final class PowerMonitor {
    var onPowerChange: ((Bool) -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var lastPlugged: Bool?
    private var startedAt = Date.distantPast

    private var settled: Bool {
        Date().timeIntervalSince(startedAt) > 0.5
    }

    func start() {
        stop()
        startedAt = Date()
        lastPlugged = Self.readPluggedState()
        PowerEventRouter.monitor = self

        let callback: @convention(c) (UnsafeMutableRawPointer?) -> Void = { _ in
            Task { @MainActor in
                PowerEventRouter.monitor?.powerChanged()
            }
        }

        if let src = IOPSNotificationCreateRunLoopSource(callback, nil) {
            let retained = src.takeRetainedValue()
            runLoopSource = retained
            CFRunLoopAddSource(CFRunLoopGetMain(), retained, .commonModes)
        }
    }

    func stop() {
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            runLoopSource = nil
        }
        if PowerEventRouter.monitor === self {
            PowerEventRouter.monitor = nil
        }
    }

    private func powerChanged() {
        guard let plugged = Self.readPluggedState() else { return }
        let previous = lastPlugged
        lastPlugged = plugged
        if settled, let previous, previous != plugged {
            onPowerChange?(plugged)
        }
    }

    static func readPluggedState() -> Bool? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        var fallbackState: String?
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any],
                  let state = desc[kIOPSPowerSourceStateKey as String] as? String else {
                continue
            }
            if (desc[kIOPSTypeKey as String] as? String) == kIOPSInternalBatteryType {
                return state == kIOPSACPowerValue
            }
            if fallbackState == nil {
                fallbackState = state
            }
        }

        return fallbackState.map { $0 == kIOPSACPowerValue }
    }
}

import Foundation
import IOKit.ps

struct PowerState: Equatable {
    var plugged: Bool
    var level: Int
}

@MainActor
private enum PowerEventRouter {
    static var monitor: PowerMonitor?
}

/// Pure kernel event-driven AC power and battery threshold listener. Zero timers, zero polling.
@MainActor
final class PowerMonitor {
    var onPowerChange: ((Bool) -> Void)?
    var onLowBattery: (() -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var lastState: PowerState?
    private var startedAt = Date.distantPast

    private var settled: Bool {
        Date().timeIntervalSince(startedAt) > 0.5
    }

    nonisolated static func shouldTriggerLowBattery(previous: PowerState, current: PowerState) -> Bool {
        !current.plugged && previous.plugged == current.plugged && previous.level > 20 && current.level <= 20
    }

    func start() {
        stop()
        startedAt = Date()
        lastState = Self.readPowerState()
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
        guard let current = Self.readPowerState() else { return }
        let previous = lastState
        lastState = current
        guard settled, let previous else { return }

        if previous.plugged != current.plugged {
            onPowerChange?(current.plugged)
        } else if Self.shouldTriggerLowBattery(previous: previous, current: current) {
            onLowBattery?()
        }
    }

    static func readPowerState() -> PowerState? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        var fallback: PowerState?
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any],
                  let state = desc[kIOPSPowerSourceStateKey as String] as? String else {
                continue
            }
            let cap = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 100
            let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int ?? 100
            let level = maxCap > 0 ? Int(Double(cap) / Double(maxCap) * 100) : 100
            let parsed = PowerState(plugged: state == kIOPSACPowerValue, level: level)
            if (desc[kIOPSTypeKey as String] as? String) == kIOPSInternalBatteryType {
                return parsed
            }
            if fallback == nil {
                fallback = parsed
            }
        }

        return fallback
    }
}

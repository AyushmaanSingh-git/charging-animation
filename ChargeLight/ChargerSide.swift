import CoreGraphics
import Foundation
import IOKit

enum ChargerSide: Float {
    case left = 0
    case right = 1
    /// Unknown side: run the edge light up both sides.
    case both = 2

    /// MacBooks whose ports are all on the left.
    static func portsOnlyOnLeft(model: String) -> Bool {
        model.hasPrefix("MacBookAir")
            || [
                "MacBookPro17,1", "Mac14,7",                                          // 13-inch MacBook Pro
                "Mac14,2", "Mac14,15", "Mac15,12", "Mac15,13", "Mac16,12", "Mac16,13" // MacBook Air
            ].contains(model)
    }

    static func current(on display: CGDirectDisplayID, override: String = Preferences.chargerSide) -> ChargerSide {
        switch override {
        case "left":
            return .left
        case "right":
            return .right
        case "both":
            return .both
        default:
            guard CGDisplayIsBuiltin(display) != 0 else { return .both }
            return portsOnlyOnLeft(model: model) || magSafeConnected ? .left : .both
        }
    }

    private static let model: String = {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &buf, &size, nil, 0)
        return String(cString: buf)
    }()

    /// MagSafe is on the left of every MacBook that has it.
    private static var magSafeConnected: Bool {
        for cls in ["AppleTCControllerType10", "AppleTCControllerType11", "AppleHPMInterfaceType10", "AppleHPMInterfaceType11"] {
            var it: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &it) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(it) }
            while case let service = IOIteratorNext(it), service != 0 {
                defer { IOObjectRelease(service) }
                func prop(_ key: String) -> Any? {
                    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
                }
                if (prop("PortTypeDescription") as? String)?.contains("MagSafe") == true,
                   prop("ConnectionActive") as? Bool == true {
                    return true
                }
            }
        }
        return false
    }
}

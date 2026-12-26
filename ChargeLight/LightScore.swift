import Foundation

/// Matches `struct U` in `ChargeLight.metal`: 22 floats, same exact order (88 bytes).
struct LightUniforms {
    var t: Float = 0
    var plug: Float = 0
    var plugA: Float = 0
    var tail: Float = 420
    var hit: Float = 0
    var hitA: Float = 0
    var unplug: Float = 0
    var unplugA: Float = 0
    var halo: Float = 0
    var warm: Float = 0
    var pillX: Float = 0
    var pillY: Float = 0
    var pillW: Float = 0
    var pillH: Float = 0
    var pillR: Float = 0
    var W: Float = 0
    var H: Float = 0
    var scale: Float = 1
    var ox: Float = 0
    var oy: Float = 0
    var side: Float = 0
    var peak: Float = 1
}

/// Pure timing curves for plug-in, unplug, and Reduce Motion glow reactions.
enum LightScore {
    enum Reaction: Equatable {
        case plugIn
        case unplug
        case glow(warm: Bool)
    }

    /// When the light reaches the notch/island.
    static let arrival = 0.5

    static func duration(_ reaction: Reaction) -> Double {
        switch reaction {
        case .plugIn:
            return 1.45
        case .unplug:
            return 0.9
        case .glow:
            return 0.9
        }
    }

    /// Distance the light travels: up the side, round the corner, to the notch edge.
    static func railLength(_ u: LightUniforms) -> Float {
        let toIsland: Float
        if u.side == ChargerSide.right.rawValue {
            toIsland = u.W - u.pillX
        } else if u.side == ChargerSide.both.rawValue {
            toIsland = max(u.pillX, u.W - u.pillX)
        } else {
            toIsland = u.pillX
        }
        return u.H - 26 + 1.5708 * 26 + max(0, toIsland - u.pillW / 2 - 26)
    }

    static func ramp(_ a: Double, _ b: Double, _ x: Double) -> Float {
        let k = min(max((x - a) / (b - a), 0), 1)
        return Float(k * k * (3 - 2 * k))
    }

    static func apply(_ reaction: Reaction, at t: Double, to u: inout LightUniforms) {
        u.t = Float(t)
        u.plug = 0
        u.plugA = 0
        u.tail = 420
        u.hit = 0
        u.hitA = 0
        u.unplug = 0
        u.unplugA = 0
        u.halo = 0
        u.warm = 0

        switch reaction {
        case .plugIn:
            // Gathers speed as if pulled into the notch, then the tail follows it through.
            u.plug = railLength(u) * Float(pow(min(t / arrival, 1), 1.5))
            u.tail = 420 - 360 * ramp(arrival - 0.05, arrival + 0.3, t)
            u.plugA = ramp(0, 0.06, t) * (1 - ramp(arrival + 0.05, arrival + 0.4, t))
            let k = min(max((t - arrival) / 0.6, 0), 1)
            u.hit = Float(1 - pow(1 - k, 2.6))
            u.hitA = t < arrival ? 0 : Float(pow(1 - k, 1.6))
            u.halo = ramp(arrival - 0.04, arrival + 0.08, t) * (1 - ramp(0.85, 1.42, t))
        case .unplug:
            let k = min(t / 0.5, 1)
            u.unplug = railLength(u) * Float(1 - pow(k, 1.7) * 0.99)
            u.tail = 190
            u.unplugA = ramp(0, 0.04, t) * (1 - ramp(0.4, 0.6, t))
            u.warm = 1 - ramp(0.45, 0.88, t)
            u.halo = 0.7 * (1 - ramp(0, 0.28, t))
        case .glow(let warm):
            u.warm = warm ? 1 : 0
            u.halo = ramp(0, 0.3, t) * (1 - ramp(0.4, 0.88, t)) * 0.8
        }
    }
}

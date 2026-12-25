import simd

/// Simple, predictable ball flight shared by the games.
enum Ballistics {
    static let gravity = SIMD3<Float>(0, -9.81, 0)

    /// Velocity that carries a ball from one point to another in exactly `seconds`.
    static func velocity(from start: SIMD3<Float>, to end: SIMD3<Float>, seconds: Float) -> SIMD3<Float> {
        (end - start) / seconds - gravity * (seconds / 2)
    }

    /// Where the pointing ray from the eyes crosses the upright plane at depth `z`.
    static func point(_ pointer: SIMD3<Float>, atDepth z: Float) -> SIMD3<Float>? {
        guard pointer.z < -0.05 else { return nil }
        return InputFrame.eye + pointer * ((z - InputFrame.eye.z) / pointer.z)
    }
}

/// A swing is a pinch or button press, or a quick movement of the hand. It stays live briefly,
/// so slightly early swings still connect.
struct SwingDetector {
    private var last: SIMD3<Float>?
    private var live: Float = 0

    mutating func update(_ input: InputFrame, dt: Float) -> Bool {
        var swung = input.primaryBegan
        if input.source == .hand, let last, dt > 0, simd_distance(last, input.pointer) / dt > 1.8 {
            swung = true
        }
        last = input.pointer
        live = swung ? 0.25 : max(live - dt, 0)
        return live > 0
    }

    mutating func consume() { live = 0 }
}

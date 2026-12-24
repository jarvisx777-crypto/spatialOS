import Foundation
import simd

/// Pure orientation maths, separate from CoreMotion so it can be tested without a device.
/// World space: +x right, +y up, -z forward.
struct HeadOrientation {
    /// CoreMotion's reference frame has +z up; ours has +y up.
    private static let worldFromReference = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
    /// The interface is locked to landscapeRight: the top of the phone points to the viewer's left.
    private static let deviceFromScreen = simd_quatf(angle: -.pi / 2, axis: SIMD3(0, 0, 1))

    var sensitivity: Float = 1
    var smoothing: Float = 0.2

    private var filtered: simd_quatf?
    private var recenterYaw: Float = 0
    private var unwrappedYaw: Float = 0
    private var needsRecenter = true

    /// Where the device will be after `latency` seconds, assuming it keeps turning at `rate`
    /// (rad/s in the device frame). Hides part of the motion-to-photon delay.
    static func predict(_ attitude: simd_quatf, rate: SIMD3<Float>, latency: Float) -> simd_quatf {
        let speed = simd_length(rate)
        guard speed > 1e-4 else { return attitude }
        return attitude * simd_quatf(angle: speed * latency, axis: rate / speed)
    }

    static func head(fromAttitude q: simd_quatf) -> simd_quatf {
        (worldFromReference * q * deviceFromScreen).normalized
    }

    /// Heading taken from the head's right axis, which stays well defined when looking straight
    /// up or down (the forward axis does not).
    static func yaw(of head: simd_quatf) -> Float {
        let right = head.act(SIMD3(1, 0, 0))
        return atan2(-right.z, right.x)
    }

    mutating func recenter() { needsRecenter = true }

    /// Returns the recentred head orientation. Only yaw is recentred: pitch and roll stay tied
    /// to gravity so the horizon is always level.
    mutating func update(attitude: simd_quatf, dt: Float) -> simd_quatf {
        let raw = Self.head(fromAttitude: attitude)
        let head: simd_quatf
        if let previous = filtered {
            let dot = min(abs(simd_dot(previous.vector, raw.vector)), 1)
            let angle = 2 * acos(dot)
            // Smooth jitter when nearly still; get out of the way during real movement.
            let tau = smoothing * 0.08 / (1 + angle * 40)
            let alpha = tau > 1e-5 ? 1 - exp(-max(dt, 0) / tau) : 1
            head = simd_slerp(previous, raw, alpha).normalized
        } else {
            head = raw
        }

        let yaw = Self.yaw(of: head)
        if filtered == nil { unwrappedYaw = yaw }
        unwrappedYaw += remainder(yaw - unwrappedYaw, 2 * .pi)
        filtered = head
        if needsRecenter {
            recenterYaw = unwrappedYaw
            needsRecenter = false
        }

        let turned = (unwrappedYaw - recenterYaw) * sensitivity
        return (simd_quatf(angle: turned - yaw, axis: SIMD3(0, 1, 0)) * head).normalized
    }
}

/// Fires once after a condition has held for `duration`, then waits for release.
struct DwellTrigger {
    var duration: Float
    private(set) var elapsed: Float = 0
    private var armed = true

    init(duration: Float) { self.duration = duration }

    var progress: Float { armed ? min(elapsed / duration, 1) : 0 }

    mutating func update(active: Bool, dt: Float) -> Bool {
        guard active else {
            elapsed = 0
            armed = true
            return false
        }
        guard armed else { return false }
        elapsed += dt
        guard elapsed >= duration else { return false }
        armed = false
        return true
    }
}

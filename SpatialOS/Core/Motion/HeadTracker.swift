import CoreMotion
import simd

/// 3DoF head tracking: rotation only. A phone in a passive viewer cannot measure head position.
@MainActor
final class HeadTracker {
    /// Rough render-to-display delay at 60 Hz.
    private static let predictionSeconds: Float = 0.03

    private let motion = CMMotionManager()
    private var orientation = HeadOrientation()
    private var dragYaw: Float = 0
    private var dragPitch: Float = 0

    /// False in the simulator, where dragging looks around instead.
    var isMotionAvailable: Bool { motion.isDeviceMotionAvailable }

    func configure(_ settings: VRSettings) {
        orientation.sensitivity = settings.turnSensitivity
        orientation.smoothing = settings.smoothing
    }

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1 / 100
        // No magnetometer: headset magnets and speakers would drag the heading around.
        // The cost is slow yaw drift, which recentring corrects.
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical)
    }

    func stop() { motion.stopDeviceMotionUpdates() }

    func recenter() {
        orientation.recenter()
        dragYaw = 0
    }

    func drag(dx: Float, dy: Float) {
        guard !isMotionAvailable else { return }
        dragYaw += dx * 0.004
        dragPitch = (dragPitch + dy * 0.004).clamped(to: -1.5...1.5)
    }

    func currentHead(dt: Float) -> simd_quatf {
        guard isMotionAvailable else {
            let yaw = simd_quatf(angle: dragYaw, axis: SIMD3(0, 1, 0))
            let pitch = simd_quatf(angle: dragPitch, axis: SIMD3(1, 0, 0))
            return yaw * pitch
        }
        guard let sample = motion.deviceMotion else { return simd_quatf(angle: 0, axis: SIMD3(0, 1, 0)) }
        let q = sample.attitude.quaternion
        let attitude = simd_quatf(ix: Float(q.x), iy: Float(q.y), iz: Float(q.z), r: Float(q.w))
        let r = sample.rotationRate
        let predicted = HeadOrientation.predict(
            attitude, rate: SIMD3(Float(r.x), Float(r.y), Float(r.z)), latency: Self.predictionSeconds)
        return orientation.update(attitude: predicted, dt: dt)
    }
}

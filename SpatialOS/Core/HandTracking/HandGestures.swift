import Foundation
import simd

/// One hand from one camera frame. Points are tangents from the camera axis (x right, y up), so
/// they give a direction. The camera cannot measure how far away the hand is.
struct HandPose {
    enum Joint: CaseIterable {
        case wrist, thumbTip, indexPIP, indexTip, middleMCP, middlePIP, middleTip
        case ringPIP, ringTip, littlePIP, littleTip
    }

    var points: [Joint: SIMD2<Float>]
    var confidence: Float
    var isRight: Bool?

    private func distance(_ a: Joint, _ b: Joint) -> Float? {
        guard let a = points[a], let b = points[b] else { return nil }
        return simd_distance(a, b)
    }

    /// Thumb-to-index gap relative to palm length, so it doesn't depend on distance.
    var pinchRatio: Float? {
        guard let gap = distance(.thumbTip, .indexTip),
              let palm = distance(.wrist, .middleMCP), palm > 1e-3 else { return nil }
        return gap / palm
    }

    /// A finger is straight when its tip is clearly further from the wrist than its middle joint.
    private func isStraight(_ tip: Joint, _ pip: Joint) -> Bool? {
        guard let t = distance(tip, .wrist), let p = distance(pip, .wrist) else { return nil }
        return t > p * 1.12
    }

    var shape: HandShape {
        let fingers = [isStraight(.indexTip, .indexPIP), isStraight(.middleTip, .middlePIP),
                       isStraight(.ringTip, .ringPIP), isStraight(.littleTip, .littlePIP)]
        switch fingers {
        case [true, true, true, true]: return .openPalm
        case [false, false, false, false]: return .fist
        case [true, true, false, false]: return .twoFingers
        case [true, false, false, false]: return .point
        default: return .other
        }
    }

    /// Pinching moves the index tip, so aim from between the two fingertips.
    var aim: SIMD2<Float>? {
        guard let index = points[.indexTip] else { return nil }
        guard let thumb = points[.thumbTip] else { return index }
        return (index + thumb) / 2
    }

    /// Which way the index finger leans, as a tangent offset. A straight finger poking forward
    /// reads near zero; one tilted to the right leans right. Used to refine the pointing ray.
    var fingerTilt: SIMD3<Float>? {
        guard let tip = points[.indexTip], let pip = points[.indexPIP] else { return nil }
        let lean = tip - pip
        let length = simd_length(lean)
        guard length > 1e-4 else { return nil }
        // Palm length normalises for distance: far hands give a shorter finger.
        let palm = points[.wrist].flatMap { w in points[.middleMCP].map { simd_distance(w, $0) } } ?? 0.1
        return SIMD3(lean / max(palm, 1e-3), 0)
    }

    /// Middle-finger knuckle: the most stable point on a moving hand, used for swipe tracking.
    var palmCentre: SIMD2<Float>? { points[.middleMCP] }
}

enum HandShape: String { case point, openPalm, fist, twoFingers, other }

enum SwipeDirection { case left, right, up, down }

struct HandState {
    var isTracked = false
    var aim = SIMD2<Float>(0, 0)
    /// Index finger lean, in tangent units. `nil` until the hand has been seen cleanly.
    var fingerTip: SIMD3<Float>?
    var isPinching = false
    var pinchBegan = false
    /// Not set when tracking is lost mid-pinch: a vanished hand is not a deliberate release.
    var pinchEnded = false
    var shape = HandShape.other
    var palmHeld = false
    var fistHeld = false
    var swipe: SwipeDirection?
}

/// Turns noisy per-frame poses into stable states and one-shot events.
struct GestureRecognizer {
    /// Pinch closes below this gap and opens again above 1.6 times it.
    var pinchThreshold: Float = 0.28
    var minimumConfidence: Float = 0.4

    static let lostAfter: Double = 0.35
    static let holdTime: Double = 0.6
    private static let pinchFrames = 2
    private static let swipeWindow: Double = 0.3
    private static let swipeTravel: Float = 0.45

    private(set) var state = HandState()
    private var lastSeen = -Double.infinity
    private var pinchCount = 0
    private var shapeSince = 0.0
    private var shapeFired = false
    private var swipeReadyAt = 0.0
    private var trail: [(time: Double, point: SIMD2<Float>)] = []

    /// Call once per rendered frame. Pass `isNew` only when the camera delivered a new result.
    mutating func update(_ pose: HandPose?, isNew: Bool, time: Double) -> HandState {
        state.pinchBegan = false
        state.pinchEnded = false
        state.palmHeld = false
        state.fistHeld = false
        state.swipe = nil

        if isNew, let pose, pose.confidence >= minimumConfidence, let aim = pose.aim {
            observe(pose, aim: aim, time: time)
        } else if time - lastSeen > Self.lostAfter, state.isTracked {
            state = HandState()
            pinchCount = 0
            trail.removeAll()
        }
        return state
    }

    private mutating func observe(_ pose: HandPose, aim: SIMD2<Float>, time: Double) {
        if state.isTracked {
            // Heavy smoothing for small jitter, almost none for fast moves.
            let distance = simd_distance(aim, state.aim)
            state.aim += (aim - state.aim) * min(0.25 + distance * 6, 1)
        } else {
            state.aim = aim
            shapeSince = time
            shapeFired = false
        }
        state.isTracked = true
        lastSeen = time

        updatePinch(pose)
        updateShape(state.isPinching ? .other : pose.shape, time: time)
        updateSwipe(pose, time: time)
    }

    private mutating func updatePinch(_ pose: HandPose) {
        guard let ratio = pose.pinchRatio else { return }
        let wants = ratio < (state.isPinching ? pinchThreshold * 1.6 : pinchThreshold)
        guard wants != state.isPinching else {
            pinchCount = 0
            return
        }
        pinchCount += 1
        guard pinchCount >= Self.pinchFrames else { return }
        pinchCount = 0
        state.isPinching = wants
        if wants { state.pinchBegan = true } else { state.pinchEnded = true }
    }

    private mutating func updateShape(_ shape: HandShape, time: Double) {
        if shape != state.shape {
            state.shape = shape
            shapeSince = time
            shapeFired = false
        }
        guard !shapeFired, time - shapeSince >= Self.holdTime else { return }
        shapeFired = true
        state.palmHeld = shape == .openPalm
        state.fistHeld = shape == .fist
    }

    private mutating func updateSwipe(_ pose: HandPose, time: Double) {
        guard let palm = pose.points[.middleMCP], !state.isPinching else {
            trail.removeAll()
            return
        }
        trail.append((time, palm))
        trail.removeAll { time - $0.time > Self.swipeWindow }
        guard time >= swipeReadyAt, let first = trail.first else { return }
        let d = palm - first.point
        guard max(abs(d.x), abs(d.y)) > Self.swipeTravel else { return }
        if abs(d.x) > abs(d.y) * 1.5 {
            state.swipe = d.x > 0 ? .right : .left
        } else if abs(d.y) > abs(d.x) * 1.5 {
            state.swipe = d.y > 0 ? .up : .down
        } else { return }
        swipeReadyAt = time + 0.7
        trail.removeAll()
        shapeSince = time // a moving palm is not a held palm
    }
}

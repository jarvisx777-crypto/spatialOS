import GameController
import QuartzCore
import simd

/// What every menu and game reads. None of them know which device produced it.
struct InputFrame {
    /// `.gaze`: look to aim, dwell or tap to select. `.hand`: index finger points at the screen.
    /// `.controller`: a connected remote or gamepad; the head still aims when the stick is not moving.
    enum Source { case gaze, hand, controller }

    static let eye = SIMD3<Float>(0, 1.6, 0)

    var source = Source.gaze
    /// Where the head faces.
    var gaze = SIMD3<Float>(0, 0, -1)
    /// Where the user points. For `.hand` this is built from the fingertip's position on the camera
    /// image, mapped onto the region in front of the head, and refined by the index finger's direction.
    var pointer = SIMD3<Float>(0, 0, -1)
    var primaryBegan = false
    var primaryHeld = false
    var primaryEnded = false
    var pause = false
    var cancel = false
    var swipe: SwipeDirection?
    var handShape = HandShape.other
    var guardHeld = false
}

/// Turns a hand seen by the rear camera into a pointer in world space.
///
/// The camera shows a slice of the room in front of the headset. A fingertip at a given spot in
/// that image is taken to be in the same direction from the head, so pointing at the left of the
/// image moves the cursor left, and raising the finger moves it up. The camera image is wider than
/// the head's view, so the centre part of the image is used at full strength and the edges clamp.
struct HandPointer {
    /// Camera tangents seen at each edge of the image (half-width, half-height).
    static let halfWidth: Float = 0.55
    static let halfHeight: Float = 0.40

    /// Direction in head space (x right, y up, -z forward).
    static func direction(aim: SIMD2<Float>, fingerTip: SIMD3<Float>? = nil) -> SIMD3<Float> {
        let x = aim.x / halfWidth, y = aim.y / halfHeight
        // Head-space point on a plane 1 m ahead, with the edges gently landed.
        let plane = SIMD3(x, y, -1)
        var direction = simd_normalize(plane)
        // A straight index finger also tells us where it is aimed. Blend that in when it is clear,
        // so the cursor tracks the finger rather than the whole hand.
        if let fingerTip, simd_length(fingerTip) > 1e-3 {
            let tilt = SIMD2(fingerTip.x, fingerTip.y)
            let pulled = SIMD3(x + tilt.x * 0.6, y + tilt.y * 0.6, -1)
            direction = simd_normalize(simd_normalize(pulled))
        }
        return direction
    }
}

/// Merges controller, hand and gaze. A lost hand falls back to gaze on the same frame.
struct InputRouter {
    private var controllerWasDown = false

    struct Controller {
        var primary = false
        var cancel = false
        var pause = false
        var guardHeld = false
        /// Signed stick/d-pad movement, for scrolling and switching modes.
        var moveX: Float = 0
        var moveY: Float = 0
        var recenter = false
    }

    mutating func merge(head: simd_quatf, hand: HandState, controller: Controller?) -> InputFrame {
        var frame = InputFrame()
        frame.gaze = head.act(SIMD3(0, 0, -1))
        frame.pointer = frame.gaze

        let down = controller?.primary ?? false
        defer { controllerWasDown = down }
        if hand.isTracked {
            frame.source = .hand
            let finger = hand.fingerTip.map { hand.isPinching ? nil : $0 }
            frame.pointer = simd_normalize(head.act(HandPointer.direction(aim: hand.aim, fingerTip: finger)))
            frame.primaryBegan = hand.pinchBegan
            frame.primaryHeld = hand.isPinching
            frame.primaryEnded = hand.pinchEnded
            frame.pause = hand.palmHeld
            frame.cancel = hand.fistHeld
            frame.swipe = hand.swipe
            frame.handShape = hand.shape
        } else if let controller, controller.hasAction {
            frame.source = .controller
        }
        if let controller {
            frame.primaryBegan = frame.primaryBegan || (down && !controllerWasDown)
            frame.primaryHeld = frame.primaryHeld || down
            frame.primaryEnded = frame.primaryEnded || (!down && controllerWasDown)
            frame.pause = frame.pause || controller.pause
            frame.cancel = frame.cancel || controller.cancel
            frame.guardHeld = controller.guardHeld
            // A stick or d-pad scrolls and switches modes, exactly like a hand swipe.
            if controller.moveX < -0.6 { frame.swipe = frame.swipe ?? .left }
            if controller.moveX > 0.6 { frame.swipe = frame.swipe ?? .right }
            if controller.moveY > 0.6 { frame.swipe = frame.swipe ?? .up }
            if controller.moveY < -0.6 { frame.swipe = frame.swipe ?? .down }
        }
        return frame
    }
}

extension InputRouter.Controller {
    var isActive: Bool {
        primary || cancel || pause || guardHeld || abs(moveX) > 0.15 || abs(moveY) > 0.15
    }
    var hasAction: Bool {
        primary || cancel || pause || guardHeld || abs(moveX) > 0.3 || abs(moveY) > 0.3
    }
}

/// Reads Bluetooth gamepads and VR remotes. Two shapes are supported:
/// - an extended gamepad: A clicks, B backs, Menu pauses, stick/d-pad moves;
/// - a simple remote, such as a phone VR box clicker or media remote, which presents as a plain
///   game controller: its click button clicks, and its shoulder/play buttons pause and back.
@MainActor
final class ControllerReader {
    private var pauseWasDown = false
    private var cancelWasDown = false
    private var revealed = false
    private var lastChange: TimeInterval = 0

    /// Called by the listener when iOS reports a controller connecting, disconnecting or a button press.
    func announceConnect() {
        revealed = true
        lastChange = CACurrentMediaTime()
    }

    func read() -> InputRouter.Controller? {
        let controllers = GCController.controllers()
        guard let controller = controllers.first(where: { $0.extendedGamepad != nil })
            ?? controllers.first else { return nil }
        pauseWasDown = false
        cancelWasDown = false

        if let pad = controller.extendedGamepad {
            let pause = pad.buttonMenu.isPressed, cancel = pad.buttonB.isPressed
            let stick = pad.leftThumbstick
            let dpad = pad.dpad
            var x = stick.xAxis.value + (dpad.right.isPressed ? 1 : 0) - (dpad.left.isPressed ? 1 : 0)
            var y = stick.yAxis.value + (dpad.up.isPressed ? 1 : 0) - (dpad.down.isPressed ? 1 : 0)
            x = x.clamped(to: -1...1)
            y = y.clamped(to: -1...1)
            let primary = pad.buttonA.isPressed || pad.rightTrigger.isPressed
            if primary || cancel || pause { note() }
            let result = InputRouter.Controller(
                primary: primary, cancel: cancel && !cancelWasDown, pause: pause && !pauseWasDown,
                guardHeld: pad.leftTrigger.isPressed, moveX: x, moveY: y)
            cancelWasDown = cancel
            pauseWasDown = pause
            return result.isActive ? result : nil
        }

        // Simple remote: click button, play/pause, shoulder buttons.
        let buttons = controller.physicalInputProfile.buttons
        let click = buttons[.buttonA]?.isPressed ?? buttons[.buttonX]?.isPressed ?? false
        let play = buttons[.buttonPause]?.isPressed ?? false
        let shoulder = buttons[.leftShoulder]?.isPressed ?? buttons[.rightShoulder]?.isPressed ?? false
        let primary = click || shoulder
        let pause = play, cancel = buttons[.buttonB]?.isPressed ?? false
        if primary || pause || cancel { note() }
        let result = InputRouter.Controller(
            primary: primary, cancel: cancel && !cancelWasDown, pause: pause && !pauseWasDown)
        cancelWasDown = cancel
        pauseWasDown = pause
        return result.isActive ? result : nil
    }

    private func note() {
        lastChange = CACurrentMediaTime()
        revealed = true
    }

    /// Short text describing what is connected, for the control settings screen.
    func summary() -> String {
        let controllers = GCController.controllers()
        guard !controllers.isEmpty else { return "No gamepad or remote connected" }
        return controllers.map { c in
            let pad = c.extendedGamepad != nil ? "gamepad" : "simple remote"
            return "\(c.vendorName ?? "Controller") (\(pad))"
        }.joined(separator: ", ")
    }
}

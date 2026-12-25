import GameController
import simd

/// What every menu and game reads. None of them know which device produced it.
struct InputFrame {
    enum Source { case gaze, hand, controller }

    static let eye = SIMD3<Float>(0, 1.6, 0)

    var source = Source.gaze
    /// Where the head faces.
    var gaze = SIMD3<Float>(0, 0, -1)
    /// Where the user points: the hand when visible, otherwise the head.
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

/// Merges controller, hand and gaze. A lost hand falls back to gaze on the same frame.
struct InputRouter {
    private var controllerWasDown = false

    struct Controller {
        var primary = false
        var cancel = false
        var pause = false
        var guardHeld = false
    }

    mutating func merge(head: simd_quatf, hand: HandState, controller: Controller?) -> InputFrame {
        var frame = InputFrame()
        frame.gaze = head.act(SIMD3(0, 0, -1))
        frame.pointer = frame.gaze

        let down = controller?.primary ?? false
        defer { controllerWasDown = down }
        if hand.isTracked {
            frame.source = .hand
            frame.pointer = simd_normalize(head.act(SIMD3(hand.aim, -1)))
            frame.primaryBegan = hand.pinchBegan
            frame.primaryHeld = hand.isPinching
            frame.primaryEnded = hand.pinchEnded
            frame.pause = hand.palmHeld
            frame.cancel = hand.fistHeld
            frame.swipe = hand.swipe
            frame.handShape = hand.shape
        } else if controller != nil {
            frame.source = .controller
        }
        if let controller {
            frame.primaryBegan = frame.primaryBegan || (down && !controllerWasDown)
            frame.primaryHeld = frame.primaryHeld || down
            frame.primaryEnded = frame.primaryEnded || (!down && controllerWasDown)
            frame.pause = frame.pause || controller.pause
            frame.cancel = frame.cancel || controller.cancel
            frame.guardHeld = controller.guardHeld
        }
        return frame
    }
}

/// Reads whichever Bluetooth gamepad is connected.
@MainActor
final class ControllerReader {
    private var pauseWasDown = false
    private var cancelWasDown = false

    func read() -> InputRouter.Controller? {
        guard let pad = GCController.current?.extendedGamepad else { return nil }
        let pause = pad.buttonMenu.isPressed, cancel = pad.buttonB.isPressed
        defer {
            pauseWasDown = pause
            cancelWasDown = cancel
        }
        return .init(primary: pad.buttonA.isPressed || pad.rightTrigger.isPressed,
                     cancel: cancel && !cancelWasDown, pause: pause && !pauseWasDown,
                     guardHeld: pad.leftTrigger.isPressed)
    }
}

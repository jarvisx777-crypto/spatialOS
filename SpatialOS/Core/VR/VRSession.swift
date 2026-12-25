import MetalKit
import simd

/// Connects settings, head tracking and rendering, one frame at a time.
@MainActor
final class VRSession: NSObject, MTKViewDelegate {
    /// Look down at the ring around your feet for this long to recentre without touching the phone.
    static let recenterDwellSeconds: Float = 1.5
    private static let recenterPitch: Float = -50 * .pi / 180

    let tracker = HeadTracker()
    let renderer: StereoRenderer
    var settings: VRSettings {
        didSet {
            apply()
            if active, settings.handTracking != oldValue.handTracking
                || settings.ultraWideCamera != oldValue.ultraWideCamera {
                camera.stop()
                startCamera()
            }
        }
    }
    let scene: SceneKind
    let world = VRWorld()
    var onExit: (() -> Void)?

    private let camera = HandCamera()
    private let controller = ControllerReader()
    private let sounds = SoundEffects()
    private var gestures = GestureRecognizer()
    private var router = InputRouter()
    private var sampleID = -1
    private var active = false
    private(set) var stats = FrameStats()

    private var dwell = DwellTrigger(duration: VRSession.recenterDwellSeconds)
    private var lastFrame: CFTimeInterval?
    private var frameIndex = 0
    private var thermalScale: Float = 1

    init(settings: VRSettings, scene: SceneKind) throws {
        self.settings = settings
        self.scene = scene
        renderer = try StereoRenderer()
        super.init()
        apply()
        renderer.onGPUTime = { [weak self] in self?.stats.recordGPU(seconds: $0) }
    }

    private func apply() {
        tracker.configure(settings)
        gestures.pinchThreshold = settings.pinchThreshold
        sounds.volume = settings.volume
    }

    /// The calibration preview never opens the camera.
    private func startCamera() {
        if settings.handTracking, scene == .home { camera.start(ultraWide: settings.ultraWideCamera) }
    }

    func setActive(_ active: Bool) {
        self.active = active
        lastFrame = nil
        if active {
            tracker.start()
            startCamera()
        } else {
            tracker.stop()
            camera.stop()
            sounds.stop()
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard view.drawableSize.width > 1, view.drawableSize.height > 1 else { return }
        let now = CACurrentMediaTime()
        let interval = lastFrame.map { now - $0 } ?? 0
        lastFrame = now
        stats.recordFrame(interval: interval)
        let dt = Float(min(interval, 0.1))

        if frameIndex % 60 == 0 {
            thermalScale = ThermalPolicy.resolutionMultiplier(for: ProcessInfo.processInfo.thermalState)
        }
        frameIndex += 1

        var head = tracker.currentHead(dt: dt)
        let forward = head.act(SIMD3(0, 0, -1))
        if dwell.update(active: asin(forward.y.clamped(to: -1...1)) < Self.recenterPitch, dt: dt) {
            tracker.recenter()
            head = tracker.currentHead(dt: 0)
        }

        let canvas = scene == .home ? interact(head: head, time: now, dt: dt) : Canvas()
        renderer.draw(in: view, optics: StereoOptics(settings: settings, display: metrics(for: view)),
                      head: head, dwell: dwell.progress, scale: settings.renderScale * thermalScale,
                      scene: scene, canvas: canvas)
    }

    /// Reads input, advances the menu or game, and returns what to draw.
    private func interact(head: simd_quatf, time: Double, dt: Float) -> Canvas {
        let sample = camera.sample
        let preferred = sample.hands.first { $0.isRight == settings.rightHanded }
        let pose = preferred ?? sample.hands.max { $0.confidence < $1.confidence }
        var hand = gestures.update(pose, isNew: sample.id != sampleID, time: time)
        sampleID = sample.id
        hand.aim *= settings.cursorGain

        let input = router.merge(head: head, hand: hand, controller: controller.read())
        for event in world.update(input, dt: dt) { sounds.play(event) }
        if world.wantsRecenter {
            world.wantsRecenter = false
            tracker.recenter()
        }
        if world.wantsExit, let exit = onExit {
            onExit = nil
            DispatchQueue.main.async(execute: exit) // not while drawing
        }

        var canvas = world.draw(status: status(source: input.source))
        if input.source == .hand {
            let center = InputFrame.eye + input.pointer * 2
            let axes = facingAxes(center)
            let pinched = input.primaryHeld
            canvas.mesh.ring(center: center, inner: pinched ? 0 : 0.018, outer: pinched ? 0.02 : 0.028,
                             u: axes.right, v: axes.up, segments: 24,
                             color: SIMD3(0.4, 0.75, 1), material: .lit)
            // The detected joints, so you can see what the camera sees.
            for point in (pose?.points ?? [:]).values {
                let p = InputFrame.eye + simd_normalize(head.act(SIMD3(point, -1))) * 2.05
                canvas.mesh.ring(center: p, inner: 0, outer: 0.007, u: axes.right, v: axes.up,
                                 segments: 8, color: SIMD3(0.45, 0.2, 1), material: .lit)
            }
        }
        return canvas
    }

    private func status(source: InputFrame.Source) -> String {
        guard settings.handTracking else { return "Hand tracking is off. Using gaze" }
        let status = camera.status
        guard status == .running else { return status.label }
        let d = camera.diagnostics
        return String(format: "%@ · %.0f fps · %.0f ms · %d seen", status.label,
                      d.framesPerSecond, d.milliseconds, d.handsVisible)
    }

    /// A smaller view is treated as a scaled-down panel, so the calibration preview shows exactly
    /// what the headset will.
    private func metrics(for view: MTKView) -> DisplayMetrics {
        let native = view.window?.screen.nativeBounds.size ?? CGSize(width: 1170, height: 2532)
        let panelMM = Float(max(native.width, native.height)) / DisplayMetrics.iPhone14.pixelsPerMM
        let size = view.drawableSize
        return DisplayMetrics(widthPx: Float(size.width), heightPx: Float(size.height),
                              pixelsPerMM: Float(size.width) / panelMM)
    }
}

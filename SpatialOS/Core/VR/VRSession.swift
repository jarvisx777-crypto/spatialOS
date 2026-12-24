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
    var settings: VRSettings { didSet { tracker.configure(settings) } }
    private(set) var stats = FrameStats()

    private var dwell = DwellTrigger(duration: VRSession.recenterDwellSeconds)
    private var lastFrame: CFTimeInterval?
    private var frameIndex = 0
    private var thermalScale: Float = 1

    init(settings: VRSettings) throws {
        self.settings = settings
        renderer = try StereoRenderer()
        super.init()
        tracker.configure(settings)
        renderer.onGPUTime = { [weak self] in self?.stats.recordGPU(seconds: $0) }
    }

    func setActive(_ active: Bool) {
        lastFrame = nil
        if active { tracker.start() } else { tracker.stop() }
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

        renderer.draw(in: view, optics: StereoOptics(settings: settings, display: metrics(for: view)),
                      head: head, dwell: dwell.progress, scale: settings.renderScale * thermalScale)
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

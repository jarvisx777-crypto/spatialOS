import AVFoundation
import Vision

enum HandCameraStatus: Equatable {
    case off, starting, running, denied, unavailable
    case failed(String)

    var label: String {
        switch self {
        case .off: return "Hand tracking is off"
        case .starting: return "Starting camera"
        case .running: return "Hand tracking on"
        case .denied: return "Camera access is off. Using gaze"
        case .unavailable: return "No camera found. Using gaze"
        case .failed: return "Camera stopped. Using gaze"
        }
    }
}

struct HandCameraDiagnostics: Equatable {
    var framesPerSecond: Double = 0
    var milliseconds: Double = 0
    var handsVisible = 0
}

/// Rear camera into Vision hand landmarks. Frames are analysed in memory and dropped: nothing is
/// stored or sent anywhere.
final class HandCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Sample {
        var id = 0
        var hands: [HandPose] = []
    }

    // Guarded by `lock`.
    private let lock = NSLock()
    private var _sample = Sample()
    private var _status = HandCameraStatus.off
    private var _diagnostics = HandCameraDiagnostics()

    // Used only on `queue`.
    private let queue = DispatchQueue(label: "hand-camera", qos: .userInteractive)
    private var session: AVCaptureSession?
    private var wanted = false
    private var tangents = SIMD2<Float>(0.7, 0.52)
    private var lastFrame = 0.0
    private let request: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()

    var sample: Sample { lock.withLock { _sample } }
    var status: HandCameraStatus { lock.withLock { _status } }
    var diagnostics: HandCameraDiagnostics { lock.withLock { _diagnostics } }

    private func set(_ status: HandCameraStatus) { lock.withLock { _status = status } }

    func start(ultraWide: Bool) {
        let types: [AVCaptureDevice.DeviceType] = ultraWide
            ? [.builtInUltraWideCamera, .builtInWideAngleCamera] : [.builtInWideAngleCamera]
        // Look for a camera before asking permission, so there is no pointless prompt.
        guard let device = types.lazy.compactMap({
            AVCaptureDevice.default($0, for: .video, position: .back)
        }).first else { return set(.unavailable) }

        set(.starting)
        queue.async { self.wanted = true }
        AVCaptureDevice.requestAccess(for: .video) { granted in
            self.queue.async {
                guard granted else { return self.set(.denied) }
                guard self.wanted, self.session == nil else { return }
                self.configure(device)
            }
        }
    }

    func stop() {
        queue.async {
            self.wanted = false
            self.session?.stopRunning()
            self.session = nil
            self.lock.withLock {
                self._sample = Sample(id: self._sample.id + 1)
                self._status = .off
                self._diagnostics = HandCameraDiagnostics()
            }
        }
    }

    private func configure(_ device: AVCaptureDevice) {
        do {
            let session = AVCaptureSession()
            let input = try AVCaptureDeviceInput(device: device)
            let output = AVCaptureVideoDataOutput()
            session.beginConfiguration()
            session.sessionPreset = .vga640x480 // plenty for landmarks, and cool to run
            guard session.canAddInput(input), session.canAddOutput(output) else {
                return set(.failed("Unsupported camera configuration"))
            }
            session.addInput(input)
            session.addOutput(output)
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            // The app is locked to landscapeRight, which is the rear sensor's natural orientation.
            if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(0) {
                connection.videoRotationAngle = 0
            }
            session.commitConfiguration()

            try device.lockForConfiguration()
            let thirty = CMTime(value: 1, timescale: 30)
            if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.maxFrameRate >= 30 }) {
                device.activeVideoMinFrameDuration = thirty
                device.activeVideoMaxFrameDuration = thirty
            }
            device.unlockForConfiguration()

            let horizontal = tan(device.activeFormat.videoFieldOfView / 2 * .pi / 180)
            tangents = SIMD2(horizontal, horizontal * 480 / 640)
            self.session = session
            session.startRunning()
            set(session.isRunning ? .running : .failed("The camera did not start"))
        } catch {
            set(.failed(error.localizedDescription))
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let start = CACurrentMediaTime()
        try? VNImageRequestHandler(cmSampleBuffer: buffer, orientation: .up).perform([request])
        let hands = (request.results ?? []).compactMap(pose)
        let end = CACurrentMediaTime()
        let interval = start - lastFrame
        lastFrame = start
        lock.withLock {
            _sample = Sample(id: _sample.id + 1, hands: hands)
            _diagnostics.handsVisible = hands.count
            _diagnostics.milliseconds += ((end - start) * 1000 - _diagnostics.milliseconds) * 0.1
            if interval > 0, interval < 1 {
                _diagnostics.framesPerSecond += (1 / interval - _diagnostics.framesPerSecond) * 0.1
            }
        }
    }

    private static let joints: [HandPose.Joint: VNHumanHandPoseObservation.JointName] = [
        .wrist: .wrist, .thumbTip: .thumbTip, .indexPIP: .indexPIP, .indexTip: .indexTip,
        .middleMCP: .middleMCP, .middlePIP: .middlePIP, .middleTip: .middleTip,
        .ringPIP: .ringPIP, .ringTip: .ringTip, .littlePIP: .littlePIP, .littleTip: .littleTip,
    ]

    private func pose(_ observation: VNHumanHandPoseObservation) -> HandPose? {
        guard let all = try? observation.recognizedPoints(.all) else { return nil }
        var points: [HandPose.Joint: SIMD2<Float>] = [:]
        for (joint, name) in Self.joints {
            guard let p = all[name], p.confidence > 0.3 else { continue }
            let centered = SIMD2(Float(p.location.x), Float(p.location.y)) * 2 - 1
            points[joint] = centered * tangents
        }
        let right: Bool? = observation.chirality == .unknown ? nil : observation.chirality == .right
        return HandPose(points: points, confidence: observation.confidence, isRight: right)
    }
}

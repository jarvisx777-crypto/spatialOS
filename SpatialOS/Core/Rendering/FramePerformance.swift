import Foundation

/// Lowers resolution before the phone overheats and iOS throttles the GPU for us.
enum ThermalPolicy {
    static func resolutionMultiplier(for state: ProcessInfo.ThermalState) -> Float {
        switch state {
        case .nominal, .fair: return 1
        case .serious: return 0.8
        case .critical: return 0.6
        @unknown default: return 0.8
        }
    }
}

/// Measured numbers for one VR session.
struct FrameStats: Equatable {
    static let target: Double = 1 / 60

    private(set) var frames = 0
    private(set) var lateFrames = 0
    private(set) var seconds = 0.0
    private(set) var gpuFrames = 0
    private(set) var gpuSeconds = 0.0

    var averageFPS: Double { seconds > 0 ? Double(frames) / seconds : 0 }
    var averageGPUMilliseconds: Double { gpuFrames > 0 ? gpuSeconds / Double(gpuFrames) * 1000 : 0 }
    var latePercent: Double { frames > 0 ? Double(lateFrames) / Double(frames) * 100 : 0 }

    mutating func recordFrame(interval: Double) {
        // Gaps this long are pauses such as app switching, not rendering.
        guard interval > 0, interval < 0.5 else { return }
        frames += 1
        seconds += interval
        if interval > Self.target * 1.5 { lateFrames += 1 }
    }

    mutating func recordGPU(seconds: Double) {
        guard seconds > 0 else { return }
        gpuFrames += 1
        gpuSeconds += seconds
    }
}

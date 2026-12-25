import Combine
import Foundation

/// Every user-tunable value, stored as one JSON blob. Physical lengths are millimetres.
struct VRSettings: Codable, Equatable {
    // Eyes and lenses
    /// Distance between the user's pupils. Sets the virtual camera separation (depth strength).
    var ipdMM: Float = 63
    /// Physical distance between the headset's lens centres. Sets where each eye image is centred.
    var lensSeparationMM: Float = 62
    /// Lens centre height relative to the middle of the screen (positive is up).
    var lensVerticalOffsetMM: Float = 0
    var screenToLensMM: Float = 42
    /// Radial distortion. Defaults approximate a Cardboard-class viewer; tune them per headset.
    var k1: Float = 0.44
    var k2: Float = 0.16
    /// Upper limit on the per-eye field of view.
    var maxFOVDegrees: Float = 100

    // Head tracking
    /// 1 is true one-to-one rotation, the most comfortable setting.
    var turnSensitivity: Float = 1
    var smoothing: Float = 0.2

    // Performance
    var renderScale: Float = 1

    // Hands and sound
    var handTracking = true
    /// The main camera is the default; try ultra wide if your hands leave the frame.
    var ultraWideCamera = false
    var rightHanded = true
    var pinchThreshold: Float = 0.28
    /// Above 1, small hand movements travel further.
    var cursorGain: Float = 1
    var volume: Float = 0.7

    enum Limits {
        static let ipd: ClosedRange<Float> = 52...74
        static let lensSeparation: ClosedRange<Float> = 52...72
        static let verticalOffset: ClosedRange<Float> = -8...8
        static let screenToLens: ClosedRange<Float> = 30...60
        static let k1: ClosedRange<Float> = 0...0.8
        static let k2: ClosedRange<Float> = 0...0.6
        static let fov: ClosedRange<Float> = 70...110
        static let sensitivity: ClosedRange<Float> = 0.5...2
        static let smoothing: ClosedRange<Float> = 0...1
        static let renderScale: ClosedRange<Float> = 0.5...1
        static let pinch: ClosedRange<Float> = 0.18...0.45
        static let cursorGain: ClosedRange<Float> = 1...2
        static let volume: ClosedRange<Float> = 0...1
    }

    func clamped() -> VRSettings {
        var s = self
        s.ipdMM = ipdMM.clamped(to: Limits.ipd)
        s.lensSeparationMM = lensSeparationMM.clamped(to: Limits.lensSeparation)
        s.lensVerticalOffsetMM = lensVerticalOffsetMM.clamped(to: Limits.verticalOffset)
        s.screenToLensMM = screenToLensMM.clamped(to: Limits.screenToLens)
        s.k1 = k1.clamped(to: Limits.k1)
        s.k2 = k2.clamped(to: Limits.k2)
        s.maxFOVDegrees = maxFOVDegrees.clamped(to: Limits.fov)
        s.turnSensitivity = turnSensitivity.clamped(to: Limits.sensitivity)
        s.smoothing = smoothing.clamped(to: Limits.smoothing)
        s.renderScale = renderScale.clamped(to: Limits.renderScale)
        s.pinchThreshold = pinchThreshold.clamped(to: Limits.pinch)
        s.cursorGain = cursorGain.clamped(to: Limits.cursorGain)
        s.volume = volume.clamped(to: Limits.volume)
        return s
    }

    /// Overlays saved values on the defaults, so adding a setting later never wipes a calibration.
    static func decode(_ data: Data) -> VRSettings {
        guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defaults = try? JSONEncoder().encode(VRSettings()),
              var merged = try? JSONSerialization.jsonObject(with: defaults) as? [String: Any]
        else { return VRSettings() }
        merged.merge(saved) { _, new in new }
        guard let data = try? JSONSerialization.data(withJSONObject: merged),
              let settings = try? JSONDecoder().decode(VRSettings.self, from: data)
        else { return VRSettings() }
        return settings.clamped()
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    private static let key = "vr.settings"
    private let defaults: UserDefaults

    @Published var settings: VRSettings {
        didSet {
            guard settings != oldValue, let data = try? JSONEncoder().encode(settings) else { return }
            defaults.set(data, forKey: Self.key)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = defaults.data(forKey: Self.key).map(VRSettings.decode) ?? VRSettings()
    }

    func reset() { settings = VRSettings() }
}

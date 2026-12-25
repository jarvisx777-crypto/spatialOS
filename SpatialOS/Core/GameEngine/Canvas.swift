import simd

/// Photographed 360° surroundings. Credits are in ASSETS.md.
enum Surroundings: String, CaseIterable {
    case night, mountains, beach, cinema, basketball, tennis, cricket, boxing, arena

    static let homeChoices: [Surroundings] = [.night, .mountains, .beach, .cinema]

    var title: String { self == .night ? "Night sky" : rawValue.capitalized }
    var imageName: String { "env-\(rawValue)" }
    /// Fraction of a turn that brings the interesting part of the photo in front.
    var turn: Float {
        switch self {
        case .cinema: return 0.25
        case .boxing: return 0.12
        default: return 0
        }
    }
}

struct TextLabel: Equatable {
    var text: String
    var center: SIMD3<Float>
    /// Line height in metres.
    var height: Float
    var color = SIMD3<Float>(0.93, 0.95, 1)
    /// Dark backing, so text stays readable over a bright photograph.
    var plate = true
}

/// A translucent rounded rectangle. `right` and `up` are half extents.
struct Panel {
    var center: SIMD3<Float>
    var right: SIMD3<Float>
    var up: SIMD3<Float>
    var color: SIMD4<Float>
    var edge = SIMD4<Float>(0, 0, 0, 0)
    var radius: Float = 0.05
    var edgeWidth: Float = 0.008
}

/// Soft contact shadow lying on a horizontal surface.
struct Shadow {
    var center: SIMD3<Float>
    var radius: Float
    var strength: Float = 0.5
}

/// Everything that can change from one frame to the next.
struct Canvas {
    var mesh = SceneMesh()
    var labels: [TextLabel] = []
    var panels: [Panel] = []
    var shadows: [Shadow] = []
    var surroundings: Surroundings?

    mutating func text(_ text: String, _ center: SIMD3<Float>, _ height: Float,
                       color: SIMD3<Float> = SIMD3(0.93, 0.95, 1), plate: Bool = true) {
        labels.append(TextLabel(text: text, center: center, height: height, color: color, plate: plate))
    }

    mutating func shadow(_ x: Float, _ z: Float, radius: Float, strength: Float = 0.5) {
        shadows.append(Shadow(center: SIMD3(x, 0.02, z), radius: radius, strength: strength))
    }
}

/// Axes of a surface at `center` that faces the player's eyes.
func facingAxes(_ center: SIMD3<Float>) -> (right: SIMD3<Float>, up: SIMD3<Float>, normal: SIMD3<Float>) {
    let normal = simd_normalize(InputFrame.eye - center)
    let right = simd_normalize(simd_cross(SIMD3(0, 1, 0), normal))
    return (right, simd_cross(normal, right), normal)
}

/// Where a ray from the eyes crosses the plane through `center` that faces them, as offsets
/// along that plane. `nil` if pointing away.
func rayHit(_ direction: SIMD3<Float>, center: SIMD3<Float>) -> SIMD2<Float>? {
    let axes = facingAxes(center)
    let towards = simd_dot(direction, axes.normal)
    guard towards < -1e-4 else { return nil }
    let distance = simd_dot(center - InputFrame.eye, axes.normal) / towards
    let offset = InputFrame.eye + direction * distance - center
    return SIMD2(simd_dot(offset, axes.right), simd_dot(offset, axes.up))
}

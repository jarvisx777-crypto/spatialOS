import simd

struct TextLabel: Equatable {
    var text: String
    var center: SIMD3<Float>
    /// Line height in metres.
    var height: Float
    var color = SIMD3<Float>(0.93, 0.95, 1)
}

/// Everything that can change from one frame to the next.
struct Canvas {
    var mesh = SceneMesh()
    var labels: [TextLabel] = []

    mutating func text(_ text: String, _ center: SIMD3<Float>, _ height: Float,
                       color: SIMD3<Float> = SIMD3(0.93, 0.95, 1)) {
        labels.append(TextLabel(text: text, center: center, height: height, color: color))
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

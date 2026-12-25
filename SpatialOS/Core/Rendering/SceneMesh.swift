import Foundation
import simd

/// Mirrors `Vertex` in Shaders.metal.
struct SceneVertex {
    var position: SIMD4<Float>
    var normal: SIMD4<Float>
    var color: SIMD4<Float>
}

enum SceneMaterial: Float {
    case lit = 0, floor = 1, dwellRing = 2, reticle = 3
}

struct SceneMesh {
    private(set) var vertices: [SceneVertex] = []

    mutating func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>,
                       color: SIMD3<Float>, emissive: Float = 0, material: SceneMaterial = .lit) {
        let n = SIMD4(simd_normalize(simd_cross(b - a, c - a)), emissive)
        for p in [a, b, c, a, c, d] {
            vertices.append(SceneVertex(position: SIMD4(p, material.rawValue), normal: n, color: SIMD4(color, 1)))
        }
    }

    mutating func box(center c: SIMD3<Float>, size: SIMD3<Float>, color: SIMD3<Float>, emissive: Float = 0) {
        let h = size / 2
        // Each face: outward normal axis, then two tangents with u × v = normal.
        let axes: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            (SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)),
            (SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(1, 0, 0)),
            (SIMD3(0, 0, 1), SIMD3(1, 0, 0), SIMD3(0, 1, 0)),
        ]
        for (n, u, v) in axes {
            for s: Float in [1, -1] {
                let o = c + n * h * s, a = u * h * s, b = v * h
                quad(o - a - b, o + a - b, o + a + b, o - a + b, color: color, emissive: emissive)
            }
        }
    }

    mutating func sphere(center c: SIMD3<Float>, radius: Float, color: SIMD3<Float>) {
        let rows = 10, columns = 16
        func vertex(_ i: Int, _ j: Int) -> SceneVertex {
            let a = Float(i) / Float(rows) * .pi, b = Float(j) / Float(columns) * 2 * .pi
            let n = SIMD3(sin(a) * cos(b), cos(a), sin(a) * sin(b))
            return SceneVertex(position: SIMD4(c + n * radius, SceneMaterial.lit.rawValue),
                               normal: SIMD4(n, 0), color: SIMD4(color, 1))
        }
        for i in 0..<rows {
            for j in 0..<columns {
                let a = vertex(i, j), b = vertex(i + 1, j), d = vertex(i, j + 1), e = vertex(i + 1, j + 1)
                vertices += [a, b, e, a, e, d]
            }
        }
    }

    /// Flat ring spanned by `u` and `v`.
    mutating func ring(center c: SIMD3<Float>, inner: Float, outer: Float,
                       u: SIMD3<Float>, v: SIMD3<Float>, segments: Int = 48,
                       color: SIMD3<Float>, material: SceneMaterial) {
        func dir(_ i: Int) -> SIMD3<Float> {
            let a = Float(i) / Float(segments) * 2 * .pi
            return u * cos(a) + v * sin(a)
        }
        for i in 0..<segments {
            let p = dir(i), q = dir(i + 1)
            quad(c + p * inner, c + p * outer, c + q * outer, c + q * inner,
                 color: color, emissive: 1, material: material)
        }
    }
}

enum SceneKind: CaseIterable { case home, calibration }

enum CalibrationScene {
    static let eyeHeight: Float = 1.6
    /// Distances of the paired depth posts, in metres.
    static let postDistances: [Float] = [1, 2, 4, 8]

    static func build(_ kind: SceneKind = .calibration) -> SceneMesh {
        let blue = SIMD3<Float>(0.08, 0.3, 1.0)
        let violet = SIMD3<Float>(0.36, 0.12, 0.95)
        let graphite = SIMD3<Float>(0.09, 0.1, 0.13)
        var m = SceneMesh()

        let f: Float = 20
        m.quad(SIMD3(-f, 0, f), SIMD3(f, 0, f), SIMD3(f, 0, -f), SIMD3(-f, 0, -f),
               color: SIMD3(0.007, 0.008, 0.014), material: .floor)
        m.ring(center: SIMD3(0, 0.01, 0), inner: 0.8, outer: 0.88,
               u: SIMD3(1, 0, 0), v: SIMD3(0, 0, -1), color: blue, material: .dwellRing)

        // Columns all around, so turning in any direction has a reference. Blue ahead, violet behind.
        for i in 0..<16 {
            let a = (Float(i) + 0.5) / 16 * 2 * .pi
            let p = SIMD3(sin(a) * 10, 0, -cos(a) * 10)
            let accent = simd_mix(violet, blue, SIMD3(repeating: (cos(a) + 1) / 2))
            m.box(center: p + SIMD3(0, 2.4, 0), size: SIMD3(0.5, 4.8, 0.5), color: graphite)
            m.box(center: p * 0.972 + SIMD3(0, 2.4, 0), size: SIMD3(0.04, 4.2, 0.04), color: accent, emissive: 1)
        }

        // Head-locked gaze dot.
        m.ring(center: SIMD3(0, 0, -2), inner: 0, outer: 0.01, u: SIMD3(1, 0, 0), v: SIMD3(0, 1, 0),
               segments: 24, color: SIMD3(0.9, 0.95, 1), material: .reticle)
        guard kind == .calibration else { return m }

        // Flat lattice 3 m ahead: straight bars make wrong lens correction obvious.
        let z: Float = -3
        for i in -3...3 {
            let o = Float(i) * 0.5
            let color = i == 0 ? SIMD3<Float>(0.55, 0.7, 1.0) : blue * 0.55
            let t: Float = i == 0 ? 0.016 : 0.01
            m.box(center: SIMD3(o, eyeHeight, z), size: SIMD3(t, 3, t), color: color, emissive: 1)
            m.box(center: SIMD3(0, eyeHeight + o, z), size: SIMD3(3, t, t), color: color, emissive: 1)
        }
        m.ring(center: SIMD3(0, eyeHeight, z + 0.02), inner: 0.17, outer: 0.185,
               u: SIMD3(1, 0, 0), v: SIMD3(0, 1, 0), color: SIMD3(0.55, 0.7, 1.0), material: .lit)

        // Posts of identical size at known distances, to judge depth and eye separation.
        for (i, d) in postDistances.enumerated() {
            let angle: Float = 0.62 + Float(i) * 0.09
            for side: Float in [-1, 1] {
                let p = SIMD3(sin(angle) * d * side, 0, -cos(angle) * d)
                m.box(center: p + SIMD3(0, 0.6, 0), size: SIMD3(0.12, 1.2, 0.12), color: graphite * 2)
                m.box(center: p + SIMD3(0, 1.23, 0), size: SIMD3(0.14, 0.05, 0.14),
                      color: side < 0 ? blue : violet, emissive: 1)
            }
        }
        return m
    }
}

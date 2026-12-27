import Foundation
import simd

/// Mirrors `Vertex` in Shaders.metal.
struct SceneVertex {
    var position: SIMD4<Float>
    var normal: SIMD4<Float>
    var color: SIMD4<Float>
}

/// Matches the material numbers in Shaders.metal.
enum SceneMaterial: Float {
    case lit = 0, floor, dwellRing, reticle, court, wood, clay, basketball, tennisBall, cricketBall, glossy, metal
    case screen, skySphere, web
}

struct SceneMesh {
    private(set) var vertices: [SceneVertex] = []

    private mutating func vertex(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ color: SIMD3<Float>,
                                 _ material: SceneMaterial, emissive: Float = 0) {
        vertices.append(SceneVertex(position: SIMD4(p, material.rawValue), normal: SIMD4(n, emissive),
                                    color: SIMD4(color, 1)))
    }

    /// Copies prebuilt geometry, for things that never move.
    mutating func appendRaw(_ incoming: [SceneVertex]) { vertices.append(contentsOf: incoming) }

    mutating func append(_ other: SceneMesh) { vertices.append(contentsOf: other.vertices) }

    mutating func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>,
                       color: SIMD3<Float>, emissive: Float = 0, material: SceneMaterial = .lit) {
        let n = SIMD4(simd_normalize(simd_cross(b - a, c - a)), emissive)
        for p in [a, b, c, a, c, d] {
            vertices.append(SceneVertex(position: SIMD4(p, material.rawValue), normal: n, color: SIMD4(color, 1)))
        }
    }

    /// A surface showing video or web content. Texture coordinates ride in the colour channel.
    mutating func screen(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>,
                         material: SceneMaterial = .screen) {
        func uv(_ p: SIMD3<Float>, _ s: Float, _ t: Float) -> SceneVertex {
            SceneVertex(position: SIMD4(p, material.rawValue), normal: SIMD4(0, 0, 1, 0), color: SIMD4(s, t, 0, 1))
        }
        vertices += [uv(a, 0, 1), uv(b, 0, 0), uv(c, 1, 0), uv(a, 0, 1), uv(c, 1, 0), uv(d, 1, 1)]
    }

    /// Sphere seen from inside, with equirectangular coordinates.
    mutating func skySphere(radius: Float, segments: Int = 32) {
        func direction(_ i: Int, _ j: Int) -> SIMD3<Float> {
            let latitude = (Float(i) / 16 - 0.5) * .pi
            let longitude = Float(j) / Float(segments) * 2 * .pi
            return SIMD3(cos(latitude) * sin(longitude), sin(latitude), -cos(latitude) * cos(longitude))
        }
        for i in 0..<16 {
            for j in 0..<segments {
                let a = direction(i, j) * radius, b = direction(i + 1, j) * radius
                let c = direction(i + 1, j + 1) * radius, d = direction(i, j + 1) * radius
                meshQuad(a, b, c, d)
            }
        }
    }

    private mutating func meshQuad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>) {
        let normal = SIMD4<Float>(0, 1, 0, 0)
        for p in [a, b, c, a, c, d] {
            vertices.append(SceneVertex(position: SIMD4(p, SceneMaterial.skySphere.rawValue),
                                        normal: normal, color: SIMD4(0, 0, 0, 1)))
        }
    }

    /// Colour only, no lighting: for screen content and sky boxes.
    mutating func surface(_ corners: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>),
                          color: SIMD3<Float>, material: SceneMaterial) {
        quad(corners.0, corners.1, corners.2, corners.3, color: color, emissive: 1, material: material)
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

    /// Smooth sphere or ellipsoid. Ball materials receive the unspun surface direction in place of a
    /// colour, so their seams turn with `spin`.
    mutating func sphere(center c: SIMD3<Float>, radius: Float, color: SIMD3<Float>,
                         material: SceneMaterial = .lit, rows: Int = 20, columns: Int = 32,
                         scale: SIMD3<Float> = SIMD3(1, 1, 1),
                         spin: simd_quatf = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))) {
        let patterned = material == .basketball || material == .tennisBall || material == .cricketBall
        var grid: [SceneVertex] = []
        grid.reserveCapacity((rows + 1) * (columns + 1))
        for i in 0...rows {
            let a = Float(i) / Float(rows) * .pi
            for j in 0...columns {
                let b = Float(j) / Float(columns) * 2 * .pi
                let d = SIMD3<Float>(sin(a) * cos(b), cos(a), sin(a) * sin(b))
                let p = c + spin.act(d * scale) * radius
                let n = spin.act(simd_normalize(d / scale))
                grid.append(SceneVertex(position: SIMD4(p, material.rawValue), normal: SIMD4(n, 0),
                                        color: SIMD4(patterned ? d : color, 1)))
            }
        }
        let stride = columns + 1
        for i in 0..<rows {
            for j in 0..<columns {
                let a = i * stride + j, b = a + stride
                for k in [a, b, b + 1, a, b + 1, a + 1] { vertices.append(grid[k]) }
            }
        }
    }

    /// Smooth tapered tube from `a` to `b`. `flatten` below 1 squashes it front to back.
    mutating func tube(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ ra: Float, _ rb: Float, color: SIMD3<Float>,
                       material: SceneMaterial = .lit, segments: Int = 14, flatten: Float = 1) {
        let axis = b - a
        guard simd_length(axis) > 1e-5 else { return }
        let along = simd_normalize(axis)
        let reference: SIMD3<Float> = abs(along.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)
        let u = simd_normalize(simd_cross(along, reference))
        let v = simd_cross(along, u)
        func point(_ i: Int) -> (SIMD3<Float>, SIMD3<Float>) {
            let t = Float(i) / Float(segments) * 2 * .pi
            let offset = u * cos(t) + v * (sin(t) * flatten)
            let normal = simd_normalize(u * cos(t) + v * (sin(t) / flatten))
            return (offset, normal)
        }
        var previous = point(0)
        for i in 1...segments {
            let next = point(i)
            let p = a + previous.0 * ra, q = b + previous.0 * rb, r = b + next.0 * rb, s = a + next.0 * ra
            vertex(p, previous.1, color, material)
            vertex(q, previous.1, color, material)
            vertex(r, next.1, color, material)
            vertex(p, previous.1, color, material)
            vertex(r, next.1, color, material)
            vertex(s, next.1, color, material)
            previous = next
        }
    }

    /// A rounded limb: a tube with a ball at each end.
    mutating func capsule(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ ra: Float, _ rb: Float, color: SIMD3<Float>,
                          material: SceneMaterial = .lit) {
        tube(a, b, ra, rb, color: color, material: material)
        sphere(center: a, radius: ra, color: color, material: material, rows: 6, columns: 14)
        sphere(center: b, radius: rb, color: color, material: material, rows: 6, columns: 14)
    }

    /// Ring of round tubing in the plane of `u` and `v`.
    mutating func torus(center c: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>, radius: SIMD2<Float>,
                        thickness: Float, color: SIMD3<Float>, material: SceneMaterial = .glossy,
                        segments: Int = 36) {
        func point(_ i: Int) -> SIMD3<Float> {
            let t = Float(i) / Float(segments) * 2 * .pi
            return c + u * (cos(t) * radius.x) + v * (sin(t) * radius.y)
        }
        for i in 0..<segments {
            tube(point(i), point(i + 1), thickness, thickness, color: color, material: material, segments: 8)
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

        // The photographed surroundings replace the room; only the recentre ring and gaze dot remain.
        if kind == .home {
            m.ring(center: SIMD3(0, 0.03, 0), inner: 0.8, outer: 0.86,
                   u: SIMD3(1, 0, 0), v: SIMD3(0, 0, -1), color: blue, material: .dwellRing)
            m.ring(center: SIMD3(0, 0, -2), inner: 0, outer: 0.01, u: SIMD3(1, 0, 0), v: SIMD3(0, 1, 0),
                   segments: 24, color: SIMD3(0.9, 0.95, 1), material: .reticle)
            return m
        }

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

import simd

/// Original models built from smooth primitives.
extension SceneMesh {
    /// An athlete standing at `base`, facing the player (+z). Hands are placed where asked.
    mutating func person(at base: SIMD3<Float>, shirt: SIMD3<Float>, shorts: SIMD3<Float>,
                         leftHand: SIMD3<Float>? = nil, rightHand: SIMD3<Float>? = nil) {
        let skin = SIMD3<Float>(0.42, 0.21, 0.12), hair = SIMD3<Float>(0.03, 0.018, 0.01)
        let shoe = SIMD3<Float>(0.6, 0.62, 0.66)
        for side: Float in [-1, 1] {
            let hip = base + SIMD3(side * 0.1, 0.92, 0)
            let knee = base + SIMD3(side * 0.13, 0.5, 0.03)
            let foot = base + SIMD3(side * 0.15, 0.08, 0)
            capsule(hip, knee, 0.085, 0.06, color: shorts)
            capsule(knee, foot, 0.058, 0.04, color: skin)
            sphere(center: foot + SIMD3(0, -0.03, 0.05), radius: 0.075, color: shoe, material: .glossy,
                   rows: 6, columns: 12, scale: SIMD3(0.8, 0.65, 1.7))

            let shoulder = base + SIMD3(side * 0.21, 1.43, 0)
            let chosen = side < 0 ? leftHand : rightHand
            let hand = chosen ?? base + SIMD3(side * 0.3, 0.86, 0.05)
            let elbow = (shoulder + hand) / 2 + SIMD3(side * 0.08, -0.06, -0.04)
            capsule(shoulder, elbow, 0.065, 0.045, color: shirt)
            capsule(elbow, hand, 0.042, 0.03, color: skin)
            sphere(center: hand, radius: 0.045, color: skin, rows: 6, columns: 10)
        }
        tube(base + SIMD3(0, 0.88, 0), base + SIMD3(0, 1.12, 0), 0.17, 0.15, color: shorts, flatten: 0.65)
        tube(base + SIMD3(0, 1.1, 0), base + SIMD3(0, 1.44, 0), 0.15, 0.22, color: shirt, flatten: 0.6)
        sphere(center: base + SIMD3(0, 1.44, 0), radius: 0.22, color: shirt, rows: 6, columns: 18,
               scale: SIMD3(1, 0.4, 0.6))
        capsule(base + SIMD3(0, 1.45, 0), base + SIMD3(0, 1.57, 0), 0.052, 0.048, color: skin)
        sphere(center: base + SIMD3(0, 1.67, 0), radius: 0.108, color: skin, rows: 14, columns: 20, scale: SIMD3(0.92, 1.12, 0.98))
        sphere(center: base + SIMD3(0, 1.715, -0.018), radius: 0.11, color: hair, rows: 12, columns: 20, scale: SIMD3(0.98, 0.85, 1.02))
    }

    mutating func racket(center c: SIMD3<Float>, frame: SIMD3<Float>) {
        let u = SIMD3<Float>(1, 0, 0), v = SIMD3<Float>(0, 1, 0)
        torus(center: c, u: u, v: v, radius: SIMD2(0.13, 0.165), thickness: 0.011, color: frame)
        let string = SIMD3<Float>(0.7, 0.72, 0.6)
        for i in -4...4 {
            let x = Float(i) * 0.027
            let h = 0.165 * max(1 - (x / 0.13) * (x / 0.13), 0).squareRoot()
            tube(c + SIMD3(x, -h, 0), c + SIMD3(x, h, 0), 0.0012, 0.0012, color: string, segments: 4)
        }
        for i in -5...5 {
            let y = Float(i) * 0.028
            let w = 0.13 * max(1 - (y / 0.165) * (y / 0.165), 0).squareRoot()
            tube(c + SIMD3(-w, y, 0), c + SIMD3(w, y, 0), 0.0012, 0.0012, color: string, segments: 4)
        }
        let neck = c + SIMD3(0, -0.25, 0)
        for x: Float in [-0.06, 0.06] {
            tube(c + SIMD3(x, -0.145, 0), neck, 0.009, 0.01, color: frame, material: .glossy)
        }
        capsule(neck, neck + SIMD3(0, -0.2, 0), 0.017, 0.02, color: SIMD3(0.015, 0.016, 0.02))
    }

    /// Cricket bat with the middle of the blade at `c`.
    mutating func bat(center c: SIMD3<Float>) {
        let willow = SIMD3<Float>(0.62, 0.4, 0.17)
        let toe = c + SIMD3(0, -0.28, 0), shoulder = c + SIMD3(0, 0.22, 0)
        tube(toe, shoulder, 0.058, 0.054, color: willow, material: .glossy, segments: 24, flatten: 0.36)
        sphere(center: toe, radius: 0.058, color: willow, material: .glossy, scale: SIMD3(1, 0.3, 0.36))
        tube(shoulder, shoulder + SIMD3(0, 0.08, 0), 0.054, 0.018, color: willow, material: .glossy, flatten: 0.4)
        capsule(shoulder + SIMD3(0, 0.07, 0), shoulder + SIMD3(0, 0.34, 0), 0.017, 0.019,
                color: SIMD3(0.015, 0.03, 0.12))
    }

    /// Boxing glove pointing forwards (-z).
    mutating func glove(center c: SIMD3<Float>, side: Float, color: SIMD3<Float>) {
        sphere(center: c, radius: 0.085, color: color, material: .glossy, scale: SIMD3(0.95, 0.9, 1.2))
        capsule(c + SIMD3(-side * 0.075, -0.01, 0.02), c + SIMD3(-side * 0.05, -0.005, -0.045), 0.033, 0.03,
                color: color, material: .glossy)
        tube(c + SIMD3(0, -0.01, 0.07), c + SIMD3(side * 0.03, -0.05, 0.19), 0.062, 0.052,
             color: SIMD3(0.02, 0.022, 0.03), material: .glossy)
        torus(center: c + SIMD3(side * 0.008, -0.022, 0.11), u: SIMD3(1, 0, 0), v: SIMD3(0, 0.95, 0.31),
              radius: SIMD2(0.06, 0.06), thickness: 0.006, color: SIMD3(0.75, 0.76, 0.8), segments: 24)
    }

    /// Flat textured surface at height `y`, spanning the given x and z.
    mutating func floor(x: ClosedRange<Float>, z: ClosedRange<Float>, y: Float, tint: SIMD3<Float>,
                        material: SceneMaterial) {
        quad(SIMD3(x.lowerBound, y, z.upperBound), SIMD3(x.upperBound, y, z.upperBound),
             SIMD3(x.upperBound, y, z.lowerBound), SIMD3(x.lowerBound, y, z.lowerBound),
             color: tint, material: material)
    }
}

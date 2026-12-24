import Foundation
import simd

enum Eye: Int, CaseIterable {
    case left, right
    /// -1 for left, +1 for right.
    var side: Float { self == .left ? -1 : 1 }
}

/// Physical panel, in landscape.
struct DisplayMetrics: Equatable {
    var widthPx: Float
    var heightPx: Float
    /// iPhone 14 is 460 ppi, as are most OLED iPhones.
    var pixelsPerMM: Float = 460 / 25.4

    static let iPhone14 = DisplayMetrics(widthPx: 2532, heightPx: 1170)
}

/// Tangents of the half-angles from the lens axis to each edge. All positive.
struct EyeFrustum: Equatable {
    var left: Float
    var right: Float
    var bottom: Float
    var top: Float
    var width: Float { left + right }
    var height: Float { bottom + top }
}

/// Everything that depends on the headset's shape: where each lens sits over the panel, what
/// it shows of the scene, and how to pre-distort the image to cancel the lens.
struct StereoOptics: Equatable {
    let settings: VRSettings
    let display: DisplayMetrics

    init(settings: VRSettings, display: DisplayMetrics) {
        self.settings = settings.clamped()
        self.display = display
    }

    /// Maps a tangent on the panel to the tangent the eye perceives through the lens. A lens
    /// magnifies more towards its edge, so sampling the eye image with this function draws it
    /// barrel-shaped on the panel. The fragment shader has the same formula.
    func distort(_ r: Float) -> Float {
        let r2 = r * r
        return r * (1 + settings.k1 * r2 + settings.k2 * r2 * r2)
    }

    var pixelsPerTangent: Float { settings.screenToLensMM * display.pixelsPerMM }

    /// Lens centre in panel pixels, origin top-left.
    func lensCenterPx(_ eye: Eye) -> SIMD2<Float> {
        SIMD2(display.widthPx / 2 + eye.side * settings.lensSeparationMM / 2 * display.pixelsPerMM,
              display.heightPx / 2 - settings.lensVerticalOffsetMM * display.pixelsPerMM)
    }

    /// Asymmetric, because a lens rarely sits over the middle of its half of the panel.
    func frustum(_ eye: Eye) -> EyeFrustum {
        let c = lensCenterPx(eye)
        let limit = tan(settings.maxFOVDegrees / 2 * .pi / 180)
        func edge(_ px: Float) -> Float { min(distort(max(px, 1) / pixelsPerTangent), limit) }
        let half = display.widthPx / 2
        let x0 = eye == .left ? 0 : half
        return EyeFrustum(left: edge(c.x - x0), right: edge(x0 + half - c.x),
                          bottom: edge(display.heightPx - c.y), top: edge(c.y))
    }

    func projection(_ eye: Eye, near: Float = 0.05, far: Float = 100) -> simd_float4x4 {
        let f = frustum(eye)
        return simd_float4x4(columns: (
            SIMD4(2 / f.width, 0, 0, 0),
            SIMD4(0, 2 / f.height, 0, 0),
            SIMD4((f.right - f.left) / f.width, (f.top - f.bottom) / f.height, far / (near - far), -1),
            SIMD4(0, 0, near * far / (near - far), 0)))
    }

    /// Moves head space into eye space. The left eye sits at -x, so the world shifts by +x.
    func eyeFromHead(_ eye: Eye) -> simd_float4x4 {
        .translation(SIMD3(-eye.side * settings.ipdMM / 2000, 0, 0))
    }

    /// Per-eye texture size giving about one texel per panel pixel at the lens centre.
    func eyeTextureSize(scale: Float) -> (width: Int, height: Int) {
        let l = frustum(.left), r = frustum(.right)
        func size(_ tangents: Float) -> Int {
            max(64, Int(tangents * pixelsPerTangent * scale / 16) * 16)
        }
        return (size(max(l.width, r.width)), size(max(l.height, r.height)))
    }
}

extension simd_float4x4 {
    static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t, 1)
        return m
    }
}

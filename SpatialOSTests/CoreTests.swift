import simd
import XCTest
@testable import SpatialOS

final class StereoOpticsTests: XCTestCase {
    private func optics(_ edit: (inout VRSettings) -> Void = { _ in }) -> StereoOptics {
        var s = VRSettings()
        edit(&s)
        return StereoOptics(settings: s, display: .iPhone14)
    }

    /// Normalised device x of a point in head space.
    private func ndcX(_ o: StereoOptics, _ eye: Eye, _ p: SIMD3<Float>) -> Float {
        let c = o.projection(eye) * o.eyeFromHead(eye) * SIMD4(p, 1)
        return c.x / c.w
    }

    func testEyesAreMirrorImages() {
        let o = optics()
        let l = o.frustum(.left), r = o.frustum(.right)
        XCTAssertEqual(l.left, r.right, accuracy: 1e-4)
        XCTAssertEqual(l.right, r.left, accuracy: 1e-4)
        let p = SIMD3<Float>(0, 0, -2)
        XCTAssertEqual(ndcX(o, .left, p), -ndcX(o, .right, p), accuracy: 1e-4)
    }

    func testNearObjectsHaveMoreDisparity() {
        let o = optics()
        func disparity(_ z: Float) -> Float {
            ndcX(o, .left, SIMD3(0, 0, -z)) - ndcX(o, .right, SIMD3(0, 0, -z))
        }
        XCTAssertGreaterThan(disparity(1), disparity(4))
        XCTAssertGreaterThan(disparity(4), disparity(50))
    }

    func testFrustumEdgesAndDepthMapToClipLimits() {
        let o = optics()
        for eye in Eye.allCases {
            let f = o.frustum(eye), m = o.projection(eye, near: 0.1, far: 10)
            let nearCorner = m * SIMD4(f.right * 0.1, f.top * 0.1, -0.1, 1)
            XCTAssertEqual(nearCorner.x / nearCorner.w, 1, accuracy: 1e-4)
            XCTAssertEqual(nearCorner.y / nearCorner.w, 1, accuracy: 1e-4)
            XCTAssertEqual(nearCorner.z / nearCorner.w, 0, accuracy: 1e-4)
            let farCorner = m * SIMD4(-f.left * 10, -f.bottom * 10, -10, 1)
            XCTAssertEqual(farCorner.x / farCorner.w, -1, accuracy: 1e-4)
            XCTAssertEqual(farCorner.y / farCorner.w, -1, accuracy: 1e-4)
            XCTAssertEqual(farCorner.z / farCorner.w, 1, accuracy: 1e-4)
        }
    }

    func testFieldOfViewIsCapped() {
        let limit = tan(Float(35) * .pi / 180)
        let f = optics { $0.maxFOVDegrees = 70 }.frustum(.left)
        for edge in [f.left, f.right, f.top, f.bottom] { XCTAssertLessThanOrEqual(edge, limit + 1e-5) }
    }

    func testDistortionPushesOutwardsWithRadius() {
        let o = optics()
        XCTAssertEqual(o.distort(0), 0)
        XCTAssertGreaterThan(o.distort(0.8) / 0.8, o.distort(0.4) / 0.4)
    }
}

final class HeadOrientationTests: XCTestCase {
    private let forward = SIMD3<Float>(0, 0, -1)

    /// Inverse of the frame conversion: the CoreMotion attitude that yields a given head pose.
    private func attitude(for head: simd_quatf) -> simd_quatf {
        let worldFromReference = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
        let deviceFromScreen = simd_quatf(angle: -.pi / 2, axis: SIMD3(0, 0, 1))
        return worldFromReference.inverse * head * deviceFromScreen.inverse
    }

    private func yaw(_ degrees: Float) -> simd_quatf {
        simd_quatf(angle: degrees * .pi / 180, axis: SIMD3(0, 1, 0))
    }

    private func pitch(_ degrees: Float) -> simd_quatf {
        simd_quatf(angle: degrees * .pi / 180, axis: SIMD3(1, 0, 0))
    }

    private func assertEqual(_ a: SIMD3<Float>, _ b: SIMD3<Float>, line: UInt = #line) {
        XCTAssertLessThan(simd_distance(a, b), 1e-3, "\(a) != \(b)", line: line)
    }

    /// Built from physical axes, not from the inverse helper, so it checks the convention itself.
    func testPhoneUprightInLandscapeLooksLevel() {
        // Top of phone to the left, screen towards the viewer. In the reference frame (z up):
        // device +x points up, device +y points to the viewer's left.
        let up = SIMD3<Float>(0, 0, 1), left = SIMD3<Float>(-1, 0, 0)
        let q = simd_quatf(simd_float3x3(columns: (up, left, simd_cross(up, left))))
        let head = HeadOrientation.head(fromAttitude: q)
        assertEqual(head.act(SIMD3(0, 1, 0)), SIMD3(0, 1, 0))
        XCTAssertEqual(head.act(forward).y, 0, accuracy: 1e-4)
    }

    func testRecenterRemovesYawButKeepsPitch() {
        var o = HeadOrientation()
        let head = o.update(attitude: attitude(for: yaw(70) * pitch(-20)), dt: 0.016)
        assertEqual(head.act(forward), pitch(-20).act(forward))
    }

    func testRecenterWorksLookingStraightDown() {
        var o = HeadOrientation()
        _ = o.update(attitude: attitude(for: yaw(40) * pitch(-89.9)), dt: 0.016)
        o.smoothing = 0
        let head = o.update(attitude: attitude(for: yaw(40)), dt: 0.016)
        assertEqual(head.act(forward), forward)
    }

    func testSensitivityScalesTurnAcrossWraparound() {
        var o = HeadOrientation()
        o.smoothing = 0
        o.sensitivity = 0.5
        var head = o.update(attitude: attitude(for: yaw(0)), dt: 0.016)
        for degrees in stride(from: Float(10), through: 360, by: 10) {
            head = o.update(attitude: attitude(for: yaw(degrees)), dt: 0.016)
        }
        assertEqual(head.act(forward), yaw(180).act(forward))
    }

    func testPredictionRotatesInDeviceFrame() {
        let start = yaw(30)
        let q = HeadOrientation.predict(start, rate: SIMD3(2, 0, 0), latency: 0.1)
        let expected = start * simd_quatf(angle: 0.2, axis: SIMD3(1, 0, 0))
        assertEqual(q.act(forward), expected.act(forward))
    }
}

final class SupportTests: XCTestCase {
    func testDwellFiresOnceUntilReleased() {
        var d = DwellTrigger(duration: 1)
        XCTAssertFalse(d.update(active: true, dt: 0.6))
        XCTAssertTrue(d.update(active: true, dt: 0.6))
        XCTAssertFalse(d.update(active: true, dt: 5))
        XCTAssertFalse(d.update(active: false, dt: 0.1))
        XCTAssertTrue(d.update(active: true, dt: 1))
    }

    func testOldSettingsKeepCalibrationAndGainDefaults() {
        let s = VRSettings.decode(Data(#"{"ipdMM": 60, "lensSeparationMM": 900}"#.utf8))
        XCTAssertEqual(s.ipdMM, 60)
        XCTAssertEqual(s.lensSeparationMM, VRSettings.Limits.lensSeparation.upperBound)
        XCTAssertEqual(s.k1, VRSettings().k1)
        XCTAssertEqual(VRSettings.decode(Data("junk".utf8)), VRSettings())
    }

    @MainActor
    func testStorePersists() throws {
        let name = "SettingsTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        SettingsStore(defaults: defaults).settings.ipdMM = 58
        XCTAssertEqual(SettingsStore(defaults: defaults).settings.ipdMM, 58)
        defaults.removePersistentDomain(forName: name)
    }

    func testFrameStatsIgnorePauses() {
        var s = FrameStats()
        for _ in 0..<60 { s.recordFrame(interval: 1 / 60) }
        s.recordFrame(interval: 12)
        XCTAssertEqual(s.averageFPS, 60, accuracy: 0.01)
        XCTAssertEqual(s.lateFrames, 0)
        s.recordFrame(interval: 1 / 30)
        XCTAssertEqual(s.lateFrames, 1)
    }

    func testThermalPolicyReducesResolution() {
        XCTAssertEqual(ThermalPolicy.resolutionMultiplier(for: .nominal), 1)
        XCTAssertLessThan(ThermalPolicy.resolutionMultiplier(for: .critical),
                          ThermalPolicy.resolutionMultiplier(for: .serious))
    }
}

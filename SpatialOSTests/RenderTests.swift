import MetalKit
import simd
import XCTest
@testable import SpatialOS

/// Renders real frames on the GPU and inspects the pixels.
@MainActor
final class RenderTests: XCTestCase {
    private struct Frame {
        let width: Int, height: Int
        var bytes: [UInt8] // BGRA

        func luma(_ x: Int, _ y: Int) -> Int {
            let i = (y * width + x) * 4
            return Int(bytes[i]) + Int(bytes[i + 1]) + Int(bytes[i + 2])
        }
    }

    private let optics = StereoOptics(settings: VRSettings(), display: .iPhone14)

    private func render(_ head: simd_quatf, name: String, scene: SceneKind = .calibration,
                        canvas: Canvas = Canvas()) throws -> Frame {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "No Metal device on this machine")
        let texture = try StereoRenderer().snapshot(optics: optics, head: head, scene: scene, canvas: canvas)
        var frame = Frame(width: texture.width, height: texture.height,
                          bytes: [UInt8](repeating: 0, count: texture.width * texture.height * 4))
        texture.getBytes(&frame.bytes, bytesPerRow: texture.width * 4,
                         from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        try save(frame, name: name)
        return frame
    }

    /// CI passes SNAPSHOT_DIR so the frames can be downloaded and looked at.
    private func save(_ frame: Frame, name: String) throws {
        guard let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { return }
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        let provider = try XCTUnwrap(CGDataProvider(data: Data(frame.bytes) as CFData))
        let image = try XCTUnwrap(CGImage(
            width: frame.width, height: frame.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: frame.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent))
        let png = try XCTUnwrap(UIImage(cgImage: image).pngData())
        try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    private let ahead = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))

    func testBothEyesDrawAndDiffer() throws {
        let f = try render(ahead, name: "stereo-ahead")
        let half = f.width / 2
        var lit = [0, 0], different = 0, samples = 0
        for y in stride(from: 0, to: f.height, by: 6) {
            for x in stride(from: 0, to: half, by: 6) {
                let l = f.luma(x, y), r = f.luma(x + half, y)
                if l > 60 { lit[0] += 1 }
                if r > 60 { lit[1] += 1 }
                if abs(l - r) > 60 { different += 1 }
                samples += 1
            }
        }
        XCTAssertGreaterThan(lit[0], samples / 100, "left eye is nearly empty")
        XCTAssertGreaterThan(lit[1], samples / 100, "right eye is nearly empty")
        XCTAssertGreaterThan(different, samples / 200, "both eyes show the same image")
    }

    func testGazeDotLandsWhereTheOpticsPredict() throws {
        let f = try render(ahead, name: "stereo-gaze")
        for eye in Eye.allCases {
            // The dot sits 2 m ahead; each eye sees it shifted towards the nose.
            let perceived = -eye.side * optics.settings.ipdMM / 2000 / 2
            let c = optics.lensCenterPx(eye)
            let x = Int(c.x + perceived * optics.pixelsPerTangent) // distortion is negligible here
            XCTAssertGreaterThan(f.luma(x, Int(c.y)), 600, "\(eye)")
        }
    }

    func testMenuAndGamesDrawTextAndGeometry() throws {
        let world = VRWorld(records: RecordStore(defaults: try XCTUnwrap(UserDefaults(suiteName: "RenderTests"))))
        func differs(_ name: String) throws {
            // Compare with the photograph alone, so the test proves things are drawn on top of it.
            var bare = Canvas()
            bare.surroundings = world.draw(status: "").surroundings
            let empty = try render(ahead, name: "\(name)-room", scene: .home, canvas: bare)
            let f = try render(ahead, name: name, scene: .home, canvas: world.draw(status: "Hand tracking on"))
            let changed = stride(from: 0, to: f.bytes.count, by: 404).filter {
                abs(Int(f.bytes[$0]) - Int(empty.bytes[$0])) > 20
            }.count
            XCTAssertGreaterThan(changed, f.bytes.count / 404 / 200, name)
        }
        try differs("menu")
        world.press("game.0")
        try differs("basketball-setup")
        world.press("start")
        try differs("basketball-playing")
        world.press("quit")
        world.press("game.1")
        world.press("start")
        _ = world.update(InputFrame(), dt: 0.1)
        try differs("reflex-playing")
        for (index, name) in [(2, "tennis"), (3, "cricket"), (4, "boxing")] {
            world.press("quit")
            world.press("game.\(index)")
            world.press("start")
            for _ in 0..<100 { _ = world.update(InputFrame(), dt: 1 / 60) }
            try differs("\(name)-playing")
        }
    }

    func testEveryPhotographLoadsAndDiffers() throws {
        var seen: [[UInt8]] = []
        for place in Surroundings.allCases {
            var canvas = Canvas()
            canvas.surroundings = place
            let f = try render(ahead, name: "sky-\(place.rawValue)", scene: .home, canvas: canvas)
            var lit = 0
            for i in stride(from: 0, to: f.bytes.count, by: 404) where f.bytes[i] > 30 { lit += 1 }
            XCTAssertGreaterThan(lit, f.bytes.count / 404 / 20, "\(place) did not draw")
            XCTAssertFalse(seen.contains(f.bytes), "\(place) repeats another")
            seen.append(f.bytes)
        }
    }

    func testTurningChangesTheView() throws {
        let a = try render(ahead, name: "stereo-ahead")
        let b = try render(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0)), name: "stereo-turned-left")
        let changed = stride(from: 0, to: a.bytes.count, by: 404).filter {
            abs(Int(a.bytes[$0]) - Int(b.bytes[$0])) > 20
        }.count
        XCTAssertGreaterThan(changed, a.bytes.count / 404 / 100)
    }
}

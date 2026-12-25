import simd
import XCTest
@testable import SpatialOS

final class GestureTests: XCTestCase {
    /// Right hand held upright; `fingers` lists which of index...little are straight.
    private func pose(_ fingers: [Bool], pinch: Bool = false, at o: SIMD2<Float> = .zero) -> HandPose {
        var p: [HandPose.Joint: SIMD2<Float>] = [.wrist: o, .middleMCP: o + SIMD2(0, 0.2)]
        let joints: [(HandPose.Joint, HandPose.Joint)] = [
            (.indexPIP, .indexTip), (.middlePIP, .middleTip), (.ringPIP, .ringTip), (.littlePIP, .littleTip)]
        for (i, j) in joints.enumerated() {
            let x = Float(i) * 0.05 - 0.08
            p[j.0] = o + SIMD2(x, 0.3)
            p[j.1] = o + SIMD2(x, fingers[i] ? 0.42 : 0.18)
        }
        p[.thumbTip] = pinch ? p[.indexTip]! + SIMD2(0.01, 0) : o + SIMD2(-0.2, 0.1)
        return HandPose(points: p, confidence: 0.9, isRight: true)
    }

    func testShapes() {
        XCTAssertEqual(pose([true, true, true, true]).shape, .openPalm)
        XCTAssertEqual(pose([false, false, false, false]).shape, .fist)
        XCTAssertEqual(pose([true, false, false, false]).shape, .point)
        XCTAssertEqual(pose([true, true, false, false]).shape, .twoFingers)
    }

    func testPinchNeedsTwoFramesAndReleasesOnce() {
        var r = GestureRecognizer()
        let open = pose([true, false, false, false]), closed = pose([true, false, false, false], pinch: true)
        _ = r.update(open, isNew: true, time: 0)
        XCTAssertFalse(r.update(closed, isNew: true, time: 0.03).pinchBegan)
        XCTAssertTrue(r.update(closed, isNew: true, time: 0.06).pinchBegan)
        XCTAssertFalse(r.update(closed, isNew: false, time: 0.07).pinchBegan)
        _ = r.update(open, isNew: true, time: 0.1)
        XCTAssertTrue(r.update(open, isNew: true, time: 0.13).pinchEnded)
    }

    func testLosingTheHandIsNotARelease() {
        var r = GestureRecognizer()
        let closed = pose([true, false, false, false], pinch: true)
        _ = r.update(closed, isNew: true, time: 0)
        _ = r.update(closed, isNew: true, time: 0.03)
        let lost = r.update(nil, isNew: true, time: 1)
        XCTAssertFalse(lost.isTracked)
        XCTAssertFalse(lost.pinchEnded)
    }

    func testHeldPalmFiresOnceAndSwipeIsDetected() {
        var r = GestureRecognizer()
        var palms = 0
        for i in 0..<60 {
            if r.update(pose([true, true, true, true]), isNew: true, time: Double(i) / 30).palmHeld { palms += 1 }
        }
        XCTAssertEqual(palms, 1)
        var swipes: [SwipeDirection] = []
        for i in 0..<8 {
            let p = pose([true, true, true, true], at: SIMD2(Float(i) * 0.1, 0))
            if let s = r.update(p, isNew: true, time: 2 + Double(i) / 30).swipe { swipes.append(s) }
        }
        XCTAssertEqual(swipes, [.right])
    }
}

final class InputTests: XCTestCase {
    private let ahead = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))

    func testGazeIsTheFallbackAndHandTakesOver() {
        var router = InputRouter()
        var hand = HandState()
        XCTAssertEqual(router.merge(head: ahead, hand: hand, controller: nil).source, .gaze)
        hand.isTracked = true
        hand.aim = SIMD2(1, 0)
        let frame = router.merge(head: ahead, hand: hand, controller: nil)
        XCTAssertEqual(frame.source, .hand)
        XCTAssertGreaterThan(frame.pointer.x, 0.7)
    }

    func testControllerPressAndReleaseAreEdges() {
        var router = InputRouter()
        let down = InputRouter.Controller(primary: true), up = InputRouter.Controller()
        XCTAssertTrue(router.merge(head: ahead, hand: HandState(), controller: down).primaryBegan)
        XCTAssertFalse(router.merge(head: ahead, hand: HandState(), controller: down).primaryBegan)
        XCTAssertTrue(router.merge(head: ahead, hand: HandState(), controller: up).primaryEnded)
    }
}

private func input(towards point: SIMD3<Float>, source: InputFrame.Source = .hand, press: Bool = false) -> InputFrame {
    var f = InputFrame()
    f.source = source
    f.pointer = simd_normalize(point - InputFrame.eye)
    f.gaze = f.pointer
    f.primaryBegan = press
    f.primaryHeld = press
    return f
}

final class BasketballTests: XCTestCase {
    private func play(_ game: BasketballGame) {
        var seconds: Float = 0
        while game.ball != nil, seconds < 6 {
            _ = game.update(InputFrame(), dt: 1 / 60)
            seconds += 1 / 60
        }
    }

    func testPerfectShotScoresWithoutAssistAtBothDistances() {
        for index in [0, 1] {
            let game = BasketballGame()
            game.reset(mode: game.modes[index], difficulty: .hard)
            game.shoot(yaw: 0, power: 0.5)
            play(game)
            XCTAssertEqual(game.hits, 1, game.modes[index].title)
            XCTAssertEqual(game.score, index == 0 ? 2 : 3)
        }
    }

    func testBadShotsMiss() {
        let game = BasketballGame()
        game.reset(mode: game.modes[0], difficulty: .hard)
        for (yaw, power) in [(Float(0), Float(0)), (0.3, 0.5), (0, 1)] {
            game.shoot(yaw: yaw, power: power)
            play(game)
        }
        XCTAssertEqual(game.attempts, 3)
        XCTAssertEqual(game.hits, 0)
    }

    func testAttemptLimitCompletesTheGame() {
        let game = BasketballGame()
        game.reset(mode: game.modes[0], difficulty: .normal)
        for _ in 0..<12 {
            game.shoot(yaw: 0, power: 0.5)
            play(game)
        }
        XCTAssertEqual(game.attempts, 10)
        XCTAssertTrue(game.isComplete)
    }

    func testPinchAndReleaseThrows() {
        let game = BasketballGame()
        game.reset(mode: game.modes[3], difficulty: .normal)
        _ = game.update(input(towards: game.hoop, press: true), dt: 0.4)
        var release = input(towards: game.hoop)
        release.primaryEnded = true
        XCTAssertEqual(game.update(release, dt: 0.016), [.throwBall])
        XCTAssertNotNil(game.ball)
    }
}

final class SportTests: XCTestCase {
    /// Plays for up to `seconds`, pointing wherever `aim` says.
    private func play(_ game: GameModule, seconds: Int, source: InputFrame.Source = .gaze,
                      aim: () -> SIMD3<Float>) {
        for _ in 0..<(seconds * 60) where !game.isComplete {
            _ = game.update(input(towards: aim(), source: source), dt: 1 / 60)
        }
    }

    func testTennisOpponentWinsIfYouNeverSwing() {
        let game = TennisGame()
        game.reset(mode: game.modes[0], difficulty: .normal)
        play(game, seconds: 60) { SIMD3(5, 1.6, -1) }
        XCTAssertTrue(game.isComplete)
        XCTAssertEqual(game.cpuScore, TennisGame.pointsToWin)
        XCTAssertEqual(game.score, 0)
    }

    func testTennisRalliesWhenTheRacketFollowsTheBall() {
        let game = TennisGame()
        game.reset(mode: game.modes[1], difficulty: .easy)
        play(game, seconds: 30) { game.ball?.position ?? SIMD3(0, 1, -1.2) }
        XCTAssertGreaterThan(game.hits, 3)
    }

    func testCricketOverEndsAndTimedShotsScore() {
        let game = CricketGame()
        game.reset(mode: game.modes[0], difficulty: .normal)
        play(game, seconds: 40) { SIMD3(5, 1.6, -1) }
        XCTAssertTrue(game.isComplete)
        XCTAssertEqual(game.score, 0)
        game.reset(mode: game.modes[2], difficulty: .easy)
        play(game, seconds: 40) {
            guard let ball = game.ball, !ball.struck else { return SIMD3(0, 1, -0.8) }
            return ball.position
        }
        XCTAssertGreaterThan(game.hits, 3)
        XCTAssertGreaterThan(game.score + game.wickets, 0)
    }

    func testBoxingPunchesLandAndUnguardedAttacksHurt() {
        let game = BoxingGame()
        game.reset(mode: game.modes[0], difficulty: .normal)
        play(game, seconds: 8) { BoxingGame.pads[game.pad] }
        XCTAssertGreaterThan(game.hits, 3)
        XCTAssertLessThan(game.opponentHealth, 100)
        XCTAssertLessThan(game.health, 100)
    }

    func testBoxingGuardBlocks() {
        let game = BoxingGame()
        game.reset(mode: game.modes[0], difficulty: .hard)
        var guarded = InputFrame()
        guarded.source = .hand
        guarded.handShape = .openPalm
        for _ in 0..<1200 { _ = game.update(guarded, dt: 1 / 60) }
        XCTAssertEqual(game.health, 100)
    }
}

final class WorldTests: XCTestCase {
    private var defaults: UserDefaults!
    private var world: VRWorld!

    override func setUp() {
        defaults = UserDefaults(suiteName: "WorldTests")
        defaults.removePersistentDomain(forName: "WorldTests")
        world = VRWorld(records: RecordStore(defaults: defaults))
    }

    private func button(_ id: String) throws -> VRWorld.Button {
        try XCTUnwrap(world.buttons().first { $0.id == id }, id)
    }

    private func pinch(_ id: String) throws {
        _ = world.update(input(towards: try button(id).center, press: true), dt: 0.016)
    }

    private func look(_ point: SIMD3<Float>, seconds: Float) {
        for _ in 0..<Int(seconds * 60) { _ = world.update(input(towards: point, source: .gaze), dt: 1 / 60) }
    }

    func testEveryButtonCanBePointedAtWithoutOverlap() {
        world.press("game.0")
        let buttons = world.buttons()
        for b in buttons {
            let hits = buttons.filter { other in
                guard let p = rayHit(simd_normalize(b.center - InputFrame.eye), center: other.center) else { return false }
                return abs(p.x) <= other.size.x / 2 && abs(p.y) <= other.size.y / 2
            }
            XCTAssertEqual(hits.map(\.id), [b.id])
        }
    }

    func testHomeOffersEveryGameWithoutOverlap() {
        let buttons = world.buttons()
        XCTAssertEqual(buttons.filter { $0.id.hasPrefix("game.") }.count, world.games.count)
        for b in buttons {
            let hits = buttons.filter { other in
                guard let p = rayHit(simd_normalize(b.center - InputFrame.eye), center: other.center) else { return false }
                return abs(p.x) <= other.size.x / 2 && abs(p.y) <= other.size.y / 2
            }
            XCTAssertEqual(hits.map(\.id), [b.id])
        }
    }

    func testFullRoundSavesABestScore() throws {
        try pinch("game.1")
        try pinch("mode.1")
        try pinch("start")
        XCTAssertEqual(world.screen, .playing)
        let game = try XCTUnwrap(world.game as? ReflexGame)
        var frames = 0
        while world.screen == .playing, frames < 4000 {
            let target = game.targets.first?.center ?? SIMD3(0, 1.6, -3)
            _ = world.update(input(towards: target, press: frames % 20 == 10), dt: 1 / 60)
            frames += 1
        }
        XCTAssertEqual(world.screen, .results)
        XCTAssertGreaterThan(game.score, 0)
        XCTAssertTrue(world.newBest)
    }

    func testDwellPressesOnceAndNotTheButtonThatAppearsNext() throws {
        let card = try button("game.0").center
        look(card, seconds: 1)
        XCTAssertEqual(world.screen, .home)
        look(card, seconds: 0.5)
        XCTAssertEqual(world.screen, .setup)
        look(card, seconds: 3)
        XCTAssertEqual(world.screen, .setup)
    }

    func testPauseStopsTheClockAndResumes() {
        world.press("game.1")
        world.press("start")
        var pause = InputFrame()
        pause.pause = true
        _ = world.update(pause, dt: 0.016)
        XCTAssertEqual(world.screen, .paused)
        let time = world.elapsed
        _ = world.update(InputFrame(), dt: 1)
        XCTAssertEqual(world.elapsed, time)
        _ = world.update(pause, dt: 0.016)
        XCTAssertEqual(world.screen, .playing)
    }
}

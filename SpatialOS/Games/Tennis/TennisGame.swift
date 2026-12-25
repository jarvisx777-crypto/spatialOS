import simd

/// Compact-court tennis. Point to place the racket, swing or pinch as the ball arrives.
final class TennisGame: GameModule {
    let title = "Tennis"
    let section = GameSection.sports
    let tutorial = [
        "Point to move your racket onto the ball.",
        "Swing or pinch as it arrives. Look where you want it to go.",
        "Gaze only: keep the racket on the ball.",
    ]
    let modes = [GameMode(title: "Match to 7"), GameMode(title: "Practice")]

    static let pointsToWin = 7
    private static let netZ: Float = -5
    private static let netHeight: Float = 0.91
    private static let contactZ: Float = -1.2

    struct Ball {
        var position: SIMD3<Float>
        var velocity: SIMD3<Float>
        var fromPlayer = false
        var bounces = 0
    }

    private(set) var score = 0
    private(set) var cpuScore = 0
    private(set) var attempts = 0
    private(set) var hits = 0
    private(set) var ball: Ball?
    private var practice = false
    private var cpuX: Float = 0
    private var cpuSpeed: Float = 2.6
    private var reach: Float = 0.4
    private var wait: Float = 1
    private var swing = SwingDetector()
    private var racket = SIMD3<Float>(0.35, 1, -1.2)

    var status: String? { practice ? "Returns \(hits)" : "You \(score)  CPU \(cpuScore)" }
    var isComplete: Bool { !practice && max(score, cpuScore) >= Self.pointsToWin }

    func reset(mode: GameMode, difficulty: Difficulty) {
        practice = mode.title == "Practice"
        score = 0
        cpuScore = 0
        attempts = 0
        hits = 0
        ball = nil
        cpuX = 0
        wait = 1
        cpuSpeed = difficulty == .easy ? 1.6 : difficulty == .normal ? 2.6 : 4
        reach = difficulty == .easy ? 0.55 : difficulty == .normal ? 0.42 : 0.3
        swing = SwingDetector()
    }

    private func serve() {
        let start = SIMD3<Float>(cpuX, 1.2, -10)
        let bounce = SIMD3<Float>(.random(in: -0.8...0.8), 0.05, -3.2)
        ball = Ball(position: start, velocity: Ballistics.velocity(from: start, to: bounce, seconds: 0.95))
        attempts += 1
    }

    private func point(toPlayer: Bool, events: inout [GameEvent]) {
        if !practice {
            if toPlayer { score += 1 } else { cpuScore += 1 }
        }
        events.append(toPlayer ? .score : .miss)
        ball = nil
        wait = 1.2
    }

    func update(_ input: InputFrame, dt: Float) -> [GameEvent] {
        var events: [GameEvent] = []
        let swinging = swing.update(input, dt: dt)
        if let p = Ballistics.point(input.pointer, atDepth: ball.map { min($0.position.z, -0.5) } ?? Self.contactZ) {
            racket = SIMD3(p.x.clamped(to: -2...2), p.y.clamped(to: 0.2...2.6), p.z)
        }
        guard var b = ball else {
            wait -= dt
            if wait <= 0, !isComplete { serve() }
            return events
        }

        var remaining = min(dt, 0.1)
        while remaining > 0 {
            let h = min(remaining, 1 / 240)
            remaining -= h
            let before = b.position
            b.velocity += Ballistics.gravity * h
            b.position += b.velocity * h

            if (before.z - Self.netZ) * (b.position.z - Self.netZ) <= 0, b.position.y < Self.netHeight {
                return finishRally(toPlayer: !b.fromPlayer, events: events)
            }
            if b.position.y < 0.05, b.velocity.y < 0 {
                b.position.y = 0.05
                b.velocity.y *= -0.85
                b.bounces += 1
                events.append(.bounce)
            }

            // The player's racket.
            let inRange = !b.fromPlayer && b.position.z > -2.2 && b.position.z < -0.3
            let near = simd_distance(SIMD2(racket.x, racket.y), SIMD2(b.position.x, b.position.y)) < reach
            let automatic = input.source == .gaze && b.position.z > Self.contactZ - 0.2
            if inRange, near, swinging || automatic {
                swing.consume()
                hits += 1
                let quality = max(1 - abs(b.position.z - Self.contactZ) / 1.1, 0)
                let wild = Float.random(in: -1...1) * (1 - quality)
                let aim = (input.gaze.x * 6).clamped(to: -3...3) + wild
                let seconds: Float = quality < 0.1 ? 0.55 : 1.2 - 0.3 * quality // badly timed: into the net
                b.velocity = Ballistics.velocity(from: b.position, to: SIMD3(aim, 0.05, -8), seconds: seconds)
                b.fromPlayer = true
                b.bounces = 0
                events.append(.throwBall)
            }

            // The opponent's racket.
            if b.fromPlayer, b.position.z < -9, abs(b.position.x - cpuX) < 0.9 || practice, b.position.y < 2.6 {
                cpuX = b.position.x.clamped(to: -3...3)
                let target = SIMD3<Float>(.random(in: -0.9...0.9), 0.05, -3.2)
                b.velocity = Ballistics.velocity(from: b.position, to: target, seconds: 0.95)
                b.fromPlayer = false
                b.bounces = 0
                events.append(.throwBall)
            }
            if b.position.z > 0.5 { return finishRally(toPlayer: false, events: events) }
            if b.position.z < -11 || b.bounces >= 2 { return finishRally(toPlayer: b.fromPlayer, events: events) }
        }
        if b.fromPlayer {
            cpuX += (b.position.x - cpuX).clamped(to: -cpuSpeed * dt...cpuSpeed * dt)
        }
        ball = b
        return events
    }

    private func finishRally(toPlayer: Bool, events: [GameEvent]) -> [GameEvent] {
        var events = events
        point(toPlayer: toPlayer, events: &events)
        return events
    }

    func draw(into canvas: inout Canvas) {
        let line = SIMD3<Float>(0.55, 0.65, 0.85)
        canvas.mesh.box(center: SIMD3(0, 0.004, -5), size: SIMD3(7, 0.004, 11), color: SIMD3(0.012, 0.05, 0.12))
        for x: Float in [-3.5, 0, 3.5] {
            canvas.mesh.box(center: SIMD3(x, 0.009, -5), size: SIMD3(0.05, 0.004, 11), color: line, emissive: 0.6)
        }
        for z: Float in [0.5, -2.5, -7.5, -10.5] {
            canvas.mesh.box(center: SIMD3(0, 0.009, z), size: SIMD3(7, 0.004, 0.05), color: line, emissive: 0.6)
        }
        canvas.mesh.box(center: SIMD3(0, Self.netHeight, Self.netZ), size: SIMD3(7.4, 0.06, 0.03), color: line, emissive: 0.8)
        for i in -18...18 {
            canvas.mesh.box(center: SIMD3(Float(i) * 0.2, Self.netHeight / 2, Self.netZ),
                            size: SIMD3(0.008, Self.netHeight, 0.008), color: line * 0.5)
        }
        // Opponent: a simple original figure.
        let cpu = SIMD3<Float>(cpuX, 0, -10)
        canvas.mesh.box(center: cpu + SIMD3(0, 0.9, 0), size: SIMD3(0.45, 0.8, 0.25), color: SIMD3(0.3, 0.1, 0.8))
        canvas.mesh.sphere(center: cpu + SIMD3(0, 1.5, 0), radius: 0.17, color: SIMD3(0.6, 0.65, 0.75))
        for x: Float in [-0.12, 0.12] {
            canvas.mesh.box(center: cpu + SIMD3(x, 0.25, 0), size: SIMD3(0.14, 0.5, 0.16), color: SIMD3(0.1, 0.12, 0.2))
        }
        canvas.mesh.ring(center: racket, inner: reach * 0.55, outer: reach * 0.62, u: SIMD3(1, 0, 0),
                         v: SIMD3(0, 1, 0), segments: 28, color: SIMD3(0.3, 0.65, 1), material: .lit)
        canvas.mesh.box(center: racket + SIMD3(0, -reach * 0.95, 0), size: SIMD3(0.04, reach * 0.65, 0.04),
                        color: SIMD3(0.1, 0.12, 0.2))
        if let ball {
            canvas.mesh.sphere(center: ball.position, radius: 0.07, color: SIMD3(0.65, 0.9, 0.05))
            canvas.mesh.ring(center: SIMD3(ball.position.x, 0.015, ball.position.z), inner: 0.05, outer: 0.08,
                             u: SIMD3(1, 0, 0), v: SIMD3(0, 0, -1), segments: 16, color: line, material: .lit)
        }
    }
}

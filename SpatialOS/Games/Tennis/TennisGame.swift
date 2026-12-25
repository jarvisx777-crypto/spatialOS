import simd

/// Compact-court tennis. Point to place the racket, swing or pinch as the ball arrives.
final class TennisGame: GameModule {
    let title = "Tennis"
    let section = GameSection.sports
    let surroundings = Surroundings.tennis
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
        let line = SIMD3<Float>(0.75, 0.78, 0.8), post = SIMD3<Float>(0.03, 0.035, 0.05)
        canvas.mesh.floor(x: -5.5...5.5, z: -12.5...2.5, y: 0.004, tint: SIMD3(0.018, 0.11, 0.06), material: .court)
        canvas.mesh.floor(x: -3.5...3.5, z: -10.5...0.5, y: 0.007, tint: SIMD3(0.02, 0.085, 0.24), material: .court)
        for x: Float in [-3.5, -2.7, 2.7, 3.5] {
            canvas.mesh.floor(x: (x - 0.025)...(x + 0.025), z: -10.5...0.5, y: 0.011, tint: line, material: .court)
        }
        for z: Float in [0.5, -2.5, -7.5, -10.5] {
            canvas.mesh.floor(x: -3.5...3.5, z: (z - 0.025)...(z + 0.025), y: 0.012, tint: line, material: .court)
        }
        // Net: posts, white tape and a mesh of fine cord.
        let top = Self.netHeight, z = Self.netZ
        for x: Float in [-3.7, 3.7] {
            canvas.mesh.capsule(SIMD3(x, 0, z), SIMD3(x, top + 0.07, z), 0.04, 0.04, color: post, material: .metal)
        }
        canvas.mesh.tube(SIMD3(-3.7, top, z), SIMD3(3.7, top, z), 0.028, 0.028, color: line, flatten: 0.5)
        for i in -30...30 {
            let x = Float(i) * 0.12
            canvas.mesh.tube(SIMD3(x, 0.05, z), SIMD3(x, top, z), 0.0025, 0.0025, color: post, segments: 3)
        }
        for i in 1...7 {
            let y = Float(i) * 0.115
            canvas.mesh.tube(SIMD3(-3.7, y, z), SIMD3(3.7, y, z), 0.0025, 0.0025, color: post, segments: 3)
        }

        // Opponent holds a racket and reaches for the ball as it comes.
        let base = SIMD3<Float>(cpuX, 0, -10)
        var hand = base + SIMD3(0.45, 1.05, 0.3)
        if let ball, ball.fromPlayer, ball.position.z < -7.5 {
            hand = base + SIMD3(0.55, ball.position.y.clamped(to: 0.6...1.8), 0.35)
        }
        canvas.mesh.person(at: base, shirt: SIMD3(0.65, 0.04, 0.05), shorts: SIMD3(0.02, 0.025, 0.05),
                           rightHand: hand)
        canvas.mesh.racket(center: hand + SIMD3(0, 0.42, 0), frame: SIMD3(0.7, 0.7, 0.75))
        canvas.shadow(cpuX, -10, radius: 0.55)

        canvas.mesh.racket(center: racket, frame: SIMD3(0.02, 0.18, 0.75))
        if let ball {
            let spin = simd_quatf(angle: ball.position.z * 4, axis: SIMD3(1, 0, 0))
            canvas.mesh.sphere(center: ball.position, radius: 0.07, color: SIMD3(1, 1, 1),
                               material: .tennisBall, spin: spin)
            canvas.shadow(ball.position.x, ball.position.z, radius: 0.13,
                          strength: max(0.7 - ball.position.y * 0.25, 0.2))
        }
    }
}

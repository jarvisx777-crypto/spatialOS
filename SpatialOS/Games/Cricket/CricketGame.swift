import simd

/// Batting. Point to place the bat, swing as the ball arrives, look where you want to hit it.
final class CricketGame: GameModule {
    let title = "Cricket Batting"
    let section = GameSection.sports
    let surroundings = Surroundings.cricket
    let attemptName = "Ball"
    let tutorial = [
        "Point to put your bat in the ball's path, then swing or pinch.",
        "Look left or right to choose the shot, up to loft it. Gaze only: high balls loft.",
        "Gaze only: keep the bat on the ball.",
    ]
    let modes = [
        GameMode(title: "One over", attempts: 6),
        GameMode(title: "Three overs", attempts: 18),
        GameMode(title: "Nets"),
    ]

    static let wicketLimit = 3
    private static let contactZ: Float = -0.8
    private static let fielders: [Float] = [-1.2, -0.6, 0, 0.6, 1.2]

    struct Ball {
        var position: SIMD3<Float>
        var velocity: SIMD3<Float>
        var struck = false
        var age: Float = 0
    }

    private(set) var score = 0
    private(set) var attempts = 0
    private(set) var hits = 0
    private(set) var wickets = 0
    private(set) var ball: Ball?
    private(set) var lastResult = ""
    private var mode = GameMode(title: "Nets")
    private var flight: Float = 0.65
    private var reach: Float = 0.4
    private var wait: Float = 1.5
    private var swing = SwingDetector()
    private var bat = SIMD3<Float>(0.3, 0.8, -0.8)

    var status: String? { "Wickets \(wickets)    \(lastResult)" }
    private var out: Bool { mode.attempts != nil && wickets >= Self.wicketLimit }
    var isComplete: Bool { ball == nil && (out || mode.attempts.map { attempts >= $0 } == true) }

    func reset(mode: GameMode, difficulty: Difficulty) {
        self.mode = mode
        score = 0
        attempts = 0
        hits = 0
        wickets = 0
        ball = nil
        lastResult = ""
        wait = 1.5
        swing = SwingDetector()
        flight = difficulty == .easy ? 0.85 : difficulty == .normal ? 0.68 : 0.54
        reach = difficulty == .easy ? 0.55 : difficulty == .normal ? 0.42 : 0.3
    }

    private func bowl() {
        let line = Float.random(in: -0.25...0.25)
        let start = SIMD3<Float>(line, 2.1, -11)
        let pitch = SIMD3<Float>(line, 0.05, .random(in: -4.2 ... -3))
        ball = Ball(position: start, velocity: Ballistics.velocity(from: start, to: pitch, seconds: flight))
        attempts += 1
    }

    func update(_ input: InputFrame, dt: Float) -> [GameEvent] {
        var events: [GameEvent] = []
        let swinging = swing.update(input, dt: dt)
        if let p = Ballistics.point(input.pointer, atDepth: Self.contactZ) {
            bat = SIMD3(p.x.clamped(to: -1.2...1.2), p.y.clamped(to: 0.15...1.8), p.z)
        }
        guard var b = ball else {
            wait -= dt
            if wait <= 0, !isComplete, !out { bowl() }
            return events
        }

        var remaining = min(dt, 0.1)
        while remaining > 0 {
            let h = min(remaining, 1 / 240)
            remaining -= h
            b.velocity += Ballistics.gravity * h
            b.position += b.velocity * h
            b.age += h
            if b.position.y < 0.05, b.velocity.y < 0 {
                b.position.y = 0.05
                b.velocity.y *= -0.62
                events.append(.bounce)
            }
            guard !b.struck else { continue }

            // Where the bat sits along the pointing ray at the ball's depth.
            let at = Ballistics.point(input.pointer, atDepth: min(b.position.z, -0.3)) ?? bat
            let gap = simd_distance(SIMD2(at.x, at.y), SIMD2(b.position.x, b.position.y))
            let automatic = input.source == .gaze && b.position.z > Self.contactZ - 0.15
            if b.position.z > -1.8, b.position.z < -0.1, gap < reach, swinging || automatic {
                swing.consume()
                strike(&b, source: input.source, gaze: input.gaze, gap: gap, events: &events)
            } else if b.position.z > 0.3 {
                if abs(b.position.x) < 0.16, b.position.y < 0.78 {
                    wickets += 1
                    lastResult = "Bowled"
                    events.append(.miss)
                } else {
                    lastResult = "No run"
                }
                return endBall(events)
            }
        }
        if b.struck, b.age > 2.2 { return endBall(events) }
        ball = b
        return events
    }

    private func endBall(_ events: [GameEvent]) -> [GameEvent] {
        ball = nil
        wait = 1.3
        return events
    }

    private func strike(_ b: inout Ball, source: InputFrame.Source, gaze: SIMD3<Float>, gap: Float,
                        events: inout [GameEvent]) {
        let angle = atan2(gaze.x, -gaze.z).clamped(to: -1.4...1.4)
        // With hands, the gaze is free to pick the shot height. Gaze-only has to look at the ball, so
        // the shot follows the ball's height instead: high balls are lofted, a yorker is blocked.
        let defensive: Bool
        let lofted: Bool
        if source == .gaze {
            defensive = b.position.y < 0.32
            lofted = b.position.y > 1.15
        } else {
            defensive = gaze.y < -0.4
            lofted = gaze.y > -0.12
        }
        let timing = max(1 - abs(b.position.z - Self.contactZ) / 1.1, 0)
        let quality = timing * (1 - gap / reach * 0.4)
        let fielder = Self.fielders.contains { abs($0 - angle) < 0.14 }
        let shot = defensive ? "Defence" : angle < -0.5 ? (lofted ? "Pull" : "Sweep")
            : angle > 0.5 ? "Cut" : "Drive"
        hits += 1
        var runs = quality > 0.65 ? 4 : quality > 0.4 ? 2 : 1
        if lofted, quality > 0.75 { runs = 6 }
        if shot == "Defence" { runs = 0 }

        if lofted, fielder, quality <= 0.75 {
            wickets += 1
            lastResult = "\(shot): caught"
            events.append(.miss)
        } else {
            if fielder, !lofted { runs = min(runs, 1) }
            score += runs
            lastResult = "\(shot): \(runs)"
            events.append(runs >= 4 ? .score : .throwBall)
        }
        let speed = shot == "Defence" ? 3 : 7 + 11 * quality
        b.velocity = SIMD3(sin(angle) * speed, lofted ? 7 : 1.5, -cos(angle) * speed)
        b.struck = true
        b.age = 0
    }

    private static let fieldingSpots: [SIMD3<Float>] = fielders.map { a in
        SIMD3<Float>(sin(a) * 9, 0, -cos(a) * 9 - 4)
    }

    /// Fielders stand still, so their models are built once.
    private lazy var fieldingSide: SceneMesh = {
        var mesh = SceneMesh()
        let kit = SIMD3<Float>(0.72, 0.73, 0.7)
        for p in Self.fieldingSpots { mesh.person(at: p, shirt: kit, shorts: kit) }
        return mesh
    }()

    func draw(into canvas: inout Canvas) {
        let white = SIMD3<Float>(0.75, 0.75, 0.72), wood = SIMD3<Float>(0.6, 0.38, 0.15)
        canvas.mesh.floor(x: -1.3...1.3, z: -12...1, y: 0.006, tint: SIMD3(0.5, 0.33, 0.17), material: .clay)
        for z: Float in [-0.3, -9.8] {
            canvas.mesh.floor(x: -1.3...1.3, z: (z - 0.025)...(z + 0.025), y: 0.01, tint: white, material: .court)
        }
        for z: Float in [0.3, -11.2] {
            for x: Float in [-0.11, 0, 0.11] {
                canvas.mesh.tube(SIMD3(x, 0, z), SIMD3(x, 0.71, z), 0.018, 0.018, color: wood, material: .glossy)
                canvas.mesh.sphere(center: SIMD3(x, 0.71, z), radius: 0.018, color: wood, rows: 6, columns: 10)
            }
            canvas.mesh.capsule(SIMD3(-0.115, 0.73, z), SIMD3(0.115, 0.73, z), 0.012, 0.012,
                                color: wood, material: .glossy)
            canvas.shadow(0, z, radius: 0.22, strength: 0.4)
        }
        // The bowler runs in while waiting, then the arm comes over.
        let running = ball == nil && wait > 0 && wait < 1.5 && !isComplete
        let bowlerZ: Float = running ? -11.6 - wait * 1.6 : -11.6
        let base = SIMD3<Float>(0.55, 0, bowlerZ)
        let released = ball.map { !$0.struck && $0.age < 0.25 } ?? false
        let swingUp = running && wait < 0.35 || released
        let arm = base + (swingUp ? SIMD3<Float>(0.2, 2.05, 0.1) : SIMD3<Float>(0.32, 0.95, 0.05))
        let kit = SIMD3<Float>(0.72, 0.73, 0.7)
        canvas.mesh.person(at: base, shirt: SIMD3(0.015, 0.09, 0.42), shorts: SIMD3(0.012, 0.06, 0.3), rightHand: arm)
        canvas.shadow(base.x, base.z, radius: 0.5)
        canvas.mesh.append(fieldingSide)
        for p in Self.fieldingSpots { canvas.shadow(p.x, p.z, radius: 0.5) }
        canvas.mesh.bat(center: bat + SIMD3(0, -0.05, 0))
        if let ball {
            let spin = simd_quatf(angle: ball.age * 18, axis: SIMD3(1, 0, 0))
            canvas.mesh.sphere(center: ball.position, radius: 0.055, color: SIMD3(1, 1, 1),
                               material: .cricketBall, spin: spin)
            canvas.shadow(ball.position.x, ball.position.z, radius: 0.11,
                          strength: max(0.7 - ball.position.y * 0.25, 0.2))
        }
    }
}

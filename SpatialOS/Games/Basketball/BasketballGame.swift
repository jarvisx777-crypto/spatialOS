import simd

/// Hold to charge, release to shoot towards where you point. Without hands or a controller,
/// holding your head still releases the shot.
final class BasketballGame: GameModule {
    let title = "Basketball"
    let section = GameSection.sports
    let tutorial = [
        "Point at the hoop. Pinch and hold to charge,",
        "then let go while the marker is in the green.",
        "Gaze only: hold still and the shot releases itself.",
    ]
    let modes = [
        GameMode(title: "Free throws", attempts: 10),
        GameMode(title: "Three pointers", attempts: 10),
        GameMode(title: "Time attack", duration: 60),
        GameMode(title: "Practice"),
    ]

    static let rimRadius: Float = 0.23
    static let ballRadius: Float = 0.12
    static let rimHeight: Float = 3.05
    private static let tube: Float = 0.014
    private static let release = SIMD3<Float>(0, 1.75, -0.3)
    private static let elevation: Float = 55 * .pi / 180
    private static let gravity = SIMD3<Float>(0, -9.81, 0)

    private(set) var score = 0
    private(set) var attempts = 0
    private(set) var hits = 0

    struct Ball {
        var position: SIMD3<Float>
        var velocity: SIMD3<Float>
        var age: Float = 0
        var floorHits = 0
        var scored = false
    }
    private(set) var ball: Ball?
    /// Seconds spent charging, or `nil` when not charging.
    private var charge: Float?
    private var still: Float = 0
    private var lastPointer = SIMD3<Float>(0, 0, -1)
    private var mode = GameMode(title: "Practice")
    private var assist: Float = 0

    var distance: Float { mode.title == "Three pointers" ? 6.75 : 4.3 }
    var hoop: SIMD3<Float> { SIMD3(0, Self.rimHeight, -distance) }
    private var points: Int { mode.title == "Three pointers" ? 3 : 2 }
    var isComplete: Bool { ball == nil && mode.attempts.map { attempts >= $0 } == true }

    /// Speed that scores cleanly. It aims a little past the middle so the ball clears the front rim.
    var idealSpeed: Float {
        let x = distance + Self.release.z + 0.08, dy = Self.rimHeight - Self.release.y
        let c = cos(Self.elevation)
        return (9.81 * x * x / (2 * c * c * (x * tan(Self.elevation) - dy))).squareRoot()
    }

    /// Sweeps 0 to 1 and back. 0.5 is a perfect release.
    static func power(after seconds: Float) -> Float {
        let phase = (seconds / 1.6).truncatingRemainder(dividingBy: 1)
        return phase < 0.5 ? phase * 2 : 2 - phase * 2
    }

    func reset(mode: GameMode, difficulty: Difficulty) {
        self.mode = mode
        assist = difficulty == .easy ? 0.6 : difficulty == .normal ? 0.3 : 0
        score = 0
        attempts = 0
        hits = 0
        ball = nil
        charge = nil
        still = 0
    }

    func shoot(yaw: Float, power: Float) {
        guard ball == nil, !(mode.attempts.map { attempts >= $0 } ?? false) else { return }
        // The hoop is straight ahead, so assistance pulls yaw to zero and power to ideal.
        let aimed = yaw * (1 - assist)
        var speed = idealSpeed * (0.85 + 0.3 * power)
        speed += (idealSpeed - speed) * assist
        let flat = cos(Self.elevation)
        let direction = SIMD3(sin(aimed) * flat, sin(Self.elevation), -cos(aimed) * flat)
        ball = Ball(position: Self.release, velocity: direction * speed)
        attempts += 1
    }

    func update(_ input: InputFrame, dt: Float) -> [GameEvent] {
        var events: [GameEvent] = []
        if ball != nil {
            fly(dt: dt, events: &events)
            return events
        }
        let yaw = atan2(input.pointer.x, -input.pointer.z)
        if input.source == .gaze {
            let moved = simd_distance(input.pointer, lastPointer)
            lastPointer = input.pointer
            // Only while facing the hoop, so looking around never shoots.
            still = moved < 0.006 && abs(yaw) < 0.3 && input.pointer.y > 0 ? still + dt : 0
            charge = still > 0.15 ? (charge ?? 0) + dt : nil
            if let held = charge, still > 1.15 {
                shoot(yaw: yaw, power: Self.power(after: held))
                events.append(.throwBall)
                charge = nil
                still = 0
            }
        } else {
            if input.primaryBegan { charge = 0 }
            if let held = charge {
                if input.primaryEnded {
                    shoot(yaw: yaw, power: Self.power(after: held))
                    events.append(.throwBall)
                    charge = nil
                } else if input.primaryHeld {
                    charge = held + dt
                } else {
                    charge = nil // hand lost mid-charge
                }
            }
        }
        return events
    }

    private func fly(dt: Float, events: inout [GameEvent]) {
        guard var b = ball else { return }
        let step: Float = 1 / 240
        var remaining = min(dt, 0.1)
        while remaining > 0 {
            let h = min(step, remaining)
            remaining -= h
            let before = b.position
            b.velocity += Self.gravity * h
            b.position += b.velocity * h
            b.age += h
            collideRim(&b, events: &events)
            collideBackboard(&b, events: &events)

            let level = SIMD2(b.position.x - hoop.x, b.position.z - hoop.z)
            if !b.scored, before.y > hoop.y, b.position.y <= hoop.y, simd_length(level) < Self.rimRadius {
                b.scored = true
                score += points
                hits += 1
                events.append(.score)
            }
            if b.position.y < Self.ballRadius, b.velocity.y < 0 {
                b.position.y = Self.ballRadius
                b.velocity.y *= -0.65
                b.velocity.x *= 0.8
                b.velocity.z *= 0.8
                b.floorHits += 1
                events.append(.bounce)
            }
        }
        if b.floorHits >= 2 || b.age > 4 {
            if !b.scored { events.append(.miss) }
            ball = nil
        } else {
            ball = b
        }
    }

    private func bounce(_ b: inout Ball, normal: SIMD3<Float>, restitution: Float, events: inout [GameEvent]) {
        let into = simd_dot(b.velocity, normal)
        guard into < 0 else { return }
        b.velocity -= normal * into * (1 + restitution)
        if into < -0.8 { events.append(.bounce) }
    }

    private func collideRim(_ b: inout Ball, events: inout [GameEvent]) {
        let level = SIMD2(b.position.x - hoop.x, b.position.z - hoop.z)
        let length = simd_length(level)
        guard length > 1e-4 else { return }
        let n = level / length * Self.rimRadius
        let nearest = SIMD3(hoop.x + n.x, hoop.y, hoop.z + n.y)
        let offset = b.position - nearest
        let gap = simd_length(offset), touch = Self.ballRadius + Self.tube
        guard gap < touch, gap > 1e-4 else { return }
        let normal = offset / gap
        b.position = nearest + normal * touch
        bounce(&b, normal: normal, restitution: 0.55, events: &events)
    }

    private func collideBackboard(_ b: inout Ball, events: inout [GameEvent]) {
        let face = hoop.z - 0.38
        guard abs(b.position.x) < 0.9, b.position.y > 2.9, b.position.y < 3.95,
              b.position.z - Self.ballRadius < face, b.position.z > face - 0.1 else { return }
        b.position.z = face + Self.ballRadius
        bounce(&b, normal: SIMD3(0, 0, 1), restitution: 0.6, events: &events)
    }

    func draw(into canvas: inout Canvas) {
        let orange = SIMD3<Float>(0.95, 0.28, 0.03), white = SIMD3<Float>(0.6, 0.65, 0.75)
        let h = hoop, face = h.z - 0.38
        canvas.mesh.box(center: SIMD3(0, 3.42, face - 0.03), size: SIMD3(1.8, 1.05, 0.05), color: SIMD3(0.1, 0.12, 0.18))
        for (center, size) in [(SIMD3<Float>(0, 3.5, face), SIMD3<Float>(0.6, 0.03, 0.01)),
                               (SIMD3(0, 3.1, face), SIMD3(0.6, 0.03, 0.01)),
                               (SIMD3(-0.3, 3.3, face), SIMD3(0.03, 0.43, 0.01)),
                               (SIMD3(0.3, 3.3, face), SIMD3(0.03, 0.43, 0.01))] {
            canvas.mesh.box(center: center, size: size, color: white, emissive: 0.8)
        }
        canvas.mesh.box(center: SIMD3(0, 1.5, face - 0.12), size: SIMD3(0.14, 3, 0.14), color: SIMD3(0.12, 0.13, 0.17))
        canvas.mesh.ring(center: h, inner: Self.rimRadius - 0.012, outer: Self.rimRadius + 0.016,
                         u: SIMD3(1, 0, 0), v: SIMD3(0, 0, -1), segments: 32, color: orange, material: .lit)
        for i in 0..<12 {
            let a = Float(i) / 12 * 2 * .pi
            let p = SIMD3(sin(a), 0, cos(a)) * (Self.rimRadius * 0.8)
            canvas.mesh.box(center: h + p + SIMD3(0, -0.18, 0), size: SIMD3(0.008, 0.34, 0.008), color: white)
        }
        // Court line at the shooting distance.
        canvas.mesh.box(center: SIMD3(0, 0.006, -0.1), size: SIMD3(1.4, 0.006, 0.05), color: orange, emissive: 0.7)

        if let ball {
            canvas.mesh.sphere(center: ball.position, radius: Self.ballRadius, color: orange)
        } else {
            canvas.mesh.sphere(center: SIMD3(0.3, 1.2, -0.8), radius: Self.ballRadius, color: orange)
        }

        if let charge {
            let base = SIMD3<Float>(0.7, 1.15, -1.8), length: Float = 0.7
            canvas.mesh.box(center: base + SIMD3(0, length / 2, 0), size: SIMD3(0.05, length, 0.01),
                            color: SIMD3(0.12, 0.14, 0.2), emissive: 1)
            canvas.mesh.box(center: base + SIMD3(0, length * 0.51, 0.006), size: SIMD3(0.07, length * 0.1, 0.01),
                            color: SIMD3(0.05, 0.6, 0.2), emissive: 1)
            canvas.mesh.box(center: base + SIMD3(0, length * Self.power(after: charge), 0.016),
                            size: SIMD3(0.11, 0.02, 0.01), color: SIMD3(0.9, 0.95, 1), emissive: 1)
        }
    }
}

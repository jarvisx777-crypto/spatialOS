import simd

/// Punch the lit pad on a training robot, and guard when it winds up.
final class BoxingGame: GameModule {
    let title = "Boxing"
    let section = GameSection.action
    let usesHandShapes = true
    let tutorial = [
        "Point at the lit pad, then pinch or make a fist to punch.",
        "When a glove turns red: show an open palm, or look away to dodge.",
        "Gaze only: stare at a pad to punch, look down to guard.",
    ]
    let modes = [
        GameMode(title: "Fight", duration: 90),
        GameMode(title: "Training", duration: 60),
        GameMode(title: "Practice"),
    ]

    static let pads: [SIMD3<Float>] = [SIMD3(0, 1.72, -1.8), SIMD3(-0.28, 1.25, -1.8), SIMD3(0.28, 1.25, -1.8)]
    private static let padRadius: Float = 0.14
    private static let punchCost: Float = 14
    private static let warning: Float = 0.9

    private(set) var score = 0
    private(set) var attempts = 0
    private(set) var hits = 0
    private(set) var health: Float = 100
    private(set) var opponentHealth: Float = 100
    private(set) var stamina: Float = 100
    private(set) var pad = 0
    private(set) var windUp: Float?
    private var attacks = false
    private var fight = false
    private var nextAttack: Float = 3
    private var interval: Float = 3
    private var damage: Float = 12
    private var looked: Float = 0
    private var wasFist = false
    private var combo = 0
    private var flash: Float = 0

    var status: String? {
        fight ? "Health \(Int(health))  Robot \(Int(opponentHealth))  Stamina \(Int(stamina))"
              : "Combo \(combo)  Stamina \(Int(stamina))"
    }
    var isComplete: Bool { fight && (health <= 0 || opponentHealth <= 0) }

    func reset(mode: GameMode, difficulty: Difficulty) {
        fight = mode.title == "Fight"
        attacks = fight
        score = 0
        attempts = 0
        hits = 0
        health = 100
        opponentHealth = 100
        stamina = 100
        pad = 0
        windUp = nil
        combo = 0
        looked = 0
        interval = difficulty == .easy ? 4 : difficulty == .normal ? 3 : 2
        damage = difficulty == .easy ? 8 : difficulty == .normal ? 12 : 18
        nextAttack = interval
    }

    func update(_ input: InputFrame, dt: Float) -> [GameEvent] {
        var events: [GameEvent] = []
        stamina = min(stamina + 22 * dt, 100)
        flash = max(flash - dt, 0)

        let fist = input.handShape == .fist
        let punched = input.primaryBegan || (fist && !wasFist)
        wasFist = fist

        let onPad = rayHit(input.pointer, center: Self.pads[pad]).map { simd_length($0) < Self.padRadius * 1.3 } == true
        looked = onPad ? looked + dt : 0
        let gazePunch = input.source == .gaze && looked > 0.35

        if (punched && input.source != .gaze) || gazePunch, stamina >= Self.punchCost {
            stamina -= Self.punchCost
            attempts += 1
            looked = 0
            if onPad {
                hits += 1
                combo += 1
                score += 10 + min(combo, 5) * 2
                opponentHealth = max(opponentHealth - 5, 0)
                flash = 0.15
                pad = (pad + Int.random(in: 1...2)) % Self.pads.count
                events.append(.score)
            } else {
                combo = 0
                events.append(.miss)
            }
        }

        guard attacks else { return events }
        if let remaining = windUp {
            if remaining - dt > 0 {
                windUp = remaining - dt
            } else {
                windUp = nil
                nextAttack = interval * .random(in: 0.7...1.3)
                let dodged = abs(atan2(input.gaze.x, -input.gaze.z)) > 0.35 || input.gaze.y < -0.3
                if input.handShape == .openPalm || input.guardHeld || dodged {
                    score += 5
                    events.append(.bounce)
                } else {
                    health = max(health - damage, 0)
                    combo = 0
                    events.append(.miss)
                }
            }
        } else {
            nextAttack -= dt
            if nextAttack <= 0 { windUp = Self.warning }
        }
        return events
    }

    func draw(into canvas: inout Canvas) {
        let body = SIMD3<Float>(0.1, 0.12, 0.2), trim = SIMD3<Float>(0.3, 0.15, 0.9)
        let z: Float = -2
        canvas.mesh.box(center: SIMD3(0, 1.2, z), size: SIMD3(0.75, 0.65, 0.3), color: body)
        canvas.mesh.box(center: SIMD3(0, 0.45, z), size: SIMD3(0.4, 0.85, 0.22), color: body)
        canvas.mesh.sphere(center: SIMD3(0, 1.72, z - 0.03), radius: 0.18, color: flash > 0 ? SIMD3(0.9, 0.95, 1) : trim)
        let punching = windUp != nil
        for x: Float in [-0.62, 0.62] {
            let red = punching && x > 0
            canvas.mesh.sphere(center: SIMD3(x, red ? 1.55 : 1.3, z + (red ? 0.35 : 0.1)), radius: 0.15,
                               color: red ? SIMD3(0.95, 0.04, 0.04) : trim)
        }
        for (i, p) in Self.pads.enumerated() {
            let axes = facingAxes(p)
            canvas.mesh.ring(center: p + axes.normal * 0.02, inner: i == pad ? 0 : Self.padRadius * 0.8,
                             outer: Self.padRadius, u: axes.right, v: axes.up, segments: 28,
                             color: i == pad ? SIMD3(0.15, 0.55, 1) : SIMD3(0.18, 0.2, 0.3), material: .lit)
        }
        if punching { canvas.text("Guard!", SIMD3(0, 2.15, -1.9), 0.18, color: SIMD3(1, 0.3, 0.3)) }
    }
}

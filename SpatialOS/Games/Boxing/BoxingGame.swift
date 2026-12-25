import simd

/// Punch the lit pad on a training robot, and guard when it winds up.
final class BoxingGame: GameModule {
    let title = "Boxing"
    let section = GameSection.action
    let surroundings = Surroundings.boxing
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
    // Glove animation only.
    private static let throwSeconds: Float = 0.24
    private var thrown: Float = 0
    private var thrownSide: Float = 1
    private var thrownAt = SIMD3<Float>(0, 1.6, -1.8)
    private var guarding = false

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
        thrown = max(thrown - dt, 0)
        guarding = input.handShape == .openPalm || input.guardHeld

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
            thrown = Self.throwSeconds
            thrownSide = input.pointer.x < 0 ? -1 : 1
            thrownAt = onPad ? Self.pads[pad] + SIMD3(0, 0, 0.1) : InputFrame.eye + input.pointer * 1.6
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
        let shell = SIMD3<Float>(0.32, 0.34, 0.38), joint = SIMD3<Float>(0.035, 0.04, 0.055)
        let accent = SIMD3<Float>(0.08, 0.3, 1), red = SIMD3<Float>(0.55, 0.012, 0.012)
        let z: Float = -2.05
        let punching = windUp != nil
        // Training robot.
        for side: Float in [-1, 1] {
            canvas.mesh.capsule(SIMD3(side * 0.14, 0.95, z), SIMD3(side * 0.19, 0.52, z), 0.095, 0.07,
                                color: shell, material: .metal)
            canvas.mesh.capsule(SIMD3(side * 0.19, 0.5, z), SIMD3(side * 0.22, 0.09, z), 0.065, 0.055,
                                color: joint, material: .glossy)
            canvas.mesh.sphere(center: SIMD3(side * 0.22, 0.05, z + 0.07), radius: 0.09, color: joint,
                               material: .glossy, scale: SIMD3(0.9, 0.6, 1.7))
            let winding = punching && side > 0
            let shoulder = SIMD3<Float>(side * 0.38, 1.47, z)
            let elbow = SIMD3<Float>(side * 0.56, winding ? 1.4 : 1.15, z + (winding ? -0.1 : 0.05))
            let fist = SIMD3<Float>(side * (winding ? 0.55 : 0.5), winding ? 1.62 : 1.3, z + (winding ? 0.3 : 0.32))
            canvas.mesh.capsule(shoulder, elbow, 0.085, 0.06, color: shell, material: .metal)
            canvas.mesh.capsule(elbow, fist, 0.055, 0.05, color: joint, material: .glossy)
            canvas.mesh.sphere(center: fist, radius: 0.13, color: winding ? SIMD3(0.9, 0.02, 0.02) : accent,
                               material: .glossy, scale: SIMD3(1, 0.95, 1.1))
        }
        canvas.mesh.tube(SIMD3(0, 0.9, z), SIMD3(0, 1.1, z), 0.19, 0.15, color: joint, material: .glossy, flatten: 0.7)
        canvas.mesh.tube(SIMD3(0, 1.08, z), SIMD3(0, 1.48, z), 0.17, 0.34, color: shell, material: .metal, flatten: 0.55)
        canvas.mesh.sphere(center: SIMD3(0, 1.48, z), radius: 0.34, color: shell, material: .metal,
                           scale: SIMD3(1, 0.32, 0.55))
        canvas.mesh.capsule(SIMD3(0, 1.55, z), SIMD3(0, 1.64, z), 0.065, 0.055, color: joint, material: .glossy)
        canvas.mesh.sphere(center: SIMD3(0, 1.78, z), radius: 0.15, color: flash > 0 ? SIMD3(0.9, 0.95, 1) : shell,
                           material: .metal, scale: SIMD3(0.95, 1.1, 1))
        canvas.mesh.capsule(SIMD3(-0.07, 1.8, z + 0.145), SIMD3(0.07, 1.8, z + 0.145), 0.022, 0.022,
                            color: punching ? SIMD3(1, 0.05, 0.05) : SIMD3(0.1, 0.7, 1))
        canvas.shadow(0, z, radius: 0.75, strength: 0.6)

        for (i, p) in Self.pads.enumerated() {
            let axes = facingAxes(p)
            let lit = i == pad
            canvas.mesh.torus(center: p, u: axes.right, v: axes.up,
                              radius: SIMD2(Self.padRadius, Self.padRadius), thickness: lit ? 0.018 : 0.007,
                              color: lit ? accent : shell, segments: 30)
            let fill: SIMD4<Float> = lit ? SIMD4(0.1, 0.4, 1, 0.45) : SIMD4(0.02, 0.03, 0.08, 0.3)
            canvas.panels.append(Panel(center: p, right: axes.right * Self.padRadius, up: axes.up * Self.padRadius,
                                       color: fill, radius: Self.padRadius))
        }
        // Your own gloves: they rise to guard, and one drives out when you punch.
        let lift: Float = guarding ? 0.3 : 0
        let lunge = max(thrown / Self.throwSeconds, 0)
        let stretch = sin(lunge * .pi)
        for side: Float in [-1, 1] {
            var c = SIMD3<Float>(side * (guarding ? 0.17 : 0.3), 1.17 + lift, -0.68)
            if side == thrownSide, thrown > 0 {
                c += (thrownAt - c) * stretch
            }
            canvas.mesh.glove(center: c, side: side, color: red)
        }
        if punching { canvas.text("Guard!", SIMD3(0, 2.2, -1.9), 0.18, color: SIMD3(1, 0.35, 0.3)) }
    }
}

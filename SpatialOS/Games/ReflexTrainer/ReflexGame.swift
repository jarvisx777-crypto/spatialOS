import simd

/// Hit each target before it disappears.
final class ReflexGame: GameModule {
    let title = "Reflex Trainer"
    let section = GameSection.action
    let surroundings = Surroundings.arena
    let tutorial = [
        "Point at a target and pinch before it fades.",
        "Gaze only: keep looking at it for a moment.",
        "Faster hits score more.",
    ]
    let modes = [
        GameMode(title: "Time attack", duration: 60),
        GameMode(title: "Sprint", duration: 30),
        GameMode(title: "Practice"),
    ]

    struct Target {
        var center: SIMD3<Float>
        var age: Float = 0
        var looked: Float = 0
    }
    static let gazeHoldSeconds: Float = 0.45

    private(set) var score = 0
    private(set) var attempts = 0
    private(set) var hits = 0
    private(set) var targets: [Target] = []
    private(set) var radius: Float = 0.17
    private var lifetime: Float = 2.2
    private var count = 1
    var isComplete: Bool { false }

    func reset(mode: GameMode, difficulty: Difficulty) {
        score = 0
        attempts = 0
        hits = 0
        targets = []
        radius = difficulty == .easy ? 0.22 : difficulty == .normal ? 0.17 : 0.12
        lifetime = difficulty == .easy ? 3 : difficulty == .normal ? 2.2 : 1.5
        count = difficulty == .hard ? 2 : 1
    }

    private func spawn() -> Target {
        var center = SIMD3<Float>(0, 1.6, -3)
        for _ in 0..<8 {
            let yaw = Float.random(in: -0.75...0.75)
            center = SIMD3(sin(yaw) * 3, Float.random(in: 0.9...2.5), -cos(yaw) * 3)
            if targets.allSatisfy({ simd_distance($0.center, center) > 0.7 }) { break }
        }
        return Target(center: center)
    }

    func update(_ input: InputFrame, dt: Float) -> [GameEvent] {
        var events: [GameEvent] = []
        while targets.count < count { targets.append(spawn()) }

        let pointed = targets.firstIndex { target in
            rayHit(input.pointer, center: target.center).map { simd_length($0) <= radius } == true
        }
        var hit: Int?
        for i in targets.indices {
            targets[i].age += dt
            targets[i].looked = i == pointed ? targets[i].looked + dt : 0
        }
        if input.source == .gaze {
            if let i = pointed, targets[i].looked >= Self.gazeHoldSeconds { hit = i }
        } else if input.primaryBegan {
            hit = pointed
            if pointed == nil {
                attempts += 1
                events.append(.miss)
            }
        }
        if let i = hit {
            attempts += 1
            hits += 1
            score += 10 + Int((1 - min(targets[i].age / lifetime, 1)) * 10)
            targets.remove(at: i)
            events.append(.score)
        }
        let before = targets.count
        targets.removeAll { $0.age >= lifetime }
        for _ in targets.count..<before {
            attempts += 1
            events.append(.miss)
        }
        return events
    }

    func draw(into canvas: inout Canvas) {
        for t in targets {
            let axes = facingAxes(t.center)
            let left = max(1 - t.age / lifetime, 0)
            func disc(_ r: Float, _ offset: Float, _ color: SIMD3<Float>) {
                canvas.mesh.sphere(center: t.center + axes.normal * offset, radius: r, color: color,
                                   material: .glossy, rows: 14, columns: 28, scale: SIMD3(1, 1, 0.22))
            }
            disc(radius, 0, SIMD3(0.04, 0.08, 0.6))
            disc(radius * 0.68, 0.03, SIMD3(0.75, 0.78, 0.85))
            disc(radius * 0.36, 0.055, SIMD3(0.75, 0.03, 0.05))
            // Shrinking outer ring shows the time left.
            let r = radius * (1 + left * 0.6)
            canvas.mesh.torus(center: t.center, u: axes.right, v: axes.up, radius: SIMD2(r, r),
                              thickness: 0.008, color: SIMD3(0.5, 0.25, 1), segments: 30)
        }
    }
}

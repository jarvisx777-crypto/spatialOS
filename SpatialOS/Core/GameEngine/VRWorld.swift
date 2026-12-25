import Foundation
import simd

/// The in-headset interface and the shared game lifecycle: menu, setup, play, pause, results.
/// Pure logic, so it can be tested without a headset.
final class VRWorld {
    enum Screen: Equatable { case home, setup, playing, paused, results }

    struct Button: Equatable {
        var id: String
        var label: String
        var center: SIMD3<Float>
        var size = SIMD2<Float>(1.25, 0.34)
        var selected = false
    }

    static let dwellSeconds: Float = 1.2

    let games: [GameModule]
    private let records: RecordStore
    private(set) var screen = Screen.home
    private(set) var game: GameModule?
    private(set) var modeIndex = 0
    private(set) var difficulty = Difficulty.normal
    private(set) var elapsed = 0.0
    private(set) var newBest = false
    private(set) var hovered: String?
    private var dwell = DwellTrigger(duration: VRWorld.dwellSeconds)
    /// A button that appears under the gaze must be looked away from before dwell can press it.
    private var blocked: String?
    private var blockNext = false
    private var screenChanged = false

    /// Set when the user chooses to leave VR.
    private(set) var wantsExit = false
    var wantsRecenter = false

    init(games: [GameModule] = [BasketballGame(), ReflexGame(), TennisGame(), CricketGame(), BoxingGame()], records: RecordStore = RecordStore()) {
        self.games = games
        self.records = records
    }

    private var mode: GameMode? { game.map { $0.modes[modeIndex] } }

    func buttons() -> [Button] {
        func row(_ id: String, _ label: String, _ x: Float, _ y: Float, width: Float = 1.25,
                 selected: Bool = false) -> Button {
            Button(id: id, label: label, center: SIMD3(x, y, -3), size: SIMD2(width, 0.32), selected: selected)
        }
        switch screen {
        case .home:
            var cards: [Button] = []
            for (section, y) in [(GameSection.sports, Float(1.9)), (.action, 1.35)] {
                let row = games.indices.filter { games[$0].section == section }
                let spread = Float(row.count - 1) / 2
                for (column, i) in row.enumerated() {
                    cards.append(Button(id: "game.\(i)", label: games[i].title,
                                        center: SIMD3((Float(column) - spread) * 1.4, y, -3),
                                        size: SIMD2(1.3, 0.45)))
                }
            }
            return cards + [row("recenter", "Recenter", -0.7, 0.85), row("exit", "Exit VR", 0.7, 0.85)]
        case .setup:
            guard let game else { return [] }
            let spread = Float(game.modes.count - 1) / 2
            let modes = game.modes.enumerated().map { i, m in
                row("mode.\(i)", m.title, (Float(i) - spread) * 1.05, 1.7, width: 1, selected: i == modeIndex)
            }
            let levels = Difficulty.allCases.enumerated().map { i, d in
                row("level.\(i)", d.title, Float(i - 1) * 1.05, 1.3, width: 1, selected: d == difficulty)
            }
            return modes + levels + [row("back", "Back", -0.7, 0.85), row("start", "Start", 0.7, 0.85, selected: true)]
        case .playing:
            // Off to the side, where play never needs you to look.
            return [Button(id: "pause", label: "Pause", center: SIMD3(2.6, 1.0, -1.5), size: SIMD2(0.7, 0.3))]
        case .paused:
            return [row("resume", "Resume", 0, 1.9), row("restart", "Restart", 0, 1.45), row("quit", "Main menu", 0, 1.0)]
        case .results:
            return [row("quit", "Main menu", -0.7, 0.95), row("restart", "Play again", 0.7, 0.95, selected: true)]
        }
    }

    func update(_ input: InputFrame, dt: Float) -> [GameEvent] {
        screenChanged = false
        var input = input
        let buttons = buttons()
        let pointed = buttons.first { b in
            guard let p = rayHit(input.pointer, center: b.center) else { return false }
            return abs(p.x) <= b.size.x / 2 && abs(p.y) <= b.size.y / 2
        }?.id
        if pointed != hovered {
            hovered = pointed
            dwell = DwellTrigger(duration: Self.dwellSeconds)
            if pointed != blocked { blocked = nil }
        }
        if blockNext {
            blocked = pointed
            blockNext = false
        }
        let dwelled = dwell.update(active: input.source == .gaze && hovered != nil && hovered != blocked, dt: dt)
        if let id = hovered, dwelled || input.primaryBegan {
            press(id)
            input.primaryBegan = false // one pinch does one thing
            return []
        }

        let gestureIsAMove = screen == .playing && game?.usesHandShapes == true && input.source == .hand
        if input.pause || input.cancel, !gestureIsAMove { back(pause: input.pause) }
        if screen == .setup, let game, let swipe = input.swipe, swipe == .left || swipe == .right {
            let step = swipe == .right ? 1 : game.modes.count - 1
            modeIndex = (modeIndex + step) % game.modes.count
        }
        guard screen == .playing, !screenChanged, let game, let mode else { return [] }

        elapsed += Double(dt)
        var events = game.update(input, dt: dt)
        if game.isComplete || mode.duration.map({ elapsed >= $0 }) == true {
            finish()
            events.append(.finished)
        }
        return events
    }

    private func go(_ next: Screen) {
        screen = next
        screenChanged = true
        blockNext = true
        hovered = nil
    }

    private func back(pause: Bool) {
        switch screen {
        case .playing: go(.paused)
        case .paused: go(pause ? .playing : .setup)
        case .setup, .results: go(.home)
        case .home: break
        }
    }

    private func start() {
        guard let game, let mode else { return }
        game.reset(mode: mode, difficulty: difficulty)
        elapsed = 0
        newBest = false
        go(.playing)
    }

    private var recordID: String { "\(game?.title ?? "").\(modeIndex).\(difficulty.rawValue)" }

    private func finish() {
        newBest = records.add(recordID, score: game?.score ?? 0, seconds: elapsed)
        go(.results)
    }

    func press(_ id: String) {
        let index = Int(id.split(separator: ".").last ?? "") ?? 0
        switch id.split(separator: ".").first.map(String.init) ?? id {
        case "game":
            game = games[index]
            modeIndex = 0
            go(.setup)
        case "mode": modeIndex = index
        case "level": difficulty = Difficulty.allCases[index]
        case "start", "restart": start()
        case "pause": go(.paused)
        case "resume": go(.playing)
        case "back", "quit":
            // A game left early is not recorded.
            go(.home)
        case "recenter": wantsRecenter = true
        case "exit": wantsExit = true
        default: break
        }
    }

    func draw(status: String) -> Canvas {
        var c = Canvas()
        let dim = SIMD3<Float>(0.55, 0.6, 0.75), accent = SIMD3<Float>(0.45, 0.68, 1)

        switch screen {
        case .home:
            c.text("Spatial OS", SIMD3(0, 2.55, -3), 0.3)
            c.text(status, SIMD3(0, 0.45, -3), 0.11, color: dim)
        case .setup:
            guard let game else { break }
            c.text(game.title, SIMD3(0, 2.75, -3), 0.24)
            for (i, line) in game.tutorial.enumerated() {
                c.text(line, SIMD3(0, 2.45 - Float(i) * 0.16, -3), 0.13, color: dim)
            }
            c.text("Best \(records.record(recordID).best)", SIMD3(0, 0.45, -3), 0.13, color: accent)
        case .playing:
            guard let game, let mode else { break }
            game.draw(into: &c)
            var hud = ["Score \(game.score)"]
            if let d = mode.duration { hud.append("Time \(max(0, Int((d - elapsed).rounded(.up))))") }
            if let a = mode.attempts { hud.append("\(game.attemptName) \(max(1, min(game.attempts, a))) of \(a)") }
            if let status = game.status { c.text(status, SIMD3(-1.9, 2.28, -2.7), 0.14, color: accent) }
            c.text(hud.joined(separator: "    "), SIMD3(-1.9, 2.5, -2.7), 0.17)
        case .paused:
            c.text("Paused", SIMD3(0, 2.4, -3), 0.26)
        case .results:
            guard let game else { break }
            c.text(newBest ? "New best score" : "Finished", SIMD3(0, 2.5, -3), 0.2, color: accent)
            c.text("\(game.score)", SIMD3(0, 2.1, -3), 0.45)
            c.text("\(game.hits) of \(game.attempts) hit    Best \(records.record(recordID).best)",
                   SIMD3(0, 1.6, -3), 0.14, color: dim)
        }

        for b in buttons() {
            let axes = facingAxes(b.center)
            let hover = b.id == hovered
            let fill: SIMD3<Float> = hover ? SIMD3(0.1, 0.27, 0.9)
                : b.selected ? SIMD3(0.07, 0.11, 0.36) : SIMD3(0.018, 0.022, 0.045)
            func panel(_ center: SIMD3<Float>, _ w: Float, _ h: Float, _ color: SIMD3<Float>) {
                let r = axes.right * w / 2, u = axes.up * h / 2
                c.mesh.quad(center - r - u, center + r - u, center + r + u, center - r + u,
                            color: color, emissive: 1)
            }
            panel(b.center, b.size.x, b.size.y, fill)
            panel(b.center + axes.up * (b.size.y / 2) + axes.normal * 0.005, b.size.x, 0.012,
                  hover || b.selected ? SIMD3(0.35, 0.6, 1) : SIMD3(0.1, 0.13, 0.25))
            if hover, dwell.progress > 0 {
                let w = b.size.x * dwell.progress
                panel(b.center - axes.right * ((b.size.x - w) / 2) - axes.up * (b.size.y / 2 - 0.015)
                      + axes.normal * 0.008, w, 0.03, SIMD3(0.85, 0.92, 1))
            }
            c.text(b.label, b.center + axes.normal * 0.02, min(0.15, b.size.y * 0.5))
        }
        return c
    }
}

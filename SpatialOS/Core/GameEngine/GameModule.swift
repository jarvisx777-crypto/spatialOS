import Foundation
import simd

enum Difficulty: String, CaseIterable, Codable {
    case easy, normal, hard
    var title: String { rawValue.capitalized }
}

struct GameMode: Equatable {
    let title: String
    /// Ends after this many seconds. `nil` means no clock.
    var duration: Double?
    /// Ends after this many attempts. `nil` means unlimited.
    var attempts: Int?
}

enum GameEvent: Equatable { case throwBall, bounce, score, miss, finished }

enum GameSection { case sports, action }

/// One game's rules and drawing. The lifecycle, clock, pause, results and records are shared and
/// live in `VRWorld`.
protocol GameModule: AnyObject {
    var title: String { get }
    var section: GameSection { get }
    var surroundings: Surroundings { get }
    /// Extra scoreboard text.
    var status: String? { get }
    /// What one attempt is called on the scoreboard.
    var attemptName: String { get }
    /// True if fists and open palms are game moves, so they must not pause or go back.
    var usesHandShapes: Bool { get }
    var tutorial: [String] { get }
    var modes: [GameMode] { get }
    var score: Int { get }
    var attempts: Int { get }
    var hits: Int { get }
    /// True once an attempt limit is used up and nothing is still moving.
    var isComplete: Bool { get }

    func reset(mode: GameMode, difficulty: Difficulty)
    func update(_ input: InputFrame, dt: Float) -> [GameEvent]
    func draw(into canvas: inout Canvas)
}

extension GameModule {
    var status: String? { nil }
    var attemptName: String { "Shot" }
    var usesHandShapes: Bool { false }
}

struct GameRecord: Codable, Equatable {
    var best = 0
    var plays = 0
    var seconds = 0.0
}

/// Best scores, games played and time played, kept on the phone.
struct RecordStore {
    var defaults: UserDefaults = .standard

    private func key(_ id: String) -> String { "record.\(id)" }

    func record(_ id: String) -> GameRecord {
        defaults.data(forKey: key(id)).flatMap { try? JSONDecoder().decode(GameRecord.self, from: $0) }
            ?? GameRecord()
    }

    /// Returns true for a new best.
    @discardableResult
    func add(_ id: String, score: Int, seconds: Double) -> Bool {
        var r = record(id)
        let isBest = score > r.best
        r.best = max(r.best, score)
        r.plays += 1
        r.seconds += seconds
        defaults.set(try? JSONEncoder().encode(r), forKey: key(id))
        return isBest
    }
}

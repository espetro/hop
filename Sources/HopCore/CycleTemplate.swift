import Foundation

/// A work-rest cycle: minutes of work, minutes of rest, how many rounds.
/// The panel and the settings editor share one type, so a cycle written in
/// the panel is the same cycle the settings show. Tests: `CycleTemplateTests`.
public struct CycleTemplate: Equatable, Hashable, Codable, Sendable {
    public static let workRange: ClosedRange<Int> = 1...180
    public static let restRange: ClosedRange<Int> = 0...60
    public static let roundsRange: ClosedRange<Int> = 1...12

    /// Minutes of work in a round.
    public let work: Int
    /// Minutes of rest between the rounds.
    public let rest: Int
    /// How many work-rest rounds the cycle runs.
    public let rounds: Int

    public init(work: Int, rest: Int, rounds: Int) {
        self.work = min(Self.workRange.upperBound, max(Self.workRange.lowerBound, work))
        self.rest = min(Self.restRange.upperBound, max(Self.restRange.lowerBound, rest))
        self.rounds = min(Self.roundsRange.upperBound, max(Self.roundsRange.lowerBound, rounds))
    }

    /// The cycle as the panel writes it: "25/5×4".
    public var text: String { "\(work)/\(rest)×\(rounds)" }

    /// The cycle as it is stored: "25/5x4".
    public var storageText: String { "\(work)/\(rest)x\(rounds)" }

    /// One cycle out of its stored text. A chunk that does not hold three
    /// numbers is not a cycle and is skipped rather than half-read.
    public static func parse(_ raw: String) -> CycleTemplate? {
        let parts = raw.split(separator: "x")
        guard parts.count == 2 else { return nil }
        let times = parts[0].split(separator: "/")
        guard times.count == 2,
              let work = Int(times[0]), let rest = Int(times[1]),
              let rounds = Int(parts[1])
        else { return nil }
        return CycleTemplate(work: work, rest: rest, rounds: rounds)
    }

    /// The stored list, one cycle per chunk. A broken chunk is dropped and the
    /// rest of the list still loads.
    public static func parseList(_ raw: String) -> [CycleTemplate] {
        raw.split(separator: ",").compactMap { parse(String($0)) }
    }

    /// The stored list, back to text.
    public static func storageText(_ list: [CycleTemplate]) -> String {
        list.map(\.storageText).joined(separator: ",")
    }

    /// The list in the order the panel keeps it: the shortest work first, then
    /// the shortest rest and the fewest rounds. A cycle added to a list lands
    /// where it belongs instead of at the end.
    public static func sorted(_ list: [CycleTemplate]) -> [CycleTemplate] {
        list.sorted { ($0.work, $0.rest, $0.rounds) < ($1.work, $1.rest, $1.rounds) }
    }
}

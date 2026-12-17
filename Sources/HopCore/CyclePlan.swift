import Foundation

/// One phase of a work-rest cycle: work or rest, and how long it runs.
public struct CyclePhase: Equatable, Hashable, Sendable {
    public let isWork: Bool
    public let duration: TimeInterval

    public init(isWork: Bool, duration: TimeInterval) {
        self.isWork = isWork
        self.duration = duration
    }
}

/// The phases a cycle runs through, in order. The plan is the cycle's shape
/// without its state: the engine walks it, the panel reads it. Tests:
/// `CyclePlanTests`.
public enum CyclePlan {
    /// The phases of a cycle of `rounds` rounds. A rest comes after every round
    /// but the last one — there is no rest to take after the work is done — and
    /// a cycle without rest is a run of work rounds.
    public static func phases(work: TimeInterval, rest: TimeInterval, rounds: Int) -> [CyclePhase] {
        let count = max(1, rounds)
        var phases: [CyclePhase] = []
        for index in 0..<count {
            phases.append(CyclePhase(isWork: true, duration: max(1, work)))
            if index < count - 1, rest > 0 {
                phases.append(CyclePhase(isWork: false, duration: rest))
            }
        }
        return phases
    }
}

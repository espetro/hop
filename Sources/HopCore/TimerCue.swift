import Foundation

/// How loud a cue is: nothing, a sound, a sound and a banner. The timer
/// setting offers the same three for the start and for the finish, so the
/// two read the same way in the panel. Tests: `TimerCueTests`.
public enum TimerCue: String, CaseIterable, Identifiable, Sendable {
    case silent
    case soundOnly
    case soundAndBanner

    public var id: String { rawValue }
}

/// Which cue the timer makes, and when.
public enum TimerCuePolicy {
    /// The cue a start makes.
    ///
    /// A user who silenced the timer does not want it to chirp when it starts
    /// either: the finish setting is the louder of the two opinions about the
    /// timer, so it has the last word.
    public static func startCue(requested: TimerCue, finish: TimerCue) -> TimerCue {
        finish == .silent ? .silent : requested
    }
}

/// How often a running timer ticks.
public enum TimerTickCadence: String, CaseIterable, Identifiable, Sendable {
    case off
    case minute
    case second

    public var id: String { rawValue }
}

/// When a running timer ticks.
public enum TimerTickPolicy {
    /// Whether a tick sounds at this beat.
    ///
    /// The beat comes a quarter of a second late at worst, so a tick on the
    /// minute is a tick on the minute: the beat that crosses the boundary
    /// sounds, the ones inside it do not.
    public static func shouldTick(_ cadence: TimerTickCadence,
                                  at moment: Date,
                                  lastTick: Date?) -> Bool {
        switch cadence {
        case .off:
            return false
        case .minute:
            guard let lastTick else { return true }
            return minute(of: moment) != minute(of: lastTick)
        case .second:
            guard let lastTick else { return true }
            return Int(moment.timeIntervalSinceReferenceDate)
                != Int(lastTick.timeIntervalSinceReferenceDate)
        }
    }

    private static func minute(of date: Date) -> Int {
        Int(date.timeIntervalSinceReferenceDate / 60)
    }
}

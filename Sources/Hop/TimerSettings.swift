import Foundation
import HopCore

/// The timer's own two settings: what it says when it starts, and how often
/// it ticks while it runs. They live beside the timer, not among the app's
/// other keys, because they are the timer's alone.
/// SPEC: docs/spec.md — "Timer".
extension SettingsKey {
    /// What the timer says when it starts: nothing, a sound, a sound and a
    /// banner. Its own setting, because "start" and "finish" are two
    /// different moments.
    static let timerStartCue = "timerStartCue"
    /// How often a running timer ticks: never, every minute, every second.
    static let timerRunningTick = "timerRunningTick"
}

extension AlertMode {
    /// The finish setting read as a start cue: the same three answers.
    var cue: TimerCue {
        switch self {
        case .soundAndBanner: return .soundAndBanner
        case .soundOnly: return .soundOnly
        case .silent: return .silent
        }
    }
}

extension TimerCue {
    /// The glyph that names the cue in the settings row: the same three the
    /// finish uses, so the two read alike.
    var icon: String {
        switch self {
        case .soundAndBanner: return "bell.and.waves.left.and.right"
        case .soundOnly: return "speaker.wave.2"
        case .silent: return "bell.slash"
        }
    }
}

extension TimerTickCadence {
    /// What the cadence is called in the settings row.
    var labelKey: L10nKey {
        switch self {
        case .off: return .tickOff
        case .minute: return .tickEveryMinute
        case .second: return .tickEverySecond
        }
    }
}

/// The timer's own two settings, read from the defaults the panel writes.
/// SPEC: docs/spec.md — "Timer".
enum TimerSettings {
    /// What the timer says when it starts. A sound only, unless the user
    /// asks for more or for less.
    static var startCue: TimerCue {
        let raw = UserDefaults.standard.string(forKey: SettingsKey.timerStartCue) ?? ""
        return TimerCue(rawValue: raw) ?? .soundOnly
    }

    /// How often a running timer ticks. Never, unless the user asks.
    static var runningTick: TimerTickCadence {
        let raw = UserDefaults.standard.string(forKey: SettingsKey.timerRunningTick) ?? ""
        return TimerTickCadence(rawValue: raw) ?? .off
    }
}

import Foundation
import StudyCore

/// Shared mutable phase read by the collector task each poll.
final class CollectorPhaseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Phase

    init(initial: Phase) {
        _value = initial
    }

    var value: Phase {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}

enum PomodoroCollectorMapping {
    /// Maps pomodoro state to the event `Phase` stamp when the user is not idle.
    static func collectorPhase(for state: Pomodoro.State) -> Phase {
        switch state {
        case .idle, .focus:
            return .focus
        case .shortBreak, .longBreak:
            return .break
        case .paused(let from, _):
            switch from {
            case .focus:
                return .focus
            case .shortBreak, .longBreak:
                return .break
            }
        }
    }

    /// Short notification copy for phase transitions the user should notice.
    static func notification(forTransitionTo state: Pomodoro.State) -> (
        title: String, body: String
    )? {
        switch state {
        case .shortBreak:
            return ("Focus complete", "Take a short break.")
        case .longBreak:
            return ("Focus complete", "Take a long break.")
        case .focus:
            return ("Break over", "Back to focus.")
        case .idle, .paused:
            return nil
        }
    }

    static func isTimedPhase(_ state: Pomodoro.State) -> Bool {
        switch state {
        case .focus, .shortBreak, .longBreak:
            return true
        case .idle, .paused:
            return false
        }
    }
}

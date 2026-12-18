import Foundation
import StudyCore

extension SessionEngine {
    /// UI-facing snapshot of the running session.
    public struct Snapshot: Equatable, Sendable {
        /// Database id while a session is open.
        public var sessionID: Int64?
        /// Declared goal, or `nil` when idle.
        public var goal: String?
        /// Current pomodoro machine state.
        public var pomodoroState: Pomodoro.State
        /// Seconds left in the timed or paused phase.
        public var remaining: TimeInterval?
        /// Completed focus intervals persisted for this session.
        public var cyclesDone: Int
        /// Collector stamp used when the user is not idle (`focus` or `break`).
        public var collectorPhase: Phase
        /// Why the timer is waiting for an explicit user choice (idle return or wake).
        public var pendingDecision: PendingDecision

        /// Whether a session row is open.
        public var isSessionActive: Bool { sessionID != nil }

        /// Creates a snapshot. Used by the engine and by the app model for the idle default.
        public init(
            sessionID: Int64?,
            goal: String?,
            pomodoroState: Pomodoro.State,
            remaining: TimeInterval?,
            cyclesDone: Int,
            collectorPhase: Phase,
            pendingDecision: PendingDecision
        ) {
            self.sessionID = sessionID
            self.goal = goal
            self.pomodoroState = pomodoroState
            self.remaining = remaining
            self.cyclesDone = cyclesDone
            self.collectorPhase = collectorPhase
            self.pendingDecision = pendingDecision
        }

        /// No open session — safe default before the engine has been queried.
        public static let idle = Snapshot(
            sessionID: nil,
            goal: nil,
            pomodoroState: .idle,
            remaining: nil,
            cyclesDone: 0,
            collectorPhase: .focus,
            pendingDecision: .none
        )
    }

    /// Decisions the UI must resolve before the timer continues.
    public enum PendingDecision: Equatable, Sendable {
        case none
        /// Idle threshold crossed; user returned — resume or end.
        case idleReturn
        /// Machine woke from sleep — resume or end.
        case afterWake
    }

    /// Failures from session lifecycle calls.
    public enum EngineError: Error, Equatable, Sendable {
        case sessionAlreadyActive
        case noActiveSession
        case missingSessionID
    }
}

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

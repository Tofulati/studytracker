import Foundation

/// Pure pomodoro timer: no I/O, no UI, no clock reads.
///
/// Durations are absolute timestamps (`endsAt`). Remaining time is always
/// `endsAt - now`. A single `tick` advances at most one phase so a long sleep
/// cannot cascade through many intervals in one call (spec §8, §14).
public struct Pomodoro: Equatable, Sendable {
    /// Interval lengths copied onto a session at start.
    public struct Config: Equatable, Sendable {
        /// Focus (work) interval length.
        public var focusDuration: TimeInterval
        /// Short break length (after focuses that are not multiples of `focusesPerLongBreak`).
        public var shortBreakDuration: TimeInterval
        /// Long break length (after every `focusesPerLongBreak`-th completed focus).
        public var longBreakDuration: TimeInterval
        /// Completed focuses between long breaks (spec default: 4).
        public var focusesPerLongBreak: Int

        /// Creates a config. Defaults match spec §17 (25 / 5 / 15, every 4th).
        public init(
            focusDuration: TimeInterval = 25 * 60,
            shortBreakDuration: TimeInterval = 5 * 60,
            longBreakDuration: TimeInterval = 15 * 60,
            focusesPerLongBreak: Int = 4
        ) {
            self.focusDuration = focusDuration
            self.shortBreakDuration = shortBreakDuration
            self.longBreakDuration = longBreakDuration
            self.focusesPerLongBreak = focusesPerLongBreak
        }
    }

    /// Resumable phase remembered while paused (not idle).
    public enum ActivePhase: Equatable, Sendable {
        case focus
        case shortBreak
        case longBreak
    }

    /// Machine state. Timed cases carry absolute `endsAt`.
    public enum State: Equatable, Sendable {
        case idle
        case focus(endsAt: Date)
        case shortBreak(endsAt: Date)
        case longBreak(endsAt: Date)
        case paused(from: ActivePhase, remaining: TimeInterval)
    }

    /// Side effects the session engine should handle (notifications, DB, …).
    public enum Effect: Equatable, Sendable {
        /// State changed (start, timer end, skip, pause, resume, or end).
        case phaseChanged(from: State, to: State)
        /// A focus interval finished (timer or skip); `cyclesDone` is the new total.
        case focusCompleted(cyclesDone: Int)
        /// Session returned to idle via `end()`.
        case sessionEnded
    }

    /// Current state.
    public private(set) var state: State
    /// Completed focus intervals in this session.
    public private(set) var cyclesDone: Int
    /// Durations for this session.
    public let config: Config

    /// Creates an idle pomodoro with the given config.
    public init(config: Config = Config()) {
        self.state = .idle
        self.cyclesDone = 0
        self.config = config
    }

    /// Remaining seconds in the current timed or paused phase; `nil` when idle.
    public func remaining(at now: Date) -> TimeInterval? {
        switch state {
        case .idle:
            return nil
        case .focus(let endsAt), .shortBreak(let endsAt), .longBreak(let endsAt):
            return max(0, endsAt.timeIntervalSince(now))
        case .paused(_, let remaining):
            return max(0, remaining)
        }
    }

    /// Starts a focus interval from `idle`. No-op in any other state.
    @discardableResult
    public mutating func start(now: Date) -> [Effect] {
        guard case .idle = state else { return [] }
        let next: State = .focus(endsAt: now.addingTimeInterval(config.focusDuration))
        return transition(to: next)
    }

    /// Advances at most one phase when `now` is at or past the current `endsAt`.
    @discardableResult
    public mutating func tick(now: Date) -> [Effect] {
        switch state {
        case .idle, .paused:
            return []
        case .focus(let endsAt):
            guard now >= endsAt else { return [] }
            return completeFocus(at: now)
        case .shortBreak(let endsAt), .longBreak(let endsAt):
            guard now >= endsAt else { return [] }
            return beginFocus(at: now)
        }
    }

    /// Freezes a running focus or break, remembering remaining time.
    @discardableResult
    public mutating func pause(now: Date) -> [Effect] {
        let active: ActivePhase
        let endsAt: Date
        switch state {
        case .focus(let end):
            active = .focus
            endsAt = end
        case .shortBreak(let end):
            active = .shortBreak
            endsAt = end
        case .longBreak(let end):
            active = .longBreak
            endsAt = end
        case .idle, .paused:
            return []
        }
        let remaining = max(0, endsAt.timeIntervalSince(now))
        return transition(to: .paused(from: active, remaining: remaining))
    }

    /// Continues from pause with `endsAt = now + remaining`.
    @discardableResult
    public mutating func resume(now: Date) -> [Effect] {
        guard case .paused(let from, let remaining) = state else { return [] }
        let endsAt = now.addingTimeInterval(max(0, remaining))
        let next: State
        switch from {
        case .focus:
            next = .focus(endsAt: endsAt)
        case .shortBreak:
            next = .shortBreak(endsAt: endsAt)
        case .longBreak:
            next = .longBreak(endsAt: endsAt)
        }
        return transition(to: next)
    }

    /// Ends the current phase immediately and advances once (same rules as a due `tick`).
    @discardableResult
    public mutating func skip(now: Date) -> [Effect] {
        switch state {
        case .idle:
            return []
        case .paused(let from, _):
            // Skip while paused: treat as completing the remembered phase.
            switch from {
            case .focus:
                return completeFocus(at: now)
            case .shortBreak, .longBreak:
                return beginFocus(at: now)
            }
        case .focus:
            return completeFocus(at: now)
        case .shortBreak, .longBreak:
            return beginFocus(at: now)
        }
    }

    /// Returns to idle from any state and resets `cyclesDone`.
    @discardableResult
    public mutating func end() -> [Effect] {
        guard state != .idle else { return [] }
        let previous = state
        state = .idle
        cyclesDone = 0
        return [
            .phaseChanged(from: previous, to: .idle),
            .sessionEnded,
        ]
    }

    // MARK: - Transitions

    private mutating func completeFocus(at now: Date) -> [Effect] {
        cyclesDone += 1
        let next = breakStateAfterCompletedFocus(at: now)
        var effects = transition(to: next)
        effects.insert(.focusCompleted(cyclesDone: cyclesDone), at: 0)
        return effects
    }

    private mutating func beginFocus(at now: Date) -> [Effect] {
        transition(to: .focus(endsAt: now.addingTimeInterval(config.focusDuration)))
    }

    private func breakStateAfterCompletedFocus(at now: Date) -> State {
        let period = max(1, config.focusesPerLongBreak)
        if cyclesDone % period == 0 {
            return .longBreak(endsAt: now.addingTimeInterval(config.longBreakDuration))
        }
        return .shortBreak(endsAt: now.addingTimeInterval(config.shortBreakDuration))
    }

    private mutating func transition(to next: State) -> [Effect] {
        let previous = state
        state = next
        return [.phaseChanged(from: previous, to: next)]
    }
}

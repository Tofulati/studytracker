import Foundation
import StudyCore

/// Coordinates a live study session: storage, pomodoro, collector phase, idle/sleep pauses.
///
/// Distraction nudges (Phase 3) and summarizer kickoff (Phase 4) are intentionally absent.
public actor SessionEngine {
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

    private let sessions: any SessionStore
    private let events: any EventStore
    private let timeSource: any TimeSource
    private let idleTime: any IdleTimeProviding
    private let collector: any ActivityCollecting
    private let notifier: any UserNotifying
    private let idleThreshold: TimeInterval

    private var pomodoro: Pomodoro
    private var sessionID: Int64?
    private var goal: String?
    private var collectorPhase: Phase = .focus
    private var pendingDecision: PendingDecision = .none
    private var collectorTask: Task<Void, Never>?

    /// Creates an engine with injected kit dependencies.
    public init(
        sessions: any SessionStore,
        events: any EventStore,
        timeSource: any TimeSource,
        idleTime: any IdleTimeProviding,
        collector: any ActivityCollecting,
        notifier: any UserNotifying,
        idleThreshold: TimeInterval = StudyDefaults.idleThreshold,
        pomodoroConfig: Pomodoro.Config = Pomodoro.Config()
    ) {
        self.sessions = sessions
        self.events = events
        self.timeSource = timeSource
        self.idleTime = idleTime
        self.collector = collector
        self.notifier = notifier
        self.idleThreshold = idleThreshold
        self.pomodoro = Pomodoro(config: pomodoroConfig)
    }

    /// Current snapshot for the menu bar / panel.
    public func snapshot() -> Snapshot {
        makeSnapshot()
    }

    /// Creates a session row, starts pomodoro focus, and runs the collector.
    @discardableResult
    public func startSession(
        goal: String,
        focusMinutes: Int = StudyDefaults.focusMinutes,
        breakMinutes: Int = StudyDefaults.breakMinutes,
        longBreakMinutes: Int = StudyDefaults.longBreakMinutes
    ) async throws -> Snapshot {
        guard sessionID == nil else { throw EngineError.sessionAlreadyActive }

        let config = Pomodoro.Config(
            focusDuration: TimeInterval(focusMinutes * 60),
            shortBreakDuration: TimeInterval(breakMinutes * 60),
            longBreakDuration: TimeInterval(longBreakMinutes * 60)
        )
        pomodoro = Pomodoro(config: config)
        let now = timeSource.now
        let session = try await sessions.createSession(
            goal: goal,
            startedAt: now,
            focusMinutes: focusMinutes,
            breakMinutes: breakMinutes,
            longBreakMinutes: longBreakMinutes
        )
        guard let id = session.id else { throw EngineError.missingSessionID }

        sessionID = id
        self.goal = goal
        pendingDecision = .none
        collectorPhase = .focus

        let box = CollectorPhaseBox(initial: .focus)
        phaseBoxRef = box
        setCollectorPhase(.focus)

        let effects = pomodoro.start(now: now)
        try await applyPomodoroEffects(effects)

        collectorTask = Task {
            await collector.run(sessionID: id, activePhase: { box.value })
        }

        return makeSnapshot()
    }

    /// User-initiated pause of a running focus/break.
    @discardableResult
    public func pause() async throws -> Snapshot {
        try requireActiveSession()
        let now = timeSource.now
        let effects = pomodoro.pause(now: now)
        try await applyPomodoroEffects(effects)
        return makeSnapshot()
    }

    /// Resumes after pause, idle prompt, or wake prompt.
    @discardableResult
    public func resume() async throws -> Snapshot {
        try requireActiveSession()
        let now = timeSource.now
        let effects = pomodoro.resume(now: now)
        try await applyPomodoroEffects(effects)
        pendingDecision = .none
        return makeSnapshot()
    }

    /// Skips the current pomodoro phase.
    @discardableResult
    public func skip() async throws -> Snapshot {
        try requireActiveSession()
        let now = timeSource.now
        let effects = pomodoro.skip(now: now)
        try await applyPomodoroEffects(effects)
        pendingDecision = .none
        return makeSnapshot()
    }

    /// Ends the session: stop collector, close event, end row, reset pomodoro.
    @discardableResult
    public func endSession() async throws -> Snapshot {
        try requireActiveSession()
        let id = try requireSessionID()
        let now = timeSource.now

        collectorTask?.cancel()
        await collectorTask?.value
        collectorTask = nil
        phaseBoxRef = nil

        try await events.closeCurrentEvent(sessionID: id, at: now)
        _ = try await sessions.endSession(id: id, at: now)

        _ = pomodoro.end()
        sessionID = nil
        goal = nil
        pendingDecision = .none
        collectorPhase = .focus

        return makeSnapshot()
    }

    /// Advances the pomodoro when due and applies idle auto-pause.
    @discardableResult
    public func tick() async throws -> Snapshot {
        guard sessionID != nil else { return makeSnapshot() }

        let now = timeSource.now
        let idleSeconds = idleTime.idleSeconds() ?? 0

        if pendingDecision == .none,
            PomodoroCollectorMapping.isTimedPhase(pomodoro.state),
            idleSeconds >= idleThreshold
        {
            let effects = pomodoro.pause(now: now)
            try await applyPomodoroEffects(effects)
            pendingDecision = .idleReturn
            return makeSnapshot()
        }

        let effects = pomodoro.tick(now: now)
        try await applyPomodoroEffects(effects)
        return makeSnapshot()
    }

    /// Closes the open event and pauses the timer (system will-sleep).
    @discardableResult
    public func handleWillSleep() async throws -> Snapshot {
        guard let id = sessionID else { return makeSnapshot() }
        let now = timeSource.now
        try await events.closeCurrentEvent(sessionID: id, at: now)
        if PomodoroCollectorMapping.isTimedPhase(pomodoro.state) {
            let effects = pomodoro.pause(now: now)
            try await applyPomodoroEffects(effects)
        }
        return makeSnapshot()
    }

    /// Marks that the user must choose resume/end after wake (does not auto-resume).
    @discardableResult
    public func handleDidWake() async throws -> Snapshot {
        guard sessionID != nil else { return makeSnapshot() }
        if case .paused = pomodoro.state {
            pendingDecision = .afterWake
        }
        return makeSnapshot()
    }

    /// Closes leftover open sessions from a prior crash (last event end, else `now`).
    public func closeUnfinishedSessions() async throws -> [Session] {
        let unfinished = try await sessions.unfinishedSessions()
        let now = timeSource.now
        var closed: [Session] = []
        for session in unfinished {
            guard let id = session.id else { continue }
            let eventsForSession = try await events.events(sessionID: id)
            let endedAt = eventsForSession.last?.end ?? now
            try await events.closeCurrentEvent(sessionID: id, at: endedAt)
            let ended = try await sessions.endSession(id: id, at: endedAt)
            closed.append(ended)
        }
        return closed
    }

    // MARK: - Internals

    private var phaseBoxRef: CollectorPhaseBox?

    private func setCollectorPhase(_ phase: Phase) {
        collectorPhase = phase
        phaseBoxRef?.value = phase
    }

    private func requireActiveSession() throws {
        guard sessionID != nil else { throw EngineError.noActiveSession }
    }

    private func requireSessionID() throws -> Int64 {
        guard let sessionID else { throw EngineError.noActiveSession }
        return sessionID
    }

    private func makeSnapshot() -> Snapshot {
        Snapshot(
            sessionID: sessionID,
            goal: goal,
            pomodoroState: pomodoro.state,
            remaining: pomodoro.remaining(at: timeSource.now),
            cyclesDone: pomodoro.cyclesDone,
            collectorPhase: collectorPhase,
            pendingDecision: pendingDecision
        )
    }

    private func applyPomodoroEffects(_ effects: [Pomodoro.Effect]) async throws {
        for effect in effects {
            switch effect {
            case .phaseChanged(_, let to):
                setCollectorPhase(PomodoroCollectorMapping.collectorPhase(for: to))
                if let note = PomodoroCollectorMapping.notification(forTransitionTo: to) {
                    await notifier.notify(title: note.title, body: note.body)
                }
            case .focusCompleted(let cyclesDone):
                if let id = sessionID {
                    try await sessions.setCyclesDone(sessionID: id, cyclesDone: cyclesDone)
                }
            case .sessionEnded:
                break
            }
        }
    }
}

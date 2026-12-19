import Foundation

// MARK: - Storage

/// Persists and merges activity observations into interval events.
public protocol EventStore: Sendable {
    /// Applies the merge rule (spec §5): extend the open event or open a new one.
    @discardableResult
    func ingest(
        _ observation: Observation,
        sessionID: Int64,
        phase: Phase,
        pollInterval: TimeInterval
    ) async throws -> Event

    /// Closes the open event for `sessionID` at `endedAt` (sleep / session end).
    func closeCurrentEvent(sessionID: Int64, at endedAt: Date) async throws

    /// All events for a session, ordered by `start` ascending.
    func events(sessionID: Int64) async throws -> [Event]

    /// Writes `label` and `source` onto an existing event.
    ///
    /// A stored `user` source is left unchanged unless the new source is also `user`.
    @discardableResult
    func setLabel(
        eventID: Int64,
        label: Label,
        source: LabelSource?
    ) async throws -> Event
}

/// Creates and closes study sessions.
public protocol SessionStore: Sendable {
    /// Inserts a new open session and returns it with its database id.
    func createSession(
        goal: String,
        startedAt: Date,
        focusMinutes: Int,
        breakMinutes: Int,
        longBreakMinutes: Int
    ) async throws -> Session

    /// Sets `endedAt` on an open session.
    func endSession(id: Int64, at endedAt: Date) async throws -> Session

    /// Loads one session by id, or `nil` if missing.
    func session(id: Int64) async throws -> Session?

    /// Sessions with `endedAt == nil` (crash recovery).
    func unfinishedSessions() async throws -> [Session]

    /// Persists completed focus count for an open session (pomodoro cycles).
    func setCyclesDone(sessionID: Int64, cyclesDone: Int) async throws
}

/// Goal-scoped classification cache (Phase 3).
public protocol ClassificationCache: Sendable {
    /// Looks up a cached label for `(goalHash, key)`.
    func lookup(goalHash: String, key: String) async throws -> ClassificationCacheEntry?

    /// Inserts or replaces a cache row.
    func store(_ entry: ClassificationCacheEntry) async throws
}

/// Loads classification rules (Phase 3).
public protocol RuleStore: Sendable {
    /// Global rules plus optional goal-scoped rules for `goalHash`.
    func rules(goalHash: String?) async throws -> [Rule]
}

// MARK: - LLM

/// Minimal Ollama chat surface used by the classifier and summarizer.
public protocol OllamaChatting: Sendable {
    /// Completes a non-streaming chat turn and returns assistant text.
    func chat(
        model: String,
        messages: [ChatMessage],
        formatJSON: Bool,
        temperature: Double
    ) async throws -> String

    /// `true` when the configured base URL answers and lists models.
    func isAvailable() async -> Bool
}

// MARK: - Signals

/// Reads the frontmost application via `NSWorkspace`.
public protocol FrontmostAppProviding: Sendable {
    /// Current frontmost app, or `nil` if none is available.
    func frontmostApp() -> FrontmostAppInfo?
}

/// Reads the focused window title via the Accessibility API.
public protocol WindowTitleProviding: Sendable {
    /// Title for `processID`, or `nil` when permission is missing or the call fails.
    func windowTitle(processID: Int32) -> String?
}

/// Seconds since the last keyboard or mouse input (no keystroke capture).
public protocol IdleTimeProviding: Sendable {
    /// Idle duration in seconds, or `nil` if the system call fails.
    func idleSeconds() -> TimeInterval?
}

/// Checks and requests macOS TCC permissions without importing AppKit in StudyCore.
public protocol PermissionChecking: Sendable {
    /// Current status without necessarily prompting.
    func status(of permission: PermissionKind) -> PermissionStatus

    /// Requests the permission (may show a system dialog). Status may need a relaunch.
    func request(_ permission: PermissionKind) async -> PermissionStatus
}

// MARK: - Session orchestration

/// Runs the activity collector until the calling task is cancelled.
///
/// `activePhase` is read on each poll so the session engine can change focus/break
/// stamps without restarting the collector.
public protocol ActivityCollecting: Sendable {
    /// Polls and ingests until cancelled.
    func run(
        sessionID: Int64,
        activePhase: @escaping @Sendable () -> Phase
    ) async
}

/// Delivers user-visible notifications (phase changes, gentle nudges later).
public protocol UserNotifying: Sendable {
    /// Posts a notification with a short title and body.
    func notify(title: String, body: String) async
}

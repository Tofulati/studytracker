import Foundation
import StudyCore
import StudySignals
import StudyStorage
import os

/// Composition root: opens storage and wires kit dependencies for the app target.
struct AppEnvironment: Sendable {
    /// Wall clock for session timestamps (never read via `Date()` at use sites).
    let timeSource: any TimeSource
    /// Session create / end / crash-recovery queries.
    let sessions: any SessionStore
    /// Event merge store (wrapped with logging in live builds).
    let events: any EventStore
    /// TCC permission checks (Accessibility in Phase 1).
    let permissions: any PermissionChecking

    private let logger = Logger(subsystem: "tofulati.StudyTracker", category: "AppEnvironment")

    /// Opens the on-disk database and wires system signal + storage implementations.
    static func live() throws -> AppEnvironment {
        let pool = try StudyDatabase.openPool()
        let sessions = SessionRepository(db: pool)
        let rawEvents = EventRepository(db: pool)
        let events = LoggingEventStore.withOSLogger(inner: rawEvents)
        return AppEnvironment(
            timeSource: SystemTimeSource(),
            sessions: sessions,
            events: events,
            permissions: SystemPermissions()
        )
    }

    /// Whether Accessibility is currently granted (no prompt).
    func isAccessibilityGranted() -> Bool {
        permissions.status(of: .accessibility) == .granted
    }

    /// Requests Accessibility (may show the system prompt).
    @discardableResult
    func requestAccessibility() async -> Bool {
        let status = await permissions.request(.accessibility)
        return status == .granted
    }

    /// Ends leftover open sessions from a prior crash so debug runs stay tidy.
    func closeUnfinishedSessions() async throws {
        let unfinished = try await sessions.unfinishedSessions()
        let now = timeSource.now
        for session in unfinished {
            guard let id = session.id else { continue }
            try await events.closeCurrentEvent(sessionID: id, at: now)
            _ = try await sessions.endSession(id: id, at: now)
            logger.info("Closed unfinished session \(id, privacy: .public)")
        }
    }

    /// Creates a session and returns its database id.
    func createDebugSession(goal: String) async throws -> Int64 {
        let session = try await sessions.createSession(
            goal: goal,
            startedAt: timeSource.now,
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        guard let sessionID = session.id else {
            throw DebugSessionError.missingSessionID
        }
        return sessionID
    }

    /// Runs the system collector until the calling task is cancelled.
    func runCollector(sessionID: Int64) async {
        let collector = Collector.system(events: events, timeSource: timeSource)
        await collector.run(sessionID: sessionID)
    }

    /// Closes the open event and ends the session.
    func endDebugSession(sessionID: Int64) async throws {
        let now = timeSource.now
        try await events.closeCurrentEvent(sessionID: sessionID, at: now)
        _ = try await sessions.endSession(id: sessionID, at: now)
    }
}

/// Failures from Phase 1 debug session helpers on `AppEnvironment`.
enum DebugSessionError: Error, LocalizedError {
    case missingSessionID

    var errorDescription: String? {
        switch self {
        case .missingSessionID:
            return "Session insert returned no id"
        }
    }
}

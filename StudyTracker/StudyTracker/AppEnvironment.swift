import Foundation
import StudyCore
import StudySession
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
    /// TCC permission checks (Accessibility in Phase 1+).
    let permissions: any PermissionChecking
    /// Live session coordinator (pomodoro + collector + idle).
    let engine: SessionEngine
    /// Local notification delivery; auth is requested on first session start.
    let notifier: NotificationCenterClient

    private let logger = Logger(subsystem: "tofulati.StudyTracker", category: "AppEnvironment")

    /// Opens the on-disk database and wires system signal + storage + session engine.
    ///
    /// - Parameter debugLog: In-panel debug buffer; ingest lines are mirrored when enabled.
    static func live(debugLog: DebugLogStore) throws -> AppEnvironment {
        let pool = try StudyDatabase.openPool()
        let sessions = SessionRepository(db: pool)
        let rawEvents = EventRepository(db: pool)
        let events = LoggingEventStore.withOSLogger(inner: rawEvents, debugLog: debugLog)
        let timeSource = SystemTimeSource()
        let notifier = NotificationCenterClient()
        let collector = Collector.system(events: events, timeSource: timeSource)
        let engine = SessionEngine(
            sessions: sessions,
            events: events,
            timeSource: timeSource,
            idleTime: SystemIdleTime(),
            collector: collector,
            notifier: notifier
        )
        return AppEnvironment(
            timeSource: timeSource,
            sessions: sessions,
            events: events,
            permissions: SystemPermissions(),
            engine: engine,
            notifier: notifier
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

    /// Ends leftover open sessions from a prior crash via the engine.
    func closeUnfinishedSessions() async throws {
        let closed = try await engine.closeUnfinishedSessions()
        for session in closed {
            if let id = session.id {
                logger.info("Closed unfinished session \(id, privacy: .public)")
            }
        }
    }
}

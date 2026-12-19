import Foundation

/// Forwards `EventStore` calls and invokes `onIngest` after each successful ingest.
///
/// Used by the Phase 1 debug logger so the app can attach `os.Logger` without
/// StudyCore importing OSLog. The callback must not block or call back into storage.
public struct LoggingEventStore: EventStore {
    private let inner: any EventStore
    private let onIngest: @Sendable (Event) -> Void

    /// Wraps `inner` and reports every ingested (or extended) event via `onIngest`.
    public init(inner: any EventStore, onIngest: @escaping @Sendable (Event) -> Void) {
        self.inner = inner
        self.onIngest = onIngest
    }

    /// Ingests through `inner`, then notifies `onIngest` with the resulting event.
    @discardableResult
    public func ingest(
        _ observation: Observation,
        sessionID: Int64,
        phase: Phase,
        pollInterval: TimeInterval
    ) async throws -> Event {
        let event = try await inner.ingest(
            observation,
            sessionID: sessionID,
            phase: phase,
            pollInterval: pollInterval
        )
        onIngest(event)
        return event
    }

    /// Forwards to `inner` without logging (no new event row).
    public func closeCurrentEvent(sessionID: Int64, at endedAt: Date) async throws {
        try await inner.closeCurrentEvent(sessionID: sessionID, at: endedAt)
    }

    /// Forwards to `inner`.
    public func events(sessionID: Int64) async throws -> [Event] {
        try await inner.events(sessionID: sessionID)
    }

    /// Forwards to `inner` without logging (no new event row).
    @discardableResult
    public func setLabel(
        eventID: Int64,
        label: Label,
        source: LabelSource?
    ) async throws -> Event {
        try await inner.setLabel(eventID: eventID, label: label, source: source)
    }
}

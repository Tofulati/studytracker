import Foundation
import OSLog
import StudyCore

/// Labels newly opened events without blocking the collector.
///
/// `ingest` stores the row first (`unknown`), then classifies in a tracked
/// task and writes the result with `setLabel`. Extending the same event does
/// not start a second classification.
public actor EventLabeler: EventStore {
    private let inner: any EventStore
    private let sessions: any SessionStore
    private let classifier: Classifier
    private let logger: Logger

    private var startedIDs: Set<Int64> = []
    private var jobs: [Int64: Task<Void, Never>] = [:]

    /// Creates a labeling store in front of `inner`.
    public init(
        inner: any EventStore,
        sessions: any SessionStore,
        classifier: Classifier,
        logger: Logger = Logger(
            subsystem: "tofulati.StudyTracker", category: "EventLabeler")
    ) {
        self.inner = inner
        self.sessions = sessions
        self.classifier = classifier
        self.logger = logger
    }

    /// Merges through `inner`, then labels a newly seen unlabeled event.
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
        startLabelingIfNeeded(event)
        return event
    }

    /// Forwards to `inner`.
    public func closeCurrentEvent(sessionID: Int64, at endedAt: Date) async throws {
        try await inner.closeCurrentEvent(sessionID: sessionID, at: endedAt)
    }

    /// Forwards to `inner`.
    public func events(sessionID: Int64) async throws -> [Event] {
        try await inner.events(sessionID: sessionID)
    }

    /// Forwards to `inner`.
    @discardableResult
    public func setLabel(
        eventID: Int64,
        label: Label,
        source: LabelSource?
    ) async throws -> Event {
        try await inner.setLabel(eventID: eventID, label: label, source: source)
    }

    /// Waits until labeling tasks started so far have finished.
    ///
    /// Tests call this after `ingest`. Production ingest does not wait.
    public func waitForPendingLabels() async {
        let pending = Array(jobs.values)
        for job in pending {
            await job.value
        }
    }
}

extension EventLabeler {
    fileprivate func startLabelingIfNeeded(_ event: Event) {
        guard let id = event.id else { return }
        if startedIDs.contains(id) {
            return
        }
        startedIDs.insert(id)
        guard Self.needsClassification(event) else { return }
        jobs[id] = Task {
            await self.label(event)
            await self.finishJob(id)
        }
    }

    fileprivate func finishJob(_ id: Int64) async {
        jobs[id] = nil
    }

    fileprivate func label(_ event: Event) async {
        guard let id = event.id else { return }

        let session: Session?
        do {
            session = try await sessions.session(id: event.sessionID)
        } catch {
            let detail = String(describing: error)
            logger.warning(
                """
                Session lookup failed for event \(id, privacy: .public): \
                \(detail, privacy: .public)
                """
            )
            return
        }
        guard let session else {
            logger.warning(
                "No session \(event.sessionID, privacy: .public) for event \(id, privacy: .public)"
            )
            return
        }

        let result = await classifier.classify(
            goal: session.goal,
            appName: event.appName,
            bundleID: event.bundleID,
            windowTitle: event.windowTitle,
            url: event.url
        )

        do {
            let latest = try await inner.events(sessionID: event.sessionID)
                .first { $0.id == id }
            if latest?.labelSource == .user {
                return
            }
            _ = try await inner.setLabel(
                eventID: id,
                label: result.label,
                source: result.source
            )
            logger.info(
                "Labeled event \(id, privacy: .public) \(result.label.rawValue, privacy: .public)"
            )
        } catch {
            let detail = String(describing: error)
            logger.error(
                """
                Failed to store label for event \(id, privacy: .public): \
                \(detail, privacy: .public)
                """
            )
        }
    }

    fileprivate static func needsClassification(_ event: Event) -> Bool {
        if event.labelSource != nil {
            return false
        }
        switch event.label {
        case nil, .unknown:
            return true
        case .onTask, .offTask:
            return false
        }
    }
}

import Foundation
import GRDB
import StudyCore

/// GRDB-backed `EventStore` that applies the §5 merge rule on ingest.
public struct EventRepository: EventStore, Sendable {
    private let db: any DatabaseWriter

    /// Creates a repository that reads and writes through `db`.
    public init(db: any DatabaseWriter) {
        self.db = db
    }

    /// Merges `observation` into the open event or inserts a new interval.
    public func ingest(
        _ observation: Observation,
        sessionID: Int64,
        phase: Phase,
        pollInterval: TimeInterval
    ) async throws -> Event {
        try await db.write { database in
            guard try SessionRecord.fetchOne(database, id: sessionID) != nil else {
                throw StorageError.sessionNotFound(sessionID)
            }

            let latest =
                try EventRecord
                .filter(Column("session_id") == sessionID)
                .order(Column("end_ts").desc, Column("id").desc)
                .fetchOne(database)

            if let latest,
                let latestPhase = Phase(rawValue: latest.phase),
                EventMerge.shouldExtend(
                    latest: EventIdentity(
                        appName: latest.appName,
                        windowTitle: latest.windowTitle,
                        url: latest.url,
                        phase: latestPhase
                    ),
                    latestEnd: Date(unixSeconds: latest.endTs),
                    observation: observation,
                    phase: phase,
                    pollInterval: pollInterval
                )
            {
                let newEnd = max(latest.endTs, observation.timestamp.unixSeconds)
                var updated = latest
                updated.endTs = newEnd
                // Keep the freshest bundle id when the stretch continues.
                updated.bundleId = observation.bundleID ?? updated.bundleId
                try updated.update(database)
                return try updated.toDomain()
            }

            var inserted = EventRecord(
                id: nil,
                sessionId: sessionID,
                startTs: observation.timestamp.unixSeconds,
                endTs: observation.timestamp.unixSeconds,
                appName: observation.appName,
                bundleId: observation.bundleID,
                windowTitle: observation.windowTitle,
                url: observation.url,
                phase: phase.rawValue,
                label: Label.unknown.rawValue,
                labelSource: nil
            )
            try inserted.insert(database)
            return try inserted.toDomain()
        }
    }

    /// Extends the latest event's `end` to `endedAt` when later (sleep / session end).
    public func closeCurrentEvent(sessionID: Int64, at endedAt: Date) async throws {
        try await db.write { database in
            guard
                var latest =
                    try EventRecord
                    .filter(Column("session_id") == sessionID)
                    .order(Column("end_ts").desc, Column("id").desc)
                    .fetchOne(database)
            else {
                return
            }
            let closedEnd = max(latest.endTs, endedAt.unixSeconds)
            if closedEnd == latest.endTs {
                return
            }
            latest.endTs = closedEnd
            try latest.update(database)
        }
    }

    /// Returns all events for `sessionID` ordered by start time.
    public func events(sessionID: Int64) async throws -> [Event] {
        try await db.read { database in
            try EventRecord
                .filter(Column("session_id") == sessionID)
                .order(Column("start_ts"), Column("id"))
                .fetchAll(database)
                .map { try $0.toDomain() }
        }
    }

    /// Writes `label` / `source` onto `eventID`, keeping an existing user label.
    @discardableResult
    public func setLabel(
        eventID: Int64,
        label: Label,
        source: LabelSource?
    ) async throws -> Event {
        try await db.write { database in
            guard var record = try EventRecord.fetchOne(database, id: eventID) else {
                throw StorageError.eventNotFound(eventID)
            }
            if record.labelSource == LabelSource.user.rawValue, source != .user {
                return try record.toDomain()
            }
            record.label = label.rawValue
            record.labelSource = source?.rawValue
            try record.update(database)
            return try record.toDomain()
        }
    }
}

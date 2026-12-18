import Foundation
import GRDB
import StudyCore

/// GRDB-backed `SessionStore`.
public struct SessionRepository: SessionStore, Sendable {
    private let db: any DatabaseWriter

    /// Creates a repository that reads and writes through `db`.
    public init(db: any DatabaseWriter) {
        self.db = db
    }

    /// Inserts an open session and returns it with its database id.
    public func createSession(
        goal: String,
        startedAt: Date,
        focusMinutes: Int,
        breakMinutes: Int,
        longBreakMinutes: Int
    ) async throws -> Session {
        try await db.write { database in
            var record = SessionRecord(
                id: nil,
                goal: goal,
                startedTs: startedAt.unixSeconds,
                endedTs: nil,
                focusMin: focusMinutes,
                breakMin: breakMinutes,
                longBreakMin: longBreakMinutes,
                cyclesDone: 0
            )
            try record.insert(database)
            return record.toDomain()
        }
    }

    /// Sets `endedAt` on an open session, or throws if the id is missing.
    public func endSession(id: Int64, at endedAt: Date) async throws -> Session {
        try await db.write { database in
            guard var record = try SessionRecord.fetchOne(database, id: id) else {
                throw StorageError.sessionNotFound(id)
            }
            record.endedTs = endedAt.unixSeconds
            try record.update(database)
            return record.toDomain()
        }
    }

    /// Loads one session by id, or `nil` if missing.
    public func session(id: Int64) async throws -> Session? {
        try await db.read { database in
            try SessionRecord.fetchOne(database, id: id)?.toDomain()
        }
    }

    /// Sessions with `endedAt == nil` (crash recovery).
    public func unfinishedSessions() async throws -> [Session] {
        try await db.read { database in
            try SessionRecord
                .filter(Column("ended_ts") == nil)
                .order(Column("started_ts"))
                .fetchAll(database)
                .map { $0.toDomain() }
        }
    }

    /// Persists completed focus count for an open session.
    public func setCyclesDone(sessionID: Int64, cyclesDone: Int) async throws {
        try await db.write { database in
            guard var record = try SessionRecord.fetchOne(database, id: sessionID) else {
                throw StorageError.sessionNotFound(sessionID)
            }
            record.cyclesDone = cyclesDone
            try record.update(database)
        }
    }

    /// Deletes a session and cascades to events and summaries (for erase / tests).
    public func deleteSession(id: Int64) async throws {
        try await db.write { database in
            let deleted = try SessionRecord.deleteOne(database, id: id)
            if !deleted {
                throw StorageError.sessionNotFound(id)
            }
        }
    }
}

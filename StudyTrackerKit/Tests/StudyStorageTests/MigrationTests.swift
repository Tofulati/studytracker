import Foundation
import GRDB
import StudyCore
import Testing

@testable import StudyStorage

@Suite("Migrations")
struct MigrationTests {
    @Test("001_init creates expected tables")
    func createsTables() throws {
        let db = try StudyDatabase.openInMemory()
        let tables = try db.read { database in
            try String.fetchAll(
                database,
                sql: """
                    SELECT name FROM sqlite_master
                    WHERE type = 'table' AND name NOT LIKE 'grdb_%' AND name NOT LIKE 'sqlite_%'
                    ORDER BY name
                    """
            )
        }
        #expect(
            tables == [
                "classification_cache",
                "events",
                "rules",
                "sessions",
                "summaries",
            ]
        )
    }

    @Test("foreign keys are enforced")
    func foreignKeysOn() throws {
        let db = try StudyDatabase.openInMemory()
        let enabled = try db.read { try Bool.fetchOne($0, sql: "PRAGMA foreign_keys") }
        #expect(enabled == true)
    }

    @Test("deleting a session cascades to events and summaries")
    func cascadeDelete() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "cascade",
            startedAt: Date(unixSeconds: 1),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        let sessionID = try #require(session.id)

        _ = try await stores.events.ingest(
            observation(at: 10),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        try await stores.db.write { database in
            try database.execute(
                sql: """
                    INSERT INTO summaries (session_id, summary, todo_json, model, created_ts)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [sessionID, "done", "[]", "test", 20]
            )
        }

        try await stores.sessions.deleteSession(id: sessionID)

        let remainingEvents = try await stores.events.events(sessionID: sessionID)
        #expect(remainingEvents.isEmpty)
        let summaryCount = try await stores.db.read { database in
            try Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM summaries WHERE session_id = ?",
                arguments: [sessionID]
            )
        }
        #expect(summaryCount == 0)
    }

    @Test("invalid session id on delete throws")
    func deleteMissingSession() async throws {
        let stores = try makeStores()
        await #expect(throws: StorageError.sessionNotFound(999)) {
            try await stores.sessions.deleteSession(id: 999)
        }
    }
}

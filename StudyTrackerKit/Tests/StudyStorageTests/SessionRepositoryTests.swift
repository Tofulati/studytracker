import Foundation
import StudyCore
import Testing

@testable import StudyStorage

@Suite("SessionRepository")
struct SessionRepositoryTests {
    @Test("typical create returns open session with id")
    func createTypical() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "Review B-trees",
            startedAt: Date(unixSeconds: 100),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        #expect(session.id != nil)
        #expect(session.isOpen)
        #expect(session.goal == "Review B-trees")
    }

    @Test("empty goal is stored")
    func emptyGoal() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "",
            startedAt: Date(unixSeconds: 0),
            focusMinutes: 1,
            breakMinutes: 1,
            longBreakMinutes: 1
        )
        #expect(session.goal.isEmpty)
        let loaded = try await stores.sessions.session(id: try #require(session.id))
        #expect(loaded?.goal.isEmpty == true)
    }

    @Test("endSession closes an open session")
    func endSession() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "lab",
            startedAt: Date(unixSeconds: 1),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        let id = try #require(session.id)
        let ended = try await stores.sessions.endSession(id: id, at: Date(unixSeconds: 500))
        #expect(!ended.isOpen)
        #expect(ended.endedAt == Date(unixSeconds: 500))
    }

    @Test("endSession on missing id throws")
    func endMissing() async throws {
        let stores = try makeStores()
        await #expect(throws: StorageError.sessionNotFound(42)) {
            try await stores.sessions.endSession(id: 42, at: Date(unixSeconds: 1))
        }
    }

    @Test("session lookup returns nil for unknown id")
    func missingLookup() async throws {
        let stores = try makeStores()
        let found = try await stores.sessions.session(id: 12345)
        #expect(found == nil)
    }

    @Test("setCyclesDone updates an open session")
    func setCyclesDone() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "cycles",
            startedAt: Date(unixSeconds: 1),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        let id = try #require(session.id)
        try await stores.sessions.setCyclesDone(sessionID: id, cyclesDone: 3)
        let loaded = try await stores.sessions.session(id: id)
        #expect(loaded?.cyclesDone == 3)
    }

    @Test("setCyclesDone on missing id throws")
    func setCyclesMissing() async throws {
        let stores = try makeStores()
        await #expect(throws: StorageError.sessionNotFound(9)) {
            try await stores.sessions.setCyclesDone(sessionID: 9, cyclesDone: 1)
        }
    }

    @Test("unfinishedSessions returns only open rows")
    func unfinished() async throws {
        let stores = try makeStores()
        let open = try await stores.sessions.createSession(
            goal: "open",
            startedAt: Date(unixSeconds: 1),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        let closed = try await stores.sessions.createSession(
            goal: "closed",
            startedAt: Date(unixSeconds: 2),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        _ = try await stores.sessions.endSession(
            id: try #require(closed.id),
            at: Date(unixSeconds: 9)
        )

        let unfinished = try await stores.sessions.unfinishedSessions()
        #expect(unfinished.map(\.id) == [open.id])
    }
}

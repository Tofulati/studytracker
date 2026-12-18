import Foundation
import StudyCore
import Testing

@testable import StudyStorage

@Suite("EventMerge")
struct EventMergeTests {
    @Test("identical consecutive observations extend one event")
    func typicalMerge() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "merge",
            startedAt: Date(unixSeconds: 0),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        let sessionID = try #require(session.id)

        let first = try await stores.events.ingest(
            observation(at: 10),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        let second = try await stores.events.ingest(
            observation(at: 13),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )

        #expect(first.id == second.id)
        #expect(second.start == Date(unixSeconds: 10))
        #expect(second.end == Date(unixSeconds: 13))
        #expect(second.duration == 3)

        let all = try await stores.events.events(sessionID: sessionID)
        #expect(all.count == 1)
    }

    @Test(arguments: [
        ("app", "Safari", "Models.swift", nil as String?, Phase.focus),
        ("title", "Xcode", "Other.swift", nil, .focus),
        ("url", "Xcode", "Models.swift", "https://example.com", .focus),
        ("phase", "Xcode", "Models.swift", nil, .break),
    ])
    func identityChangeStartsNewEvent(
        _ change: String,
        app: String,
        title: String?,
        url: String?,
        phase: Phase
    ) async throws {
        _ = change
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "split",
            startedAt: Date(unixSeconds: 0),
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
        _ = try await stores.events.ingest(
            observation(at: 12, app: app, title: title, url: url),
            sessionID: sessionID,
            phase: phase,
            pollInterval: 3
        )

        let all = try await stores.events.events(sessionID: sessionID)
        #expect(all.count == 2)
    }

    @Test("gap equal to two poll intervals still merges")
    func gapAtBoundaryMerges() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "boundary",
            startedAt: Date(unixSeconds: 0),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        let sessionID = try #require(session.id)
        let poll: TimeInterval = 3

        let first = try await stores.events.ingest(
            observation(at: 10),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: poll
        )
        let second = try await stores.events.ingest(
            observation(at: 16),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: poll
        )
        #expect(first.id == second.id)
        #expect(second.end == Date(unixSeconds: 16))
    }

    @Test("gap larger than two poll intervals starts a new event")
    func sleepGapSplits() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "sleep",
            startedAt: Date(unixSeconds: 0),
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
        _ = try await stores.events.ingest(
            observation(at: 17),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )

        let all = try await stores.events.events(sessionID: sessionID)
        #expect(all.count == 2)
        #expect(all[0].end == Date(unixSeconds: 10))
        #expect(all[1].start == Date(unixSeconds: 17))
    }

    @Test("nil titles and urls merge when both sides are nil")
    func emptyOptionalsMerge() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "nil",
            startedAt: Date(unixSeconds: 0),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        let sessionID = try #require(session.id)

        let first = try await stores.events.ingest(
            observation(at: 1, title: nil, url: nil),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        let second = try await stores.events.ingest(
            observation(at: 3, title: nil, url: nil),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        #expect(first.id == second.id)
        #expect(second.windowTitle == nil)
        #expect(second.url == nil)
    }

    @Test("nil title does not merge with empty string title")
    func nilVersusEmptyTitle() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "edge",
            startedAt: Date(unixSeconds: 0),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        let sessionID = try #require(session.id)

        _ = try await stores.events.ingest(
            observation(at: 1, title: nil),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        _ = try await stores.events.ingest(
            observation(at: 2, title: ""),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        let all = try await stores.events.events(sessionID: sessionID)
        #expect(all.count == 2)
    }

    @Test("ingest for unknown session throws")
    func invalidSession() async throws {
        let stores = try makeStores()
        await #expect(throws: StorageError.sessionNotFound(7)) {
            try await stores.events.ingest(
                observation(at: 1),
                sessionID: 7,
                phase: .focus,
                pollInterval: 3
            )
        }
    }

    @Test("closeCurrentEvent is a no-op when there are no events")
    func closeEmpty() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "empty",
            startedAt: Date(unixSeconds: 0),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        try await stores.events.closeCurrentEvent(
            sessionID: try #require(session.id),
            at: Date(unixSeconds: 50)
        )
        let all = try await stores.events.events(sessionID: try #require(session.id))
        #expect(all.isEmpty)
    }

    @Test("closeCurrentEvent extends the latest end timestamp")
    func closeExtends() async throws {
        let stores = try makeStores()
        let session = try await stores.sessions.createSession(
            goal: "close",
            startedAt: Date(unixSeconds: 0),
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
        try await stores.events.closeCurrentEvent(
            sessionID: sessionID,
            at: Date(unixSeconds: 40)
        )
        let all = try await stores.events.events(sessionID: sessionID)
        #expect(all.count == 1)
        #expect(all[0].end == Date(unixSeconds: 40))
    }

    @Test("pure shouldExtend rejects identity mismatches")
    func pureRejects() {
        let obs = observation(at: 20)
        #expect(
            !EventMerge.shouldExtend(
                latest: EventIdentity(
                    appName: "Safari",
                    windowTitle: obs.windowTitle,
                    url: obs.url,
                    phase: .focus
                ),
                latestEnd: Date(unixSeconds: 10),
                observation: obs,
                phase: .focus,
                pollInterval: 3
            )
        )
    }
}

import Foundation
import StudyCore
import Testing

@testable import StudyStorage

@Suite("Event labels")
struct EventLabelTests {
    @Test("typical new event is stored as unknown")
    func newEventUnknown() async throws {
        let stores = try makeStores()
        let sessionID = try await openSession(stores, goal: "label")
        let event = try await stores.events.ingest(
            observation(at: 10),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        #expect(event.label == .unknown)
        #expect(event.labelSource == nil)
    }

    @Test("typical setLabel writes label and source")
    func typicalSetLabel() async throws {
        let stores = try makeStores()
        let sessionID = try await openSession(stores, goal: "label")
        let event = try await stores.events.ingest(
            observation(at: 10),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        let eventID = try #require(event.id)
        let labeled = try await stores.events.setLabel(
            eventID: eventID,
            label: .onTask,
            source: .rule
        )
        #expect(labeled.label == .onTask)
        #expect(labeled.labelSource == .rule)
        #expect(labeled.start == event.start)
        #expect(labeled.end == event.end)
        let loaded = try await stores.events.events(sessionID: sessionID)
        #expect(loaded.first?.label == .onTask)
        #expect(loaded.first?.labelSource == .rule)
    }

    @Test("merge keeps an existing label")
    func mergeKeepsLabel() async throws {
        let stores = try makeStores()
        let sessionID = try await openSession(stores, goal: "label")
        let first = try await stores.events.ingest(
            observation(at: 10),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        let eventID = try #require(first.id)
        _ = try await stores.events.setLabel(
            eventID: eventID,
            label: .offTask,
            source: .llm
        )
        let second = try await stores.events.ingest(
            observation(at: 13),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        #expect(second.id == first.id)
        #expect(second.label == .offTask)
        #expect(second.labelSource == .llm)
    }

    @Test("empty title still stores unknown then accepts a label")
    func emptyTitle() async throws {
        let stores = try makeStores()
        let sessionID = try await openSession(stores, goal: "label")
        let event = try await stores.events.ingest(
            observation(at: 10, title: ""),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        #expect(event.windowTitle == "")
        #expect(event.label == .unknown)
        let eventID = try #require(event.id)
        let labeled = try await stores.events.setLabel(
            eventID: eventID,
            label: .unknown,
            source: nil
        )
        #expect(labeled.label == .unknown)
        #expect(labeled.labelSource == nil)
    }

    @Test("nil source is stored for unknown")
    func nilSource() async throws {
        let stores = try makeStores()
        let sessionID = try await openSession(stores, goal: "label")
        let event = try await stores.events.ingest(
            observation(at: 10),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        let eventID = try #require(event.id)
        let labeled = try await stores.events.setLabel(
            eventID: eventID,
            label: .unknown,
            source: .llm
        )
        #expect(labeled.label == .unknown)
        #expect(labeled.labelSource == .llm)
        let cleared = try await stores.events.setLabel(
            eventID: eventID,
            label: .unknown,
            source: nil
        )
        #expect(cleared.labelSource == nil)
    }

    @Test("user label is not overwritten by llm")
    func userWinsOverLLM() async throws {
        let stores = try makeStores()
        let sessionID = try await openSession(stores, goal: "label")
        let event = try await stores.events.ingest(
            observation(at: 10),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        let eventID = try #require(event.id)
        _ = try await stores.events.setLabel(
            eventID: eventID,
            label: .onTask,
            source: .user
        )
        let kept = try await stores.events.setLabel(
            eventID: eventID,
            label: .offTask,
            source: .llm
        )
        #expect(kept.label == .onTask)
        #expect(kept.labelSource == .user)
    }

    @Test("later user label replaces an earlier user label")
    func userReplacesUser() async throws {
        let stores = try makeStores()
        let sessionID = try await openSession(stores, goal: "label")
        let event = try await stores.events.ingest(
            observation(at: 10),
            sessionID: sessionID,
            phase: .focus,
            pollInterval: 3
        )
        let eventID = try #require(event.id)
        _ = try await stores.events.setLabel(
            eventID: eventID,
            label: .onTask,
            source: .user
        )
        let revised = try await stores.events.setLabel(
            eventID: eventID,
            label: .offTask,
            source: .user
        )
        #expect(revised.label == .offTask)
        #expect(revised.labelSource == .user)
    }

    @Test("missing event id throws eventNotFound")
    func missingEvent() async throws {
        let stores = try makeStores()
        await #expect(throws: StorageError.eventNotFound(99)) {
            _ = try await stores.events.setLabel(
                eventID: 99,
                label: .onTask,
                source: .rule
            )
        }
    }

    private func openSession(_ stores: StorageTestHarness, goal: String) async throws -> Int64 {
        let session = try await stores.sessions.createSession(
            goal: goal,
            startedAt: Date(unixSeconds: 0),
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        return try #require(session.id)
    }
}

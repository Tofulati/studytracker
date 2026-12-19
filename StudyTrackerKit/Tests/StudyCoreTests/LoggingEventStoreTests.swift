import Foundation
import StudyCore
import Testing

private actor RecordingEventStore: EventStore {
    private(set) var ingestCount = 0
    private(set) var closed: [(Int64, Date)] = []
    private(set) var listedSessions: [Int64] = []
    var eventsBySession: [Int64: [Event]] = [:]
    var nextID: Int64 = 1
    var ingestError: (any Error)?

    func ingest(
        _ observation: Observation,
        sessionID: Int64,
        phase: Phase,
        pollInterval: TimeInterval
    ) async throws -> Event {
        if let ingestError {
            throw ingestError
        }
        ingestCount += 1
        let event = Event(
            id: nextID,
            sessionID: sessionID,
            start: observation.timestamp,
            end: observation.timestamp,
            appName: observation.appName,
            bundleID: observation.bundleID,
            windowTitle: observation.windowTitle,
            url: observation.url,
            phase: phase
        )
        nextID += 1
        var list = eventsBySession[sessionID] ?? []
        list.append(event)
        eventsBySession[sessionID] = list
        return event
    }

    func closeCurrentEvent(sessionID: Int64, at endedAt: Date) async throws {
        closed.append((sessionID, endedAt))
    }

    func events(sessionID: Int64) async throws -> [Event] {
        listedSessions.append(sessionID)
        return eventsBySession[sessionID] ?? []
    }

    func setLabel(
        eventID: Int64,
        label: Label,
        source: LabelSource?
    ) async throws -> Event {
        labeled.append(LabelWrite(eventID: eventID, label: label, source: source))
        for (sessionID, events) in eventsBySession {
            guard let index = events.firstIndex(where: { $0.id == eventID }) else {
                continue
            }
            var list = events
            let current = list[index]
            let updated = Event(
                id: current.id,
                sessionID: current.sessionID,
                start: current.start,
                end: current.end,
                appName: current.appName,
                bundleID: current.bundleID,
                windowTitle: current.windowTitle,
                url: current.url,
                phase: current.phase,
                label: label,
                labelSource: source
            )
            list[index] = updated
            eventsBySession[sessionID] = list
            return updated
        }
        throw TestStoreError.boom
    }

    private(set) var labeled: [LabelWrite] = []
}

private struct LabelWrite: Equatable {
    var eventID: Int64
    var label: Label
    var source: LabelSource?
}

private enum TestStoreError: Error {
    case boom
}

private final class IngestBox: @unchecked Sendable {
    var events: [Event] = []
}

@Suite("LoggingEventStore")
struct LoggingEventStoreTests {
    @Test("typical ingest forwards to inner and reports the event")
    func typicalIngestReportsEvent() async throws {
        let inner = RecordingEventStore()
        let box = IngestBox()
        let store = LoggingEventStore(inner: inner) { event in
            box.events.append(event)
        }
        let observation = Observation(
            timestamp: Date(unixSeconds: 100),
            appName: "Xcode",
            bundleID: "com.apple.dt.Xcode",
            windowTitle: "App.swift",
            url: nil,
            idleSeconds: 0
        )

        let event = try await store.ingest(
            observation,
            sessionID: 7,
            phase: .focus,
            pollInterval: 3
        )

        #expect(event.appName == "Xcode")
        #expect(event.sessionID == 7)
        #expect(await inner.ingestCount == 1)
        #expect(box.events.count == 1)
        #expect(box.events.first?.id == event.id)
    }

    @Test("edge: empty window title and nil bundle still report")
    func edgeEmptyTitleReports() async throws {
        let inner = RecordingEventStore()
        let box = IngestBox()
        let store = LoggingEventStore(inner: inner) { event in
            box.events.append(event)
        }
        let observation = Observation(
            timestamp: Date(unixSeconds: 1),
            appName: "Finder",
            bundleID: nil,
            windowTitle: "",
            url: nil,
            idleSeconds: 0
        )

        let event = try await store.ingest(
            observation,
            sessionID: 1,
            phase: .idle,
            pollInterval: 0
        )

        #expect(event.windowTitle == "")
        #expect(event.bundleID == nil)
        #expect(box.events.count == 1)
    }

    @Test("empty events(sessionID) forwards empty array")
    func emptyEventsList() async throws {
        let inner = RecordingEventStore()
        let store = LoggingEventStore(inner: inner) { _ in }
        let events = try await store.events(sessionID: 99)
        #expect(events.isEmpty)
        #expect(await inner.listedSessions == [99])
    }

    @Test("invalid: ingest failure does not call onIngest")
    func invalidIngestDoesNotLog() async {
        let inner = RecordingEventStore()
        await inner.setIngestError(TestStoreError.boom)
        let box = IngestBox()
        let store = LoggingEventStore(inner: inner) { event in
            box.events.append(event)
        }
        let observation = Observation(
            timestamp: Date(unixSeconds: 0),
            appName: "Bad",
            bundleID: nil,
            windowTitle: nil,
            url: nil,
            idleSeconds: 0
        )

        await #expect(throws: TestStoreError.self) {
            try await store.ingest(
                observation,
                sessionID: 1,
                phase: .focus,
                pollInterval: 3
            )
        }
        #expect(box.events.isEmpty)
        #expect(await inner.ingestCount == 0)
    }

    @Test("closeCurrentEvent forwards without calling onIngest")
    func closeDoesNotLog() async throws {
        let inner = RecordingEventStore()
        let box = IngestBox()
        let store = LoggingEventStore(inner: inner) { event in
            box.events.append(event)
        }
        let ended = Date(unixSeconds: 50)
        try await store.closeCurrentEvent(sessionID: 3, at: ended)
        #expect(box.events.isEmpty)
        let closed = await inner.closed
        #expect(closed.count == 1)
        #expect(closed[0].0 == 3)
        #expect(closed[0].1 == ended)
    }

    @Test("setLabel forwards without calling onIngest")
    func setLabelDoesNotLog() async throws {
        let inner = RecordingEventStore()
        let box = IngestBox()
        let store = LoggingEventStore(inner: inner) { event in
            box.events.append(event)
        }
        let observation = Observation(
            timestamp: Date(unixSeconds: 10),
            appName: "Xcode",
            bundleID: "com.apple.dt.Xcode",
            windowTitle: "App.swift",
            url: nil,
            idleSeconds: 0
        )
        let event = try await store.ingest(
            observation,
            sessionID: 1,
            phase: .focus,
            pollInterval: 3
        )
        let eventID = try #require(event.id)
        let labeled = try await store.setLabel(
            eventID: eventID,
            label: .onTask,
            source: .rule
        )
        #expect(labeled.label == .onTask)
        #expect(labeled.labelSource == .rule)
        #expect(box.events.count == 1)
        #expect(await inner.labeled.count == 1)
    }
}

extension RecordingEventStore {
    func setIngestError(_ error: (any Error)?) {
        ingestError = error
    }
}

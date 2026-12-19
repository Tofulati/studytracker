import Foundation
import StudyCore
import StudySignals

struct FakeFrontmost: FrontmostAppProviding, Sendable {
    var info: FrontmostAppInfo?

    func frontmostApp() -> FrontmostAppInfo? { info }
}

final class FakeWindowTitleBox: WindowTitleProviding, @unchecked Sendable {
    var titlesByPID: [Int32: String] = [:]
    private(set) var callCount = 0

    func windowTitle(processID: Int32) -> String? {
        callCount += 1
        return titlesByPID[processID]
    }
}

struct FakeIdle: IdleTimeProviding, Sendable {
    var seconds: TimeInterval?

    func idleSeconds() -> TimeInterval? { seconds }
}

struct FakePermissions: PermissionChecking, Sendable {
    var statuses: [PermissionKind: PermissionStatus] = [:]

    func status(of permission: PermissionKind) -> PermissionStatus {
        statuses[permission] ?? .notDetermined
    }

    func request(_ permission: PermissionKind) async -> PermissionStatus {
        status(of: permission)
    }
}

struct IngestRecord: Sendable {
    var observation: Observation
    var sessionID: Int64
    var phase: Phase
    var pollInterval: TimeInterval
}

enum FakeEventStoreError: Error {
    case notFound
}

actor FakeEventStore: EventStore {
    private(set) var observations: [IngestRecord] = []
    private(set) var closedAt: [Int64: Date] = [:]
    var eventsBySession: [Int64: [Event]] = [:]
    var nextID: Int64 = 1

    func ingest(
        _ observation: Observation,
        sessionID: Int64,
        phase: Phase,
        pollInterval: TimeInterval
    ) async throws -> Event {
        observations.append(
            IngestRecord(
                observation: observation,
                sessionID: sessionID,
                phase: phase,
                pollInterval: pollInterval
            )
        )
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
        closedAt[sessionID] = endedAt
    }

    func events(sessionID: Int64) async throws -> [Event] {
        eventsBySession[sessionID] ?? []
    }

    func setLabel(
        eventID: Int64,
        label: Label,
        source: LabelSource?
    ) async throws -> Event {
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
        throw FakeEventStoreError.notFound
    }

    func observationCount() -> Int { observations.count }

    func lastPhase() -> Phase? { observations.last?.phase }

    func closed(for sessionID: Int64) -> Date? { closedAt[sessionID] }
}

struct ControllableSleep: SleepSignalProviding, Sendable {
    let stream: AsyncStream<Void>
    let continuation: AsyncStream<Void>.Continuation

    init() {
        let pair = AsyncStream.makeStream(of: Void.self)
        stream = pair.stream
        continuation = pair.continuation
    }

    func sleepEvents() -> AsyncStream<Void> { stream }

    func emit() {
        continuation.yield()
    }

    func finish() {
        continuation.finish()
    }
}

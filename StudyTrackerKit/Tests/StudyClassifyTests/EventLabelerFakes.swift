import Foundation
import StudyCore

enum LabelerFakeError: Error {
    case failed
    case notFound
}

actor LabelerSessionStore: SessionStore {
    var sessions: [Int64: Session] = [:]
    var nextID: Int64 = 1
    var lookupShouldThrow = false

    func createSession(
        goal: String,
        startedAt: Date,
        focusMinutes: Int,
        breakMinutes: Int,
        longBreakMinutes: Int
    ) async throws -> Session {
        let id = nextID
        nextID += 1
        let session = Session(
            id: id,
            goal: goal,
            startedAt: startedAt,
            focusMinutes: focusMinutes,
            breakMinutes: breakMinutes,
            longBreakMinutes: longBreakMinutes
        )
        sessions[id] = session
        return session
    }

    func endSession(id: Int64, at endedAt: Date) async throws -> Session {
        throw LabelerFakeError.failed
    }

    func session(id: Int64) async throws -> Session? {
        if lookupShouldThrow {
            throw LabelerFakeError.failed
        }
        return sessions[id]
    }

    func unfinishedSessions() async throws -> [Session] {
        sessions.values.filter(\.isOpen)
    }

    func setCyclesDone(sessionID: Int64, cyclesDone: Int) async throws {}
}

actor MergeEventStore: EventStore {
    var eventsBySession: [Int64: [Event]] = [:]
    var nextID: Int64 = 1
    var setLabelShouldThrow = false
    private(set) var setLabelCount = 0

    func ingest(
        _ observation: Observation,
        sessionID: Int64,
        phase: Phase,
        pollInterval: TimeInterval
    ) async throws -> Event {
        var list = eventsBySession[sessionID] ?? []
        if var latest = list.last,
            latest.appName == observation.appName,
            latest.windowTitle == observation.windowTitle,
            latest.url == observation.url,
            latest.phase == phase
        {
            latest = Event(
                id: latest.id,
                sessionID: latest.sessionID,
                start: latest.start,
                end: observation.timestamp,
                appName: latest.appName,
                bundleID: observation.bundleID ?? latest.bundleID,
                windowTitle: latest.windowTitle,
                url: latest.url,
                phase: latest.phase,
                label: latest.label,
                labelSource: latest.labelSource
            )
            list[list.count - 1] = latest
            eventsBySession[sessionID] = list
            return latest
        }

        let event = Event(
            id: nextID,
            sessionID: sessionID,
            start: observation.timestamp,
            end: observation.timestamp,
            appName: observation.appName,
            bundleID: observation.bundleID,
            windowTitle: observation.windowTitle,
            url: observation.url,
            phase: phase,
            label: .unknown,
            labelSource: nil
        )
        nextID += 1
        list.append(event)
        eventsBySession[sessionID] = list
        return event
    }

    func closeCurrentEvent(sessionID: Int64, at endedAt: Date) async throws {}

    func events(sessionID: Int64) async throws -> [Event] {
        eventsBySession[sessionID] ?? []
    }

    func setLabel(
        eventID: Int64,
        label: Label,
        source: LabelSource?
    ) async throws -> Event {
        setLabelCount += 1
        if setLabelShouldThrow {
            throw LabelerFakeError.failed
        }
        for (sessionID, events) in eventsBySession {
            guard let index = events.firstIndex(where: { $0.id == eventID }) else {
                continue
            }
            var list = events
            let current = list[index]
            if current.labelSource == .user, source != .user {
                return current
            }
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
        throw LabelerFakeError.notFound
    }
}

actor LabelGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var opened = false

    func wait() async {
        if opened { return }
        await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    func open() {
        opened = true
        continuation?.resume()
        continuation = nil
    }
}

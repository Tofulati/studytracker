import Foundation
import StudyCore
import StudySession

actor FakeSessionStore: SessionStore {
    var sessions: [Int64: Session] = [:]
    var nextID: Int64 = 1
    private(set) var cyclesUpdates: [(Int64, Int)] = []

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
            endedAt: nil,
            focusMinutes: focusMinutes,
            breakMinutes: breakMinutes,
            longBreakMinutes: longBreakMinutes,
            cyclesDone: 0
        )
        sessions[id] = session
        return session
    }

    func endSession(id: Int64, at endedAt: Date) async throws -> Session {
        guard var session = sessions[id] else {
            throw FakeStoreError.notFound
        }
        session = Session(
            id: session.id,
            goal: session.goal,
            startedAt: session.startedAt,
            endedAt: endedAt,
            focusMinutes: session.focusMinutes,
            breakMinutes: session.breakMinutes,
            longBreakMinutes: session.longBreakMinutes,
            cyclesDone: session.cyclesDone
        )
        sessions[id] = session
        return session
    }

    func session(id: Int64) async throws -> Session? {
        sessions[id]
    }

    func unfinishedSessions() async throws -> [Session] {
        sessions.values.filter(\.isOpen).sorted { ($0.id ?? 0) < ($1.id ?? 0) }
    }

    func setCyclesDone(sessionID: Int64, cyclesDone: Int) async throws {
        guard var session = sessions[sessionID] else {
            throw FakeStoreError.notFound
        }
        cyclesUpdates.append((sessionID, cyclesDone))
        session = Session(
            id: session.id,
            goal: session.goal,
            startedAt: session.startedAt,
            endedAt: session.endedAt,
            focusMinutes: session.focusMinutes,
            breakMinutes: session.breakMinutes,
            longBreakMinutes: session.longBreakMinutes,
            cyclesDone: cyclesDone
        )
        sessions[sessionID] = session
    }
}

enum FakeStoreError: Error {
    case notFound
}

actor FakeEventStoreForEngine: EventStore {
    var eventsBySession: [Int64: [Event]] = [:]
    private(set) var closedAt: [Int64: Date] = [:]
    var nextID: Int64 = 1

    func ingest(
        _ observation: Observation,
        sessionID: Int64,
        phase: Phase,
        pollInterval: TimeInterval
    ) async throws -> Event {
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
        throw FakeStoreError.notFound
    }

    func seed(sessionID: Int64, events: [Event]) {
        eventsBySession[sessionID] = events
    }
}

final class MutableTimeSource: TimeSource, @unchecked Sendable {
    private let lock = NSLock()
    private var _now: Date

    init(_ now: Date) {
        _now = now
    }

    var now: Date {
        get { lock.withLock { _now } }
        set { lock.withLock { _now = newValue } }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { _now = _now.addingTimeInterval(seconds) }
    }
}

final class MutableIdle: IdleTimeProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var _seconds: TimeInterval

    init(seconds: TimeInterval = 0) {
        _seconds = seconds
    }

    var seconds: TimeInterval {
        get { lock.withLock { _seconds } }
        set { lock.withLock { _seconds = newValue } }
    }

    func idleSeconds() -> TimeInterval? { seconds }
}

actor RecordingCollector: ActivityCollecting {
    private(set) var runCount = 0
    private(set) var lastSessionID: Int64?
    private(set) var lastPhases: [Phase] = []

    /// Runs until the surrounding task is cancelled (matches real collector lifecycle).
    func run(sessionID: Int64, activePhase: @escaping @Sendable () -> Phase) async {
        runCount += 1
        lastSessionID = sessionID
        lastPhases.append(activePhase())
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

actor RecordingNotifier: UserNotifying {
    private(set) var notes: [(String, String)] = []

    func notify(title: String, body: String) async {
        notes.append((title, body))
    }
}

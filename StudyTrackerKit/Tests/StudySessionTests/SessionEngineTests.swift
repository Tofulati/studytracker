import Foundation
import StudyCore
import StudySession
import Testing

@Suite("SessionEngine typical")
struct SessionEngineTypicalTests {
    private var t0: Date { Date(timeIntervalSince1970: 2_000_000_000) }

    @Test("start creates session, enters focus, starts collector")
    func startSession() async throws {
        let sessions = FakeSessionStore()
        let events = FakeEventStoreForEngine()
        let time = MutableTimeSource(t0)
        let idle = MutableIdle(seconds: 0)
        let collector = RecordingCollector()
        let notifier = RecordingNotifier()
        let engine = SessionEngine(
            sessions: sessions,
            events: events,
            timeSource: time,
            idleTime: idle,
            collector: collector,
            notifier: notifier,
            idleThreshold: 120,
            pomodoroConfig: Pomodoro.Config(
                focusDuration: 25,
                shortBreakDuration: 5,
                longBreakDuration: 15
            )
        )

        let snap = try await engine.startSession(
            goal: "Review B-trees",
            timing: SessionTimingSettings(
                focusSeconds: 60, breakSeconds: 60, longBreakSeconds: 60, idleSeconds: 120)
        )
        #expect(snap.goal == "Review B-trees")
        #expect(snap.sessionID != nil)
        #expect(snap.collectorPhase == .focus)
        #expect(snap.remaining == 60)
        guard case .focus = snap.pomodoroState else {
            Issue.record("expected focus")
            return
        }
        // Collector runs in a child task; wait briefly for it to enter `run`.
        var runs = 0
        for _ in 0..<50 {
            runs = await collector.runCount
            if runs == 1 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(runs == 1)
        #expect(await collector.lastSessionID == snap.sessionID)

        _ = try await engine.endSession()
    }

    @Test("tick at focus end notifies and stamps break; persists cycles")
    func tickCompletesFocus() async throws {
        let sessions = FakeSessionStore()
        let events = FakeEventStoreForEngine()
        let time = MutableTimeSource(t0)
        let collector = RecordingCollector()
        let notifier = RecordingNotifier()
        let engine = makeEngine(
            .init(
                sessions: sessions,
                events: events,
                time: time,
                idle: MutableIdle(),
                collector: collector,
                notifier: notifier
            )
        )

        let snap0 = try await engine.startSession(
            goal: "lab",
            timing: SessionTimingSettings(
                focusSeconds: 60, breakSeconds: 60, longBreakSeconds: 60, idleSeconds: 120)
        )
        #expect(snap0.remaining == 60)

        time.advance(by: 60)
        let snap1 = try await engine.tick()
        #expect(snap1.cyclesDone == 1)
        guard case .shortBreak = snap1.pomodoroState else {
            Issue.record("expected short break")
            return
        }
        #expect(snap1.collectorPhase == .break)
        let notes = await notifier.notes
        #expect(notes.contains { $0.0 == "Focus complete" })
        let updates = await sessions.cyclesUpdates
        #expect(updates.last?.1 == 1)

        _ = try await engine.endSession()
    }

    @Test("pause then resume clears pending decision")
    func pauseResume() async throws {
        let collector = RecordingCollector()
        let time = MutableTimeSource(t0)
        let engine = makeEngine(
            .init(
                sessions: FakeSessionStore(),
                events: FakeEventStoreForEngine(),
                time: time,
                idle: MutableIdle(),
                collector: collector,
                notifier: RecordingNotifier()
            )
        )
        _ = try await engine.startSession(
            goal: "g",
            timing: SessionTimingSettings(
                focusSeconds: 60, breakSeconds: 60, longBreakSeconds: 60, idleSeconds: 120))
        time.advance(by: 10)
        let paused = try await engine.pause()
        guard case .paused(let from, let remaining) = paused.pomodoroState else {
            Issue.record("expected paused")
            return
        }
        #expect(from == .focus)
        #expect(remaining == 50)

        let resumed = try await engine.resume()
        guard case .focus = resumed.pomodoroState else {
            Issue.record("expected focus after resume")
            return
        }
        #expect(resumed.pendingDecision == .none)

        _ = try await engine.endSession()
    }
}

@Suite("SessionEngine edge")
struct SessionEngineEdgeTests {
    private var t0: Date { Date(timeIntervalSince1970: 2_000_000_000) }

    @Test("idle past threshold auto-pauses and sets idleReturn")
    func idleAutoPause() async throws {
        let collector = RecordingCollector()
        let idle = MutableIdle(seconds: 0)
        let time = MutableTimeSource(t0)
        let engine = makeEngine(
            .init(
                sessions: FakeSessionStore(),
                events: FakeEventStoreForEngine(),
                time: time,
                idle: idle,
                collector: collector,
                notifier: RecordingNotifier(),
                idleThreshold: 30
            )
        )
        _ = try await engine.startSession(
            goal: "g",
            timing: SessionTimingSettings(
                focusSeconds: 60, breakSeconds: 60, longBreakSeconds: 60, idleSeconds: 30))
        idle.seconds = 30
        let snap = try await engine.tick()
        guard case .paused = snap.pomodoroState else {
            Issue.record("expected paused after idle")
            return
        }
        #expect(snap.pendingDecision == .idleReturn)

        _ = try await engine.endSession()
    }

    @Test("willSleep closes event and pauses; didWake asks before resume")
    func sleepWake() async throws {
        let collector = RecordingCollector()
        let events = FakeEventStoreForEngine()
        let time = MutableTimeSource(t0)
        let engine = makeEngine(
            .init(
                sessions: FakeSessionStore(),
                events: events,
                time: time,
                idle: MutableIdle(),
                collector: collector,
                notifier: RecordingNotifier()
            )
        )
        let started = try await engine.startSession(
            goal: "g",
            timing: SessionTimingSettings(
                focusSeconds: 60, breakSeconds: 60, longBreakSeconds: 60, idleSeconds: 120)
        )
        let id = try #require(started.sessionID)

        _ = try await engine.handleWillSleep()
        #expect(await events.closedAt[id] == time.now)
        let afterSleep = await engine.snapshot()
        guard case .paused = afterSleep.pomodoroState else {
            Issue.record("paused on sleep")
            return
        }

        let afterWake = try await engine.handleDidWake()
        #expect(afterWake.pendingDecision == .afterWake)

        _ = try await engine.endSession()
    }

    @Test("closeUnfinishedSessions uses last event end time")
    func crashRecovery() async throws {
        let sessions = FakeSessionStore()
        let events = FakeEventStoreForEngine()
        let open = try await sessions.createSession(
            goal: "orphan",
            startedAt: t0,
            focusMinutes: 25,
            breakMinutes: 5,
            longBreakMinutes: 15
        )
        let id = try #require(open.id)
        await events.seed(
            sessionID: id,
            events: [
                Event(
                    id: 1,
                    sessionID: id,
                    start: t0,
                    end: t0.addingTimeInterval(40),
                    appName: "Xcode",
                    bundleID: nil,
                    windowTitle: nil,
                    url: nil,
                    phase: .focus
                )
            ]
        )

        let engine = makeEngine(
            .init(
                sessions: sessions,
                events: events,
                time: MutableTimeSource(t0.addingTimeInterval(1000)),
                idle: MutableIdle(),
                collector: RecordingCollector(),
                notifier: RecordingNotifier()
            )
        )
        let closed = try await engine.closeUnfinishedSessions()
        #expect(closed.count == 1)
        #expect(closed[0].endedAt == t0.addingTimeInterval(40))
        #expect(try await sessions.unfinishedSessions().isEmpty)
    }
}

@Suite("SessionEngine empty and invalid")
struct SessionEngineEmptyInvalidTests {
    private var t0: Date { Date(timeIntervalSince1970: 2_000_000_000) }

    @Test("empty: tick with no session is a no-op snapshot")
    func tickWhenIdle() async throws {
        let engine = makeEngine(
            .init(
                sessions: FakeSessionStore(),
                events: FakeEventStoreForEngine(),
                time: MutableTimeSource(t0),
                idle: MutableIdle(),
                collector: RecordingCollector(),
                notifier: RecordingNotifier()
            )
        )
        let snap = try await engine.tick()
        #expect(snap.sessionID == nil)
        #expect(snap.pomodoroState == .idle)
    }

    @Test("invalid: pause without session throws")
    func pauseWithoutSession() async throws {
        let engine = makeEngine(
            .init(
                sessions: FakeSessionStore(),
                events: FakeEventStoreForEngine(),
                time: MutableTimeSource(t0),
                idle: MutableIdle(),
                collector: RecordingCollector(),
                notifier: RecordingNotifier()
            )
        )
        await #expect(throws: SessionEngine.EngineError.noActiveSession) {
            try await engine.pause()
        }
    }

    @Test("invalid: second start throws sessionAlreadyActive")
    func doubleStart() async throws {
        let collector = RecordingCollector()
        let engine = makeEngine(
            .init(
                sessions: FakeSessionStore(),
                events: FakeEventStoreForEngine(),
                time: MutableTimeSource(t0),
                idle: MutableIdle(),
                collector: collector,
                notifier: RecordingNotifier()
            )
        )
        let short = SessionTimingSettings(
            focusSeconds: 60, breakSeconds: 60, longBreakSeconds: 60, idleSeconds: 120)
        _ = try await engine.startSession(goal: "a", timing: short)
        await #expect(throws: SessionEngine.EngineError.sessionAlreadyActive) {
            try await engine.startSession(goal: "b", timing: short)
        }
        _ = try await engine.endSession()
    }

    @Test("skip from focus notifies break and increments cycles")
    func skipFocus() async throws {
        let sessions = FakeSessionStore()
        let collector = RecordingCollector()
        let notifier = RecordingNotifier()
        let engine = makeEngine(
            .init(
                sessions: sessions,
                events: FakeEventStoreForEngine(),
                time: MutableTimeSource(t0),
                idle: MutableIdle(),
                collector: collector,
                notifier: notifier
            )
        )
        _ = try await engine.startSession(
            goal: "g",
            timing: SessionTimingSettings(
                focusSeconds: 60, breakSeconds: 60, longBreakSeconds: 60, idleSeconds: 120))
        let snap = try await engine.skip()
        #expect(snap.cyclesDone == 1)
        guard case .shortBreak = snap.pomodoroState else {
            Issue.record("short break after skip")
            return
        }
        #expect(await notifier.notes.isEmpty == false)

        _ = try await engine.endSession()
    }
}

private struct EngineTestDeps {
    var sessions: FakeSessionStore
    var events: FakeEventStoreForEngine
    var time: MutableTimeSource
    var idle: MutableIdle
    var collector: RecordingCollector
    var notifier: RecordingNotifier
    var idleThreshold: TimeInterval = 120
}

private func makeEngine(_ deps: EngineTestDeps) -> SessionEngine {
    SessionEngine(
        sessions: deps.sessions,
        events: deps.events,
        timeSource: deps.time,
        idleTime: deps.idle,
        collector: deps.collector,
        notifier: deps.notifier,
        idleThreshold: deps.idleThreshold,
        pomodoroConfig: Pomodoro.Config(
            focusDuration: 60,
            shortBreakDuration: 5,
            longBreakDuration: 15
        )
    )
}

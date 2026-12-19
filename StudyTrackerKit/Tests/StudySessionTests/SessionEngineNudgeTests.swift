import Foundation
import StudyCore
import StudySession
import Testing

@Suite("SessionEngine nudges")
struct SessionEngineNudgeTests {
    private var t0: Date { Date(timeIntervalSince1970: 2_000_000_000) }

    @Test("typical off-task focus past grace posts one nudge")
    func typicalGraceNudge() async throws {
        let wired = try await startFocus()
        try await seedOffTask(wired, start: t0, end: t0)
        _ = try await wired.engine.tick()
        wired.time.advance(by: 30)
        try await extendCurrent(wired, end: t0.addingTimeInterval(30))
        _ = try await wired.engine.tick()

        let notes = await wired.notifier.notes
        #expect(notes.contains { $0.0 == "Back to your goal?" })
        #expect(notes.contains { $0.1.contains("YouTube") })

        _ = try await wired.engine.endSession()
    }

    @Test("typical 90s accumulation nudges even if the current stretch is short")
    func accumulationNudge() async throws {
        let wired = try await startFocus(focusSeconds: 180)
        let sessionID = try #require(await wired.engine.snapshot().sessionID)
        await wired.events.seed(
            sessionID: sessionID,
            events: [
                offTaskEvent(
                    id: 1, sessionID: sessionID, start: t0, end: t0.addingTimeInterval(40)),
                onTaskEvent(
                    id: 2,
                    sessionID: sessionID,
                    start: t0.addingTimeInterval(40),
                    end: t0.addingTimeInterval(50)
                ),
                offTaskEvent(
                    id: 3,
                    sessionID: sessionID,
                    start: t0.addingTimeInterval(50),
                    end: t0.addingTimeInterval(100)
                ),
            ]
        )
        wired.time.advance(by: 100)
        _ = try await wired.engine.tick()

        let notes = await wired.notifier.notes
        #expect(notes.contains { $0.0 == "Back to your goal?" })

        _ = try await wired.engine.endSession()
    }

    @Test("edge glance under grace does not nudge")
    func glanceDoesNotNudge() async throws {
        let wired = try await startFocus()
        try await seedOffTask(wired, start: t0, end: t0)
        _ = try await wired.engine.tick()
        wired.time.advance(by: 10)
        try await seedOnTask(wired, start: t0.addingTimeInterval(10))
        _ = try await wired.engine.tick()

        let notes = await wired.notifier.notes
        #expect(notes.contains { $0.0 == "Back to your goal?" } == false)

        _ = try await wired.engine.endSession()
    }

    @Test("edge break does not nudge even after grace")
    func breakDoesNotNudge() async throws {
        let wired = try await startFocus()
        _ = try await wired.engine.skip()
        try await seedOffTask(
            wired, start: t0, end: t0.addingTimeInterval(40), phase: .break)
        wired.time.advance(by: 40)
        _ = try await wired.engine.tick()

        let notes = await wired.notifier.notes
        #expect(notes.contains { $0.0 == "Back to your goal?" } == false)

        _ = try await wired.engine.endSession()
    }

    @Test("edge pause does not nudge")
    func pauseDoesNotNudge() async throws {
        let wired = try await startFocus()
        try await seedOffTask(wired, start: t0, end: t0)
        _ = try await wired.engine.tick()
        _ = try await wired.engine.pause()
        wired.time.advance(by: 40)
        try await extendCurrent(wired, end: t0.addingTimeInterval(40))
        _ = try await wired.engine.tick()

        let notes = await wired.notifier.notes
        #expect(notes.contains { $0.0 == "Back to your goal?" } == false)

        _ = try await wired.engine.endSession()
    }

    @Test("empty event list does not nudge")
    func emptyEvents() async throws {
        let wired = try await startFocus()
        wired.time.advance(by: 40)
        _ = try await wired.engine.tick()
        let notes = await wired.notifier.notes
        #expect(notes.contains { $0.0 == "Back to your goal?" } == false)
        _ = try await wired.engine.endSession()
    }

    @Test("invalid unknown label does not nudge")
    func unknownDoesNotNudge() async throws {
        let wired = try await startFocus()
        let sessionID = try #require(await wired.engine.snapshot().sessionID)
        await wired.events.seed(
            sessionID: sessionID,
            events: [
                Event(
                    id: 1,
                    sessionID: sessionID,
                    start: t0,
                    end: t0.addingTimeInterval(40),
                    appName: "Safari",
                    bundleID: "com.apple.Safari",
                    windowTitle: "YouTube",
                    url: nil,
                    phase: .focus,
                    label: .unknown,
                    labelSource: nil
                )
            ]
        )
        _ = try await wired.engine.tick()
        wired.time.advance(by: 40)
        _ = try await wired.engine.tick()
        let notes = await wired.notifier.notes
        #expect(notes.contains { $0.0 == "Back to your goal?" } == false)
        _ = try await wired.engine.endSession()
    }

    private struct Wired {
        var engine: SessionEngine
        var events: FakeEventStoreForEngine
        var time: MutableTimeSource
        var notifier: RecordingNotifier
    }

    private func startFocus(focusSeconds: Int = 180) async throws -> Wired {
        let events = FakeEventStoreForEngine()
        let time = MutableTimeSource(t0)
        let notifier = RecordingNotifier()
        let engine = SessionEngine(
            sessions: FakeSessionStore(),
            events: events,
            timeSource: time,
            idleTime: MutableIdle(),
            collector: RecordingCollector(),
            notifier: notifier
        )
        _ = try await engine.startSession(
            goal: "Review B-tree indexing",
            timing: SessionTimingSettings(
                focusSeconds: focusSeconds,
                breakSeconds: 60,
                longBreakSeconds: 60,
                idleSeconds: 120
            )
        )
        return Wired(engine: engine, events: events, time: time, notifier: notifier)
    }

    private func seedOffTask(
        _ wired: Wired,
        start: Date,
        end: Date,
        phase: Phase = .focus
    ) async throws {
        let sessionID = try #require(await wired.engine.snapshot().sessionID)
        await wired.events.seed(
            sessionID: sessionID,
            events: [
                offTaskEvent(
                    id: 1, sessionID: sessionID, start: start, end: end, phase: phase)
            ]
        )
    }

    private func seedOnTask(_ wired: Wired, start: Date) async throws {
        let sessionID = try #require(await wired.engine.snapshot().sessionID)
        var events = try await wired.events.events(sessionID: sessionID)
        events.append(
            onTaskEvent(id: 2, sessionID: sessionID, start: start, end: start)
        )
        await wired.events.seed(sessionID: sessionID, events: events)
    }

    private func extendCurrent(_ wired: Wired, end: Date) async throws {
        let sessionID = try #require(await wired.engine.snapshot().sessionID)
        var events = try await wired.events.events(sessionID: sessionID)
        guard var last = events.last else { return }
        last = Event(
            id: last.id,
            sessionID: last.sessionID,
            start: last.start,
            end: end,
            appName: last.appName,
            bundleID: last.bundleID,
            windowTitle: last.windowTitle,
            url: last.url,
            phase: last.phase,
            label: last.label,
            labelSource: last.labelSource
        )
        events[events.count - 1] = last
        await wired.events.seed(sessionID: sessionID, events: events)
    }

    private func offTaskEvent(
        id: Int64,
        sessionID: Int64,
        start: Date,
        end: Date,
        phase: Phase = .focus
    ) -> Event {
        Event(
            id: id,
            sessionID: sessionID,
            start: start,
            end: end,
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "YouTube",
            url: nil,
            phase: phase,
            label: .offTask,
            labelSource: .llm
        )
    }

    private func onTaskEvent(
        id: Int64,
        sessionID: Int64,
        start: Date,
        end: Date
    ) -> Event {
        Event(
            id: id,
            sessionID: sessionID,
            start: start,
            end: end,
            appName: "Xcode",
            bundleID: "com.apple.dt.Xcode",
            windowTitle: "StudyTracker",
            url: nil,
            phase: .focus,
            label: .onTask,
            labelSource: .rule
        )
    }
}

import Foundation
import StudyCore
import StudySession
import Testing

@Suite("Session pipeline end to end")
struct SessionPipelineE2ETests {
    private let timing = SessionTimingSettings(
        focusSeconds: 60,
        breakSeconds: 30,
        longBreakSeconds: 45,
        idleSeconds: 120
    )

    @Test("typical start collects Xcode, labels it, and ends the session")
    func typicalSessionPipeline() async throws {
        let env = try await makePipelineEnv()
        let started = try await env.engine.startSession(
            goal: "Review B-tree indexing",
            timing: timing
        )
        let sessionID = try #require(started.sessionID)
        _ = try await waitForEventCount(env.labeler, sessionID: sessionID, count: 1)
        await env.labeler.waitForPendingLabels()

        let stored = try await env.labeler.events(sessionID: sessionID)
        #expect(stored.first?.appName == "Xcode")
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .rule)

        let ended = try await env.engine.endSession()
        #expect(ended.isSessionActive == false)
        let session = try await env.sessions.session(id: sessionID)
        #expect(session?.isOpen == false)
    }

    @Test("typical app switch during a session labels Safari through the stub client")
    func sessionSwitchLabelsSafari() async throws {
        let env = try await makePipelineEnv(
            replies: [.text(#"{"label":"off_task","confidence":0.93}"#)]
        )
        let started = try await env.engine.startSession(
            goal: "Review B-tree indexing",
            timing: timing
        )
        let sessionID = try #require(started.sessionID)
        _ = try await waitForEventCount(env.labeler, sessionID: sessionID, count: 1)
        await env.labeler.waitForPendingLabels()

        env.frontmost.set(
            FrontmostAppInfo(appName: "Safari", bundleID: "com.apple.Safari", processID: 7)
        )
        env.titles.set(processID: 7, title: "YouTube")
        env.time.advance(by: StudyDefaults.pollInterval)
        await env.clock.advance(by: .seconds(StudyDefaults.pollInterval))
        _ = try await waitForEventCount(env.labeler, sessionID: sessionID, count: 2)
        await env.labeler.waitForPendingLabels()

        let stored = try await env.labeler.events(sessionID: sessionID)
        #expect(stored.count == 2)
        #expect(stored[1].appName == "Safari")
        #expect(stored[1].label == .offTask)
        #expect(stored[1].labelSource == .llm)

        _ = try await env.engine.endSession()
    }

    @Test("edge stub Ollama failure still labels Xcode and leaves Safari unknown")
    func ollamaDownDoesNotStopCollection() async throws {
        let env = try await makePipelineEnv(replies: [.error])
        let started = try await env.engine.startSession(
            goal: "Review B-tree indexing",
            timing: timing
        )
        let sessionID = try #require(started.sessionID)
        _ = try await waitForEventCount(env.labeler, sessionID: sessionID, count: 1)
        await env.labeler.waitForPendingLabels()

        env.frontmost.set(
            FrontmostAppInfo(appName: "Safari", bundleID: "com.apple.Safari", processID: 7)
        )
        env.titles.set(processID: 7, title: "Start Page")
        env.time.advance(by: StudyDefaults.pollInterval)
        await env.clock.advance(by: .seconds(StudyDefaults.pollInterval))
        _ = try await waitForEventCount(env.labeler, sessionID: sessionID, count: 2)
        await env.labeler.waitForPendingLabels()

        let stored = try await env.labeler.events(sessionID: sessionID)
        #expect(stored[0].label == .onTask)
        #expect(stored[0].labelSource == .rule)
        #expect(stored[1].appName == "Safari")
        #expect(stored[1].label == .unknown)
        #expect(stored[1].labelSource == nil)
        #expect(await env.engine.snapshot().isSessionActive)

        _ = try await env.engine.endSession()
    }

    @Test("edge second identical poll extends the open event")
    func mergeDuringSession() async throws {
        let env = try await makePipelineEnv()
        let started = try await env.engine.startSession(
            goal: "Review B-tree indexing",
            timing: timing
        )
        let sessionID = try #require(started.sessionID)
        _ = try await waitForEventCount(env.labeler, sessionID: sessionID, count: 1)

        env.time.advance(by: StudyDefaults.pollInterval)
        await env.clock.advance(by: .seconds(StudyDefaults.pollInterval))
        for _ in 0..<400 {
            let events = try await env.labeler.events(sessionID: sessionID)
            if events.first?.end != events.first?.start {
                break
            }
            await Task.yield()
        }
        await env.labeler.waitForPendingLabels()

        let stored = try await env.labeler.events(sessionID: sessionID)
        #expect(stored.count == 1)
        #expect(stored.first?.duration ?? 0 >= StudyDefaults.pollInterval)
        #expect(stored.first?.labelSource == .rule)

        _ = try await env.engine.endSession()
    }

    @Test("empty goal still starts a session and labels a rule match")
    func emptyGoalSession() async throws {
        let env = try await makePipelineEnv()
        let started = try await env.engine.startSession(goal: "", timing: timing)
        let sessionID = try #require(started.sessionID)
        _ = try await waitForEventCount(env.labeler, sessionID: sessionID, count: 1)
        await env.labeler.waitForPendingLabels()

        let stored = try await env.labeler.events(sessionID: sessionID)
        #expect(started.goal == "")
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .rule)

        _ = try await env.engine.endSession()
    }

    @Test("typical off-task Safari past grace posts a nudge")
    func offTaskNudgeAfterGrace() async throws {
        let env = try await makePipelineEnv(
            replies: [.text(#"{"label":"off_task","confidence":0.93}"#)]
        )
        let started = try await env.engine.startSession(
            goal: "Review B-tree indexing",
            timing: SessionTimingSettings(
                focusSeconds: 180,
                breakSeconds: 30,
                longBreakSeconds: 45,
                idleSeconds: 120
            )
        )
        let sessionID = try #require(started.sessionID)
        _ = try await waitForEventCount(env.labeler, sessionID: sessionID, count: 1)
        await env.labeler.waitForPendingLabels()

        env.frontmost.set(
            FrontmostAppInfo(appName: "Safari", bundleID: "com.apple.Safari", processID: 7)
        )
        env.titles.set(processID: 7, title: "YouTube")
        env.time.advance(by: StudyDefaults.pollInterval)
        await env.clock.advance(by: .seconds(StudyDefaults.pollInterval))
        _ = try await waitForEventCount(env.labeler, sessionID: sessionID, count: 2)
        await env.labeler.waitForPendingLabels()

        _ = try await env.engine.tick()
        env.time.advance(by: StudyDefaults.nudgeGrace)
        _ = try await env.engine.tick()

        let notes = await env.notifier.notes
        #expect(notes.contains { $0.0 == "Back to your goal?" })
        #expect(notes.contains { $0.1.contains("YouTube") })

        _ = try await env.engine.endSession()
    }

    @Test("invalid second start is rejected while the pipeline is running")
    func secondStartRejected() async throws {
        let env = try await makePipelineEnv()
        _ = try await env.engine.startSession(
            goal: "Review B-tree indexing",
            timing: timing
        )
        await #expect(throws: SessionEngine.EngineError.sessionAlreadyActive) {
            try await env.engine.startSession(goal: "another goal", timing: timing)
        }
        _ = try await env.engine.endSession()
    }
}

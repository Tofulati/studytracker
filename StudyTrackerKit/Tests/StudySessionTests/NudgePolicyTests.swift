import Foundation
import StudyCore
import StudySession
import Testing

@Suite("NudgePolicy typical")
struct NudgePolicyTypicalTests {
    private var t0: Date { Date(unixSeconds: 2_000_000_000) }

    @Test("typical continuous off-task past grace fires one nudge")
    func continuousGrace() {
        var policy = NudgePolicy()
        #expect(policy.evaluate(offTaskSample(at: t0)).isEmpty)
        #expect(policy.evaluate(offTaskSample(at: t0.addingTimeInterval(29))).isEmpty)
        let effects = policy.evaluate(offTaskSample(at: t0.addingTimeInterval(30)))
        #expect(effects.count == 1)
        guard case .nudge(let title, let body) = effects[0] else {
            Issue.record("expected nudge")
            return
        }
        #expect(title == "Back to your goal?")
        #expect(body.contains("reddit.com"))
        #expect(body.contains("Review B-tree indexing"))
    }

    @Test("typical accumulation fires when interval off-task reaches 90s")
    func accumulationThreshold() {
        var policy = NudgePolicy()
        var sample = offTaskSample(at: t0)
        sample.intervalOffTaskSeconds = 89
        #expect(policy.evaluate(sample).isEmpty)
        sample.now = t0.addingTimeInterval(5)
        sample.intervalOffTaskSeconds = 90
        #expect(policy.evaluate(sample).count == 1)
    }

    @Test("typical cooldown blocks a second nudge for 120s")
    func cooldown() {
        var policy = NudgePolicy()
        _ = policy.evaluate(offTaskSample(at: t0))
        #expect(policy.evaluate(offTaskSample(at: t0.addingTimeInterval(30))).count == 1)
        #expect(policy.evaluate(offTaskSample(at: t0.addingTimeInterval(149))).isEmpty)
        #expect(policy.evaluate(offTaskSample(at: t0.addingTimeInterval(150))).count == 1)
    }
}

@Suite("NudgePolicy edge empty invalid")
struct NudgePolicyEdgeTests {
    private var t0: Date { Date(unixSeconds: 2_000_000_000) }

    @Test("edge glance under grace then on-task does not nudge")
    func glanceResetsContinuous() {
        var policy = NudgePolicy()
        _ = policy.evaluate(offTaskSample(at: t0))
        _ = policy.evaluate(offTaskSample(at: t0.addingTimeInterval(10)))
        var onTask = offTaskSample(at: t0.addingTimeInterval(11))
        onTask.currentLabel = .onTask
        #expect(policy.evaluate(onTask).isEmpty)
        #expect(policy.evaluate(offTaskSample(at: t0.addingTimeInterval(12))).isEmpty)
        #expect(policy.evaluate(offTaskSample(at: t0.addingTimeInterval(41))).isEmpty)
        #expect(policy.evaluate(offTaskSample(at: t0.addingTimeInterval(42))).count == 1)
    }

    @Test("edge unknown and nil labels never start a nudge")
    func unknownDoesNotNudge() {
        var policy = NudgePolicy()
        var sample = offTaskSample(at: t0)
        sample.currentLabel = .unknown
        #expect(policy.evaluate(sample).isEmpty)
        sample.now = t0.addingTimeInterval(40)
        sample.currentLabel = nil
        #expect(policy.evaluate(sample).isEmpty)
    }

    @Test("edge breaks pauses and idle never nudge")
    func disallowedPhases() {
        var policy = NudgePolicy()
        var sample = offTaskSample(at: t0)
        sample.allowsNudges = false
        #expect(policy.evaluate(sample).isEmpty)
        sample.now = t0.addingTimeInterval(40)
        #expect(policy.evaluate(sample).isEmpty)
    }

    @Test("empty goal and empty activity still produce a short body")
    func emptyCopy() {
        var policy = NudgePolicy()
        var sample = offTaskSample(at: t0)
        sample.goal = ""
        sample.activityName = ""
        _ = policy.evaluate(sample)
        sample.now = t0.addingTimeInterval(30)
        let effects = policy.evaluate(sample)
        guard case .nudge(_, let body) = effects.first else {
            Issue.record("expected nudge")
            return
        }
        #expect(body.contains("another app"))
        #expect(body.contains("your session"))
    }

    @Test("empty event list accumulates to zero")
    func emptyEvents() {
        #expect(
            NudgePolicy.intervalOffTaskSeconds(events: [], intervalStartedAt: t0) == 0
        )
    }

    @Test("invalid negative event span is ignored")
    func negativeSpanIgnored() {
        let event = Event(
            id: 1,
            sessionID: 1,
            start: t0.addingTimeInterval(10),
            end: t0,
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "YouTube",
            url: nil,
            phase: .focus,
            label: .offTask,
            labelSource: .rule
        )
        #expect(
            NudgePolicy.intervalOffTaskSeconds(events: [event], intervalStartedAt: t0) == 0
        )
    }

    @Test("interval sum counts focus off-task time and clips to the interval start")
    func intervalSum() {
        let events = intervalSumEvents(t0: t0)
        let total = NudgePolicy.intervalOffTaskSeconds(
            events: events,
            intervalStartedAt: t0
        )
        #expect(total == 40)
        #expect(NudgePolicy.activityName(for: events[0]) == "reddit.com")
        #expect(NudgePolicy.activityName(for: events[2]) == "YouTube")
        #expect(NudgePolicy.activityName(for: events[1]) == "StudyTracker")
    }
}

private func intervalSumEvents(t0: Date) -> [Event] {
    [
        clippingOffTask(t0: t0),
        onTaskXcode(t0: t0),
        laterOffTask(t0: t0),
        breakOffTask(t0: t0),
    ]
}

private func clippingOffTask(t0: Date) -> Event {
    Event(
        id: 1,
        sessionID: 1,
        start: t0.addingTimeInterval(-20),
        end: t0.addingTimeInterval(10),
        appName: "Safari",
        bundleID: "com.apple.Safari",
        windowTitle: nil,
        url: "https://reddit.com/r/swift",
        phase: .focus,
        label: .offTask,
        labelSource: .llm
    )
}

private func onTaskXcode(t0: Date) -> Event {
    Event(
        id: 2,
        sessionID: 1,
        start: t0.addingTimeInterval(10),
        end: t0.addingTimeInterval(40),
        appName: "Xcode",
        bundleID: "com.apple.dt.Xcode",
        windowTitle: "StudyTracker",
        url: nil,
        phase: .focus,
        label: .onTask,
        labelSource: .rule
    )
}

private func laterOffTask(t0: Date) -> Event {
    Event(
        id: 3,
        sessionID: 1,
        start: t0.addingTimeInterval(40),
        end: t0.addingTimeInterval(70),
        appName: "Safari",
        bundleID: "com.apple.Safari",
        windowTitle: "YouTube",
        url: nil,
        phase: .focus,
        label: .offTask,
        labelSource: .llm
    )
}

private func breakOffTask(t0: Date) -> Event {
    Event(
        id: 4,
        sessionID: 1,
        start: t0.addingTimeInterval(70),
        end: t0.addingTimeInterval(100),
        appName: "Safari",
        bundleID: "com.apple.Safari",
        windowTitle: "YouTube",
        url: nil,
        phase: .break,
        label: .offTask,
        labelSource: .llm
    )
}

private func offTaskSample(at now: Date) -> NudgePolicy.Sample {
    NudgePolicy.Sample(
        now: now,
        allowsNudges: true,
        currentLabel: .offTask,
        activityName: "reddit.com",
        intervalOffTaskSeconds: 10,
        goal: "Review B-tree indexing"
    )
}

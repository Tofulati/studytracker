import Foundation
import StudyClassify
import StudyCore
import Testing

@Suite("EventLabeler")
struct EventLabelerTests {
    @Test("typical ingest returns unknown then stores a rule label")
    func typicalRuleLabel() async throws {
        let env = try await makeLabelerEnv(replies: [])
        let opened = try await env.labeler.ingest(
            xcodeObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        #expect(opened.label == .unknown)
        #expect(opened.labelSource == nil)

        await env.labeler.waitForPendingLabels()
        let stored = try await env.labeler.events(sessionID: env.sessionID)
        #expect(stored.count == 1)
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .rule)
        #expect(await env.client.chatCalls == 0)
    }

    @Test("merge extends the same event without a second classification")
    func mergeDoesNotRelabel() async throws {
        let env = try await makeLabelerEnv(replies: [])
        let first = try await env.labeler.ingest(
            xcodeObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        let second = try await env.labeler.ingest(
            xcodeObservation(at: 13),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        #expect(second.id == first.id)
        #expect(second.end == Date(unixSeconds: 13))
        let stored = try await env.labeler.events(sessionID: env.sessionID)
        #expect(stored.count == 1)
        #expect(stored.first?.label == .onTask)
        #expect(await env.events.setLabelCount == 1)
    }

    @Test("ingest returns before a slow LLM reply")
    func ingestDoesNotWaitForLLM() async throws {
        let env = try await makeLabelerEnv(
            replies: [.text(#"{"label":"off_task","confidence":0.9}"#)]
        )
        let gate = LabelGate()
        await env.client.setOnChat {
            await gate.wait()
        }

        let opened = try await env.labeler.ingest(
            safariObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        #expect(opened.label == .unknown)
        #expect(opened.labelSource == nil)

        await gate.open()
        await env.labeler.waitForPendingLabels()
        let stored = try await env.labeler.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .offTask)
        #expect(stored.first?.labelSource == .llm)
    }

    @Test("Ollama failure leaves the event unknown")
    func ollamaDown() async throws {
        let env = try await makeLabelerEnv(replies: [.error(.unavailable)])
        _ = try await env.labeler.ingest(
            safariObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        let stored = try await env.labeler.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .unknown)
        #expect(stored.first?.labelSource == nil)
    }

    @Test("empty window title and URL still classify")
    func emptyFields() async throws {
        let env = try await makeLabelerEnv(
            replies: [.text(#"{"label":"on_task","confidence":0.8}"#)]
        )
        _ = try await env.labeler.ingest(
            Observation(
                timestamp: Date(unixSeconds: 10),
                appName: "Safari",
                bundleID: "com.apple.Safari",
                windowTitle: "",
                url: nil,
                idleSeconds: 0
            ),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        let stored = try await env.labeler.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .llm)
    }

    @Test("missing session leaves the event unknown")
    func missingSession() async throws {
        let env = try await makeLabelerEnv(replies: [])
        _ = try await env.labeler.ingest(
            xcodeObservation(at: 10),
            sessionID: 99,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        let stored = try await env.labeler.events(sessionID: 99)
        #expect(stored.first?.label == .unknown)
        #expect(stored.first?.labelSource == nil)
        #expect(await env.events.setLabelCount == 0)
    }

    @Test("session lookup failure leaves the event unknown")
    func sessionLookupThrows() async throws {
        let env = try await makeLabelerEnv(replies: [])
        await env.sessions.setLookupShouldThrow(true)
        _ = try await env.labeler.ingest(
            xcodeObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        let stored = try await env.labeler.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .unknown)
        #expect(await env.events.setLabelCount == 0)
    }

    @Test("user label written during LLM is kept")
    func userWinsDuringLLM() async throws {
        let env = try await makeLabelerEnv(
            replies: [.text(#"{"label":"off_task","confidence":1}"#)]
        )
        let gate = LabelGate()
        await env.client.setOnChat {
            await gate.wait()
        }

        let opened = try await env.labeler.ingest(
            safariObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        let eventID = try #require(opened.id)
        _ = try await env.events.setLabel(
            eventID: eventID,
            label: .onTask,
            source: .user
        )
        await gate.open()
        await env.labeler.waitForPendingLabels()
        let stored = try await env.labeler.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .user)
    }

    @Test("setLabel failure does not crash labeling")
    func setLabelThrows() async throws {
        let env = try await makeLabelerEnv(replies: [])
        await env.events.setShouldThrowOnSetLabel(true)
        _ = try await env.labeler.ingest(
            xcodeObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        let stored = try await env.labeler.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .unknown)
    }

    @Test("already labeled event is not reclassified")
    func skipLabeled() async throws {
        let env = try await makeLabelerEnv(replies: [])
        _ = try await env.events.ingest(
            xcodeObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        let existing = try await env.events.events(sessionID: env.sessionID)
        let eventID = try #require(existing.first?.id)
        _ = try await env.events.setLabel(
            eventID: eventID,
            label: .offTask,
            source: .user
        )
        _ = try await env.labeler.ingest(
            xcodeObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        let stored = try await env.labeler.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .offTask)
        #expect(stored.first?.labelSource == .user)
        #expect(await env.events.setLabelCount == 1)
    }
}

private struct LabelerTestEnv {
    let labeler: EventLabeler
    let events: MergeEventStore
    let sessions: LabelerSessionStore
    let client: FakeOllama
    let sessionID: Int64
}

private func makeLabelerEnv(replies: [FakeOllama.Reply]) async throws -> LabelerTestEnv {
    let sessions = LabelerSessionStore()
    let session = try await sessions.createSession(
        goal: "review b-trees",
        startedAt: Date(unixSeconds: 1),
        focusMinutes: 25,
        breakMinutes: 5,
        longBreakMinutes: 15
    )
    let sessionID = try #require(session.id)
    let events = MergeEventStore()
    let rules = FakeRuleStore()
    let cache = FakeClassificationCache()
    let client = FakeOllama(replies: replies)
    let llm = LLMClassifier(client: client, model: "m", promptMessages: stubPrompt)
    let classifier = Classifier(
        ruleStore: rules,
        cache: cache,
        llm: llm,
        timeSource: FixedTimeSource(Date(unixSeconds: 1_700_000_000))
    )
    let labeler = EventLabeler(
        inner: events,
        sessions: sessions,
        classifier: classifier
    )
    return LabelerTestEnv(
        labeler: labeler,
        events: events,
        sessions: sessions,
        client: client,
        sessionID: sessionID
    )
}

private func xcodeObservation(at seconds: Int) -> Observation {
    Observation(
        timestamp: Date(unixSeconds: seconds),
        appName: "Xcode",
        bundleID: "com.apple.dt.Xcode",
        windowTitle: "StudyTracker",
        url: nil,
        idleSeconds: 0
    )
}

private func safariObservation(at seconds: Int) -> Observation {
    Observation(
        timestamp: Date(unixSeconds: seconds),
        appName: "Safari",
        bundleID: "com.apple.Safari",
        windowTitle: "Notes",
        url: "https://example.com/notes",
        idleSeconds: 0
    )
}

extension LabelerSessionStore {
    func setLookupShouldThrow(_ value: Bool) {
        lookupShouldThrow = value
    }
}

extension MergeEventStore {
    func setShouldThrowOnSetLabel(_ value: Bool) {
        setLabelShouldThrow = value
    }
}

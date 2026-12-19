import Foundation
import StudyClassify
import StudyCore
import StudyStorage
import Testing

@Suite("Labeling integration")
struct LabelingIntegrationTests {
    @Test("typical Xcode ingest labels on_task from a rule in real GRDB")
    func typicalRulePath() async throws {
        let env = try await makeLabelingEnv()
        let opened = try await env.labeler.ingest(
            xcodeObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        #expect(opened.label == .unknown)
        #expect(opened.labelSource == nil)
        await env.labeler.waitForPendingLabels()

        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.count == 1)
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .rule)
        #expect(await env.client.chatCalls == 0)
    }

    @Test("typical unmatched Safari uses stubbed Ollama and writes llm")
    func typicalLLMPath() async throws {
        let env = try await makeLabelingEnv(
            replies: [.text(#"{"label":"off_task","confidence":0.91}"#)]
        )
        _ = try await env.labeler.ingest(
            safariObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()

        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .offTask)
        #expect(stored.first?.labelSource == .llm)
        #expect(await env.client.chatCalls == 1)
    }

    @Test("typical repeat activity uses the GRDB cache")
    func typicalCachePath() async throws {
        let env = try await makeLabelingEnv(
            replies: [.text(#"{"label":"off_task","confidence":0.88}"#)]
        )
        _ = try await env.labeler.ingest(
            safariObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        _ = try await env.labeler.ingest(
            xcodeObservation(at: 14),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        _ = try await env.labeler.ingest(
            safariObservation(at: 18),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()

        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.last?.appName == "Safari")
        #expect(stored.last?.label == .offTask)
        #expect(stored.last?.labelSource == .cache)
        #expect(await env.client.chatCalls == 1)
    }

    @Test("edge merge extends one row without a second classification")
    func mergeDoesNotRelabel() async throws {
        let env = try await makeLabelingEnv()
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

        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.count == 1)
        #expect(second.id == first.id)
        #expect(stored.first?.end == Date(unixSeconds: 13))
        #expect(stored.first?.labelSource == .rule)
    }

    @Test("edge low confidence caches the guess and stores unknown")
    func lowConfidence() async throws {
        let env = try await makeLabelingEnv(
            replies: [.text(#"{"label":"off_task","confidence":0.4}"#)]
        )
        _ = try await env.labeler.ingest(
            safariObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()

        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .unknown)
        #expect(stored.first?.labelSource == .llm)
    }

    @Test("edge cached activity still labels after the stub client starts failing")
    func cacheSurvivesOllamaFailure() async throws {
        let env = try await makeLabelingEnv(
            replies: [
                .text(#"{"label":"on_task","confidence":0.9}"#),
                .error,
            ]
        )
        _ = try await env.labeler.ingest(
            safariObservation(at: 10, title: "FinderWindow"),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        _ = try await env.labeler.ingest(
            xcodeObservation(at: 14),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()
        _ = try await env.labeler.ingest(
            safariObservation(at: 18, title: "FinderWindow"),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()

        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.last?.label == .onTask)
        #expect(stored.last?.labelSource == .cache)
        #expect(await env.client.chatCalls == 1)
    }

    @Test("empty title and URL still classify through the stub client")
    func emptyFields() async throws {
        let env = try await makeLabelingEnv(
            replies: [.text(#"{"label":"on_task","confidence":0.8}"#)]
        )
        _ = try await env.labeler.ingest(
            safariObservation(at: 10, title: "", url: nil),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()

        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.first?.windowTitle == "")
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .llm)
    }

    @Test("empty goal still labels a rule match")
    func emptyGoal() async throws {
        let env = try await makeLabelingEnv(goal: "")
        _ = try await env.labeler.ingest(
            xcodeObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()

        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .rule)
    }

    @Test("invalid malformed model JSON leaves the event unknown")
    func malformedJSON() async throws {
        let env = try await makeLabelingEnv(
            replies: [.text("not json"), .text("still not json")]
        )
        _ = try await env.labeler.ingest(
            safariObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()

        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .unknown)
        #expect(stored.first?.labelSource == nil)
    }

    @Test("invalid Ollama failure leaves unmatched activity unknown")
    func ollamaFailure() async throws {
        let env = try await makeLabelingEnv(replies: [.error])
        _ = try await env.labeler.ingest(
            safariObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        await env.labeler.waitForPendingLabels()

        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.first?.label == .unknown)
        #expect(stored.first?.labelSource == nil)
    }

    @Test("invalid missing session throws and writes nothing")
    func missingSession() async throws {
        let env = try await makeLabelingEnv()
        await #expect(throws: StorageError.sessionNotFound(99)) {
            try await env.labeler.ingest(
                xcodeObservation(at: 10),
                sessionID: 99,
                phase: .focus,
                pollInterval: 3
            )
        }
        let stored = try await env.events.events(sessionID: 99)
        #expect(stored.isEmpty)
    }

    @Test("ingest returns unknown before the stub LLM label is stored")
    func ingestReturnsBeforeLabel() async throws {
        let env = try await makeLabelingEnv(
            replies: [.text(#"{"label":"off_task","confidence":0.9}"#)]
        )
        let opened = try await env.labeler.ingest(
            safariObservation(at: 10),
            sessionID: env.sessionID,
            phase: .focus,
            pollInterval: 3
        )
        #expect(opened.label == .unknown)
        #expect(opened.labelSource == nil)
        await env.labeler.waitForPendingLabels()
        let stored = try await env.events.events(sessionID: env.sessionID)
        #expect(stored.first?.labelSource == .llm)
    }
}

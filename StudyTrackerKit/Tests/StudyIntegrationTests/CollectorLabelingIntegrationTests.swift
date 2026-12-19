import Foundation
import StudyCore
import StudySignals
import Testing

@Suite("Collector labeling integration")
struct CollectorLabelingIntegrationTests {
    @Test("typical fake poll writes a GRDB event and labels Xcode from a rule")
    func typicalPollAndLabel() async throws {
        let wired = try await makeCollectorLabelingEnv()
        let event = try await wired.collector.pollOnce(sessionID: wired.env.sessionID)
        #expect(event?.appName == "Xcode")
        #expect(event?.windowTitle == "StudyTracker")
        #expect(event?.label == .unknown)
        await wired.env.labeler.waitForPendingLabels()

        let stored = try await wired.env.labeler.events(sessionID: wired.env.sessionID)
        #expect(stored.count == 1)
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .rule)
    }

    @Test("typical app switch opens a Safari row labeled by the stub client")
    func appSwitchUsesLLM() async throws {
        let wired = try await makeCollectorLabelingEnv(
            replies: [.text(#"{"label":"off_task","confidence":0.86}"#)]
        )
        _ = try await wired.collector.pollOnce(sessionID: wired.env.sessionID)
        await wired.env.labeler.waitForPendingLabels()

        wired.frontmost.set(
            FrontmostAppInfo(appName: "Safari", bundleID: "com.apple.Safari", processID: 7)
        )
        wired.titles.set(processID: 7, title: "YouTube")
        wired.time.advance(by: 3)
        _ = try await wired.collector.pollOnce(sessionID: wired.env.sessionID)
        await wired.env.labeler.waitForPendingLabels()

        let stored = try await wired.env.labeler.events(sessionID: wired.env.sessionID)
        #expect(stored.count == 2)
        #expect(stored[1].appName == "Safari")
        #expect(stored[1].label == .offTask)
        #expect(stored[1].labelSource == .llm)
    }

    @Test("edge repeated polls merge into one Xcode event")
    func mergeOnRepeatedPolls() async throws {
        let wired = try await makeCollectorLabelingEnv()
        _ = try await wired.collector.pollOnce(sessionID: wired.env.sessionID)
        wired.time.advance(by: 3)
        _ = try await wired.collector.pollOnce(sessionID: wired.env.sessionID)
        await wired.env.labeler.waitForPendingLabels()

        let stored = try await wired.env.labeler.events(sessionID: wired.env.sessionID)
        #expect(stored.count == 1)
        #expect(stored.first?.end == Date(unixSeconds: 103))
        #expect(stored.first?.labelSource == .rule)
    }

    @Test("edge missing Accessibility stores a nil title and still labels the app rule")
    func noAccessibilityStillLabelsRule() async throws {
        let wired = try await makeCollectorLabelingEnv(accessibilityGranted: false)
        let event = try await wired.collector.pollOnce(sessionID: wired.env.sessionID)
        #expect(event?.windowTitle == nil)
        await wired.env.labeler.waitForPendingLabels()

        let stored = try await wired.env.labeler.events(sessionID: wired.env.sessionID)
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .rule)
    }

    @Test("empty frontmost app writes no event")
    func emptyFrontmost() async throws {
        let wired = try await makeCollectorLabelingEnv()
        wired.frontmost.set(nil)
        let event = try await wired.collector.pollOnce(sessionID: wired.env.sessionID)
        #expect(event == nil)
        let stored = try await wired.env.labeler.events(sessionID: wired.env.sessionID)
        #expect(stored.isEmpty)
    }

    @Test("empty window title still records and classifies")
    func emptyTitle() async throws {
        let wired = try await makeCollectorLabelingEnv(
            replies: [.text(#"{"label":"on_task","confidence":0.8}"#)],
            title: nil
        )
        wired.frontmost.set(
            FrontmostAppInfo(appName: "Safari", bundleID: "com.apple.Safari", processID: 7)
        )
        _ = try await wired.collector.pollOnce(sessionID: wired.env.sessionID)
        await wired.env.labeler.waitForPendingLabels()

        let stored = try await wired.env.labeler.events(sessionID: wired.env.sessionID)
        #expect(stored.first?.windowTitle == nil)
        #expect(stored.first?.label == .onTask)
        #expect(stored.first?.labelSource == .llm)
    }

    @Test("invalid Ollama failure leaves an unmatched poll unknown")
    func unmatchedPollWhenOllamaFails() async throws {
        let wired = try await makeCollectorLabelingEnv(replies: [.error])
        wired.frontmost.set(
            FrontmostAppInfo(appName: "Safari", bundleID: "com.apple.Safari", processID: 7)
        )
        wired.titles.set(processID: 7, title: "Start Page")
        _ = try await wired.collector.pollOnce(sessionID: wired.env.sessionID)
        await wired.env.labeler.waitForPendingLabels()

        let stored = try await wired.env.labeler.events(sessionID: wired.env.sessionID)
        #expect(stored.first?.appName == "Safari")
        #expect(stored.first?.label == .unknown)
        #expect(stored.first?.labelSource == nil)
    }
}

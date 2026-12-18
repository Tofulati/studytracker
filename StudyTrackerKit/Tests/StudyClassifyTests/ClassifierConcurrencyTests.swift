import Foundation
import StudyClassify
import StudyCore
import Testing

@Suite("Classifier concurrency")
struct ClassifierConcurrencyTests {
    private let now = Date(unixSeconds: 1_700_000_000)

    @Test("same cache key shares one in-flight LLM call")
    func dedupesSameKey() async {
        let env = makeClassifierEnv(
            replies: [.text(#"{"label":"off_task","confidence":0.95}"#)],
            now: now
        )
        await env.client.setYieldDuringChat(true)
        async let first = env.classifier.classify(
            goal: "review b-trees",
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "Feed",
            url: "https://news.example"
        )
        async let second = env.classifier.classify(
            goal: "review b-trees",
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "Feed",
            url: "https://news.example"
        )
        let results = await (first, second)
        #expect(results.0 == Classification(label: .offTask, source: .llm))
        #expect(results.1 == Classification(label: .offTask, source: .llm))
        #expect(await env.client.chatCalls == 1)
    }

    @Test("different keys never overlap LLM calls")
    func serializesDifferentKeys() async {
        let env = makeClassifierEnv(
            replies: [
                .text(#"{"label":"on_task","confidence":0.9}"#),
                .text(#"{"label":"off_task","confidence":0.9}"#),
            ],
            now: now
        )
        await env.client.setYieldDuringChat(true)
        async let first = env.classifier.classify(
            goal: "review b-trees",
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "A",
            url: "https://a.example"
        )
        async let second = env.classifier.classify(
            goal: "review b-trees",
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "B",
            url: "https://b.example"
        )
        _ = await (first, second)
        #expect(await env.client.maxInFlight == 1)
        #expect(await env.client.chatCalls == 2)
    }
}

import Foundation
import StudyClassify
import StudyCore
import Testing

@Suite("Classifier")
struct ClassifierTests {
    private let now = Date(unixSeconds: 1_700_000_000)

    @Test("rule hit skips cache and LLM")
    func ruleHit() async {
        let env = makeEnv(
            replies: [.text(#"{"label":"off_task","confidence":1}"#)]
        )
        let result = await env.classifier.classify(
            goal: "review b-trees",
            appName: "Xcode",
            bundleID: "com.apple.dt.Xcode",
            windowTitle: "StudyTracker",
            url: nil
        )
        #expect(result == Classification(label: .onTask, source: .rule))
        #expect(await env.client.chatCalls == 0)
        #expect(await env.cache.storeCount == 0)
    }

    @Test("cache hit skips LLM and maps user source")
    func userCacheHit() async {
        let env = makeEnv(replies: [.text(#"{"label":"on_task","confidence":1}"#)])
        let goal = "review b-trees"
        let key = CacheKey.make(
            bundleID: "com.apple.Safari",
            url: "https://example.com/paper",
            windowTitle: "Notes"
        )
        await env.cache.seed(
            ClassificationCacheEntry(
                goalHash: CacheKey.goalHash(goal),
                key: key,
                label: .onTask,
                source: .user,
                createdAt: now
            )
        )
        let result = await env.classifier.classify(
            goal: goal,
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "Notes",
            url: "https://example.com/paper"
        )
        #expect(result == Classification(label: .onTask, source: .user))
        #expect(await env.client.chatCalls == 0)
    }

    @Test("llm cache hit is reported as cache")
    func llmCacheHit() async {
        let env = makeEnv(replies: [.text(#"{"label":"off_task","confidence":1}"#)])
        let goal = "review b-trees"
        let key = CacheKey.make(
            bundleID: "com.apple.Safari",
            url: "https://example.com/paper",
            windowTitle: "Notes"
        )
        await env.cache.seed(
            ClassificationCacheEntry(
                goalHash: CacheKey.goalHash(goal),
                key: key,
                label: .onTask,
                source: .llm,
                createdAt: now
            )
        )
        let result = await env.classifier.classify(
            goal: goal,
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "Notes",
            url: "https://example.com/paper"
        )
        #expect(result == Classification(label: .onTask, source: .cache))
        #expect(await env.client.chatCalls == 0)
    }

    @Test("user cache entry beats an llm reply")
    func userBeatsLLM() async {
        let env = makeEnv(replies: [.text(#"{"label":"off_task","confidence":1}"#)])
        let goal = "review b-trees"
        let url = "https://example.com/paper"
        let title = "Notes"
        let key = CacheKey.make(
            bundleID: "com.apple.Safari",
            url: url,
            windowTitle: title
        )
        let cache = env.cache
        let createdAt = now
        await env.client.setOnChat {
            await cache.seed(
                ClassificationCacheEntry(
                    goalHash: CacheKey.goalHash(goal),
                    key: key,
                    label: .onTask,
                    source: .user,
                    createdAt: createdAt
                )
            )
        }
        let result = await env.classifier.classify(
            goal: goal,
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: title,
            url: url
        )
        #expect(result == Classification(label: .onTask, source: .user))
        let stored = await env.cache.entry(goalHash: CacheKey.goalHash(goal), key: key)
        #expect(stored?.source == .user)
        #expect(stored?.label == .onTask)
    }

    @Test("LLM miss writes the cache")
    func llmWritesCache() async {
        let env = makeEnv(replies: [.text(#"{"label":"off_task","confidence":0.88}"#)])
        let goal = "review b-trees"
        let result = await env.classifier.classify(
            goal: goal,
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "Shop",
            url: "https://shop.example"
        )
        #expect(result == Classification(label: .offTask, source: .llm))
        let key = CacheKey.make(
            bundleID: "com.apple.Safari",
            url: "https://shop.example",
            windowTitle: "Shop"
        )
        let stored = await env.cache.entry(goalHash: CacheKey.goalHash(goal), key: key)
        #expect(stored?.label == .offTask)
        #expect(stored?.source == .llm)
        #expect(stored?.createdAt == now)
    }

    @Test("confidence below 0.6 is cached but the event is unknown")
    func lowConfidenceUnknown() async {
        let env = makeEnv(replies: [.text(#"{"label":"off_task","confidence":0.59}"#)])
        let goal = "review b-trees"
        let result = await env.classifier.classify(
            goal: goal,
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "Maybe",
            url: "https://maybe.example"
        )
        #expect(result == Classification(label: .unknown, source: .llm))
        let key = CacheKey.make(
            bundleID: "com.apple.Safari",
            url: "https://maybe.example",
            windowTitle: "Maybe"
        )
        let stored = await env.cache.entry(goalHash: CacheKey.goalHash(goal), key: key)
        #expect(stored?.label == .offTask)
        #expect(stored?.source == .llm)
    }

    @Test("confidence of 0.6 is kept")
    func confidenceThresholdKept() async {
        let env = makeEnv(replies: [.text(#"{"label":"on_task","confidence":0.6}"#)])
        let result = await env.classifier.classify(
            goal: "review b-trees",
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "Docs",
            url: "https://docs.example"
        )
        #expect(result == Classification(label: .onTask, source: .llm))
    }

    @Test("Ollama failure degrades to unknown")
    func ollamaDown() async {
        let env = makeEnv(replies: [.error(.unavailable)])
        let result = await env.classifier.classify(
            goal: "review b-trees",
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "Unknown site",
            url: "https://unknown.example"
        )
        #expect(result == Classification(label: .unknown, source: nil))
        #expect(await env.cache.storeCount == 0)
    }

    @Test("rule store failure still applies defaults")
    func ruleStoreFailureUsesDefaults() async {
        let env = makeEnv(replies: [.text(#"{"label":"off_task","confidence":1}"#)])
        await env.rules.setShouldThrow(true)
        let result = await env.classifier.classify(
            goal: "review b-trees",
            appName: "Xcode",
            bundleID: "com.apple.dt.Xcode",
            windowTitle: "StudyTracker",
            url: nil
        )
        #expect(result == Classification(label: .onTask, source: .rule))
    }

    @Test("cache lookup failure continues to the LLM")
    func cacheLookupFailure() async {
        let env = makeEnv(replies: [.text(#"{"label":"on_task","confidence":0.9}"#)])
        await env.cache.setLookupShouldThrow(true)
        let result = await env.classifier.classify(
            goal: "review b-trees",
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "Paper",
            url: "https://example.com/paper"
        )
        #expect(result == Classification(label: .onTask, source: .llm))
    }

    @Test("empty activity fields still classify")
    func emptyFields() async {
        let env = makeEnv(replies: [.text(#"{"label":"on_task","confidence":0.9}"#)])
        let result = await env.classifier.classify(
            goal: "",
            appName: "",
            bundleID: nil,
            windowTitle: nil,
            url: nil
        )
        #expect(result == Classification(label: .onTask, source: .llm))
    }

    func makeEnv(replies: [FakeOllama.Reply]) -> ClassifierTestEnv {
        makeClassifierEnv(replies: replies, now: now)
    }
}

import Foundation
import StudyClassify
import StudyCore

struct ClassifierTestEnv {
    let classifier: Classifier
    let rules: FakeRuleStore
    let cache: FakeClassificationCache
    let client: FakeOllama
}

func makeClassifierEnv(
    replies: [FakeOllama.Reply],
    now: Date
) -> ClassifierTestEnv {
    let rules = FakeRuleStore()
    let cache = FakeClassificationCache()
    let client = FakeOllama(replies: replies)
    let llm = LLMClassifier(client: client, model: "m", promptMessages: stubPrompt)
    let classifier = Classifier(
        ruleStore: rules,
        cache: cache,
        llm: llm,
        timeSource: FixedTimeSource(now)
    )
    return ClassifierTestEnv(
        classifier: classifier,
        rules: rules,
        cache: cache,
        client: client
    )
}

extension FakeRuleStore {
    func setShouldThrow(_ value: Bool) {
        shouldThrow = value
    }
}

extension FakeClassificationCache {
    func setLookupShouldThrow(_ value: Bool) {
        lookupShouldThrow = value
    }
}

extension FakeOllama {
    func setYieldDuringChat(_ value: Bool) {
        yieldDuringChat = value
    }

    func setOnChat(_ handler: (@Sendable () async -> Void)?) {
        onChat = handler
    }
}

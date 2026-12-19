import Foundation
import StudyClassify
import StudyCore
import Testing

@Suite("LLMClassifier")
struct LLMClassifierTests {
    @Test("typical JSON reply is parsed")
    func typicalParse() async {
        let client = FakeOllama(
            replies: [.text(#"{"label":"off_task","confidence":0.91}"#)]
        )
        let llm = LLMClassifier(client: client, model: "m", promptMessages: stubPrompt)
        let result = await llm.classify(
            goal: "databases",
            appName: "Safari",
            windowTitle: "reddit",
            url: "https://reddit.com"
        )
        #expect(result == LLMClassification(label: .offTask, confidence: 0.91))
        #expect(await client.chatCalls == 1)
        #expect(await client.lastFormatJSON == true)
        #expect(await client.lastTemperature == 0)
    }

    @Test("code fences are stripped before decoding")
    func stripsFences() {
        let raw = """
            ```json
            {"label":"on_task","confidence":0.8}
            ```
            """
        #expect(LLMClassifier.parse(raw) == LLMClassification(label: .onTask, confidence: 0.8))
    }

    @Test("confidence at the bounds is accepted")
    func confidenceBounds() {
        #expect(
            LLMClassifier.parse(#"{"label":"on_task","confidence":0}"#)
                == LLMClassification(label: .onTask, confidence: 0)
        )
        #expect(
            LLMClassifier.parse(#"{"label":"off_task","confidence":1}"#)
                == LLMClassification(label: .offTask, confidence: 1)
        )
    }

    @Test("empty model skips the client")
    func emptyModel() async {
        let client = FakeOllama(replies: [.text(#"{"label":"on_task","confidence":1}"#)])
        let llm = LLMClassifier(client: client, model: "  ", promptMessages: stubPrompt)
        let result = await llm.classify(
            goal: "g",
            appName: "a",
            windowTitle: nil,
            url: nil
        )
        #expect(result == nil)
        #expect(await client.chatCalls == 0)
    }

    @Test("empty prompt skips the client")
    func emptyPrompt() async {
        let client = FakeOllama(replies: [.text(#"{"label":"on_task","confidence":1}"#)])
        let llm = LLMClassifier(
            client: client,
            model: "m",
            promptMessages: { _, _, _, _ in [] }
        )
        let result = await llm.classify(
            goal: "",
            appName: "",
            windowTitle: nil,
            url: nil
        )
        #expect(result == nil)
        #expect(await client.chatCalls == 0)
    }

    @Test(arguments: [
        "",
        "not json",
        #"{"label":"maybe","confidence":0.9}"#,
        #"{"label":"on_task"}"#,
        #"{"confidence":0.9}"#,
        #"{"label":"unknown","confidence":0.9}"#,
        #"{"label":"on_task","confidence":1.2}"#,
        #"{"label":"on_task","confidence":-0.1}"#,
        "prefix {\"label\":\"on_task\",\"confidence\":0.9}",
    ])
    func invalidPayloadRejected(_ raw: String) {
        #expect(LLMClassifier.parse(raw) == nil)
    }

    @Test("invalid JSON is retried once")
    func retriesInvalidJSON() async {
        let client = FakeOllama(
            replies: [
                .text("nope"),
                .text(#"{"label":"on_task","confidence":0.7}"#),
            ]
        )
        let llm = LLMClassifier(client: client, model: "m", promptMessages: stubPrompt)
        let result = await llm.classify(
            goal: "g",
            appName: "Notes",
            windowTitle: nil,
            url: nil
        )
        #expect(result == LLMClassification(label: .onTask, confidence: 0.7))
        #expect(await client.chatCalls == 2)
    }

    @Test("second invalid JSON yields nil")
    func retryExhausted() async {
        let client = FakeOllama(replies: [.text("nope"), .text("still nope")])
        let llm = LLMClassifier(client: client, model: "m", promptMessages: stubPrompt)
        let result = await llm.classify(
            goal: "g",
            appName: "Notes",
            windowTitle: "",
            url: ""
        )
        #expect(result == nil)
        #expect(await client.chatCalls == 2)
    }

    @Test("transport errors are not retried")
    func transportNotRetried() async {
        let client = FakeOllama(replies: [.error(.unavailable)])
        let llm = LLMClassifier(client: client, model: "m", promptMessages: stubPrompt)
        let result = await llm.classify(
            goal: "g",
            appName: "Notes",
            windowTitle: nil,
            url: nil
        )
        #expect(result == nil)
        #expect(await client.chatCalls == 1)
    }
}

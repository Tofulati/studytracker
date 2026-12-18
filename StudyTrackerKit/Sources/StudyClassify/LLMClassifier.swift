import Foundation
import OSLog
import StudyCore

/// One parsed model reply, before the event-level confidence policy.
public struct LLMClassification: Sendable, Equatable {
    /// Model label. Only `onTask` or `offTask` are accepted from JSON.
    public let label: Label
    /// Model confidence in `0...1`.
    public let confidence: Double

    /// Creates a parsed classification reply.
    public init(label: Label, confidence: Double) {
        self.label = label
        self.confidence = confidence
    }
}

/// Stage 3: ask Ollama and decode a strict JSON label.
public struct LLMClassifier: Sendable {
    /// Builds chat messages for one activity. Prompt text itself lives in StudyLLM.
    public typealias PromptBuilder =
        @Sendable (
            _ goal: String,
            _ appName: String,
            _ windowTitle: String?,
            _ url: String?
        ) -> [ChatMessage]

    private let client: any OllamaChatting
    private let model: String
    private let promptMessages: PromptBuilder
    private let logger: Logger

    /// Creates a classifier that talks to `client` with the given model and prompt.
    public init(
        client: any OllamaChatting,
        model: String,
        promptMessages: @escaping PromptBuilder,
        logger: Logger = Logger(
            subsystem: "tofulati.StudyTracker", category: "LLMClassifier")
    ) {
        self.client = client
        self.model = model
        self.promptMessages = promptMessages
        self.logger = logger
    }

    /// Returns a parsed reply, or `nil` when Ollama or the payload is unusable.
    ///
    /// Invalid JSON is retried once. Transport failures return immediately.
    public func classify(
        goal: String,
        appName: String,
        windowTitle: String?,
        url: String?
    ) async -> LLMClassification? {
        let messages = promptMessages(goal, appName, windowTitle, url)
        guard !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !messages.isEmpty
        else {
            logger.warning("Skipping LLM classification: missing model or prompt")
            return nil
        }

        switch await attempt(messages) {
        case .parsed(let value):
            return value
        case .transport:
            return nil
        case .invalidJSON:
            logger.warning("Classification reply invalid; retrying once")
            switch await attempt(messages) {
            case .parsed(let value):
                return value
            case .transport, .invalidJSON:
                return nil
            }
        }
    }
}

extension LLMClassifier {
    fileprivate enum Attempt: Sendable {
        case parsed(LLMClassification)
        case invalidJSON
        case transport
    }

    fileprivate struct ModelReply: Decodable, Sendable {
        enum ReplyLabel: String, Decodable, Sendable {
            case onTask = "on_task"
            case offTask = "off_task"
        }

        let label: ReplyLabel
        let confidence: Double
    }

    fileprivate func attempt(_ messages: [ChatMessage]) async -> Attempt {
        let text: String
        do {
            text = try await client.chat(
                model: model,
                messages: messages,
                formatJSON: true,
                temperature: 0
            )
        } catch {
            logger.warning(
                "Ollama classification failed: \(String(describing: error), privacy: .public)"
            )
            return .transport
        }
        guard let parsed = Self.parse(text) else {
            return .invalidJSON
        }
        return .parsed(parsed)
    }

    /// Strips optional markdown fences and decodes the JSON object.
    public static func parse(_ raw: String) -> LLMClassification? {
        let stripped = stripCodeFences(raw)
        guard let data = stripped.data(using: .utf8) else { return nil }
        do {
            let reply = try JSONDecoder().decode(ModelReply.self, from: data)
            guard (0...1).contains(reply.confidence) else { return nil }
            let label: Label = reply.label == .onTask ? .onTask : .offTask
            return LLMClassification(label: label, confidence: reply.confidence)
        } catch {
            return nil
        }
    }

    fileprivate static func stripCodeFences(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("```") else { return text }
        guard let newline = text.firstIndex(of: "\n") else { return text }
        text = String(text[text.index(after: newline)...])
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix("```") {
            text = String(text.dropLast(3))
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

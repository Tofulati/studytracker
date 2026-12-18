import Foundation
import StudyCore

enum FakeClassifierError: Error {
    case failed
}

enum FakeOllamaError: Error {
    case unavailable
}

actor FakeRuleStore: RuleStore {
    var stored: [Rule] = []
    var shouldThrow = false

    func rules(goalHash: String?) async throws -> [Rule] {
        if shouldThrow {
            throw FakeClassifierError.failed
        }
        return stored.filter { rule in
            switch rule.scope {
            case .global:
                return true
            case .goal(let hash):
                return hash == goalHash
            }
        }
    }
}

actor FakeClassificationCache: ClassificationCache {
    private var entries: [String: ClassificationCacheEntry] = [:]
    private(set) var storeCount = 0
    var lookupShouldThrow = false
    var storeShouldThrow = false

    func lookup(goalHash: String, key: String) async throws -> ClassificationCacheEntry? {
        if lookupShouldThrow {
            throw FakeClassifierError.failed
        }
        return entries[slot(goalHash, key)]
    }

    func store(_ entry: ClassificationCacheEntry) async throws {
        if storeShouldThrow {
            throw FakeClassifierError.failed
        }
        storeCount += 1
        let id = slot(entry.goalHash, entry.key)
        if let existing = entries[id], existing.source == .user {
            return
        }
        entries[id] = entry
    }

    func seed(_ entry: ClassificationCacheEntry) {
        entries[slot(entry.goalHash, entry.key)] = entry
    }

    func entry(goalHash: String, key: String) -> ClassificationCacheEntry? {
        entries[slot(goalHash, key)]
    }

    private func slot(_ goalHash: String, _ key: String) -> String {
        "\(goalHash)\u{1e}\(key)"
    }
}

actor FakeOllama: OllamaChatting {
    enum Reply: Sendable {
        case text(String)
        case error(FakeOllamaError)
    }

    var replies: [Reply]
    private(set) var chatCalls = 0
    private(set) var lastFormatJSON: Bool?
    private(set) var lastTemperature: Double?
    private(set) var maxInFlight = 0
    private var inFlight = 0
    var yieldDuringChat = false
    var onChat: (@Sendable () async -> Void)?

    init(replies: [Reply] = []) {
        self.replies = replies
    }

    func chat(
        model: String,
        messages: [ChatMessage],
        formatJSON: Bool,
        temperature: Double
    ) async throws -> String {
        chatCalls += 1
        lastFormatJSON = formatJSON
        lastTemperature = temperature
        inFlight += 1
        maxInFlight = max(maxInFlight, inFlight)
        if let onChat {
            await onChat()
        }
        if yieldDuringChat {
            await Task.yield()
            await Task.yield()
        }
        inFlight -= 1
        guard !replies.isEmpty else {
            throw FakeOllamaError.unavailable
        }
        switch replies.removeFirst() {
        case .text(let text):
            return text
        case .error(let error):
            throw error
        }
    }

    func isAvailable() async -> Bool {
        true
    }
}

func stubPrompt(
    goal: String,
    appName: String,
    windowTitle: String?,
    url: String?
) -> [ChatMessage] {
    [
        ChatMessage(
            role: "user",
            content: "\(goal)|\(appName)|\(windowTitle ?? "")|\(url ?? "")"
        )
    ]
}

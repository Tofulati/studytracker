import Foundation
import OSLog
import StudyCore

/// Event label plus the source that produced it.
public struct Classification: Sendable, Equatable {
    /// Label stored on the event.
    public let label: Label
    /// Origin of `label`, or `nil` when the pipeline degraded to `unknown`.
    public let source: LabelSource?

    /// Creates a classification result.
    public init(label: Label, source: LabelSource?) {
        self.label = label
        self.source = source
    }
}

/// Orchestrates rules, then cache, then the LLM. One LLM request runs at a time.
public actor Classifier {
    /// Guesses below this confidence are cached but recorded as `unknown`.
    public static let minimumConfidence = 0.6

    private let ruleStore: any RuleStore
    private let cache: any ClassificationCache
    private let llm: LLMClassifier
    private let timeSource: any TimeSource
    private let logger: Logger

    private var llmBusy = false
    private var currentKey: String?
    private var currentWaiters: [CheckedContinuation<Classification, Never>] = []
    private var pending: [PendingLLM] = []

    /// Creates a classifier from injected stores, the LLM stage, and a clock.
    public init(
        ruleStore: any RuleStore,
        cache: any ClassificationCache,
        llm: LLMClassifier,
        timeSource: any TimeSource,
        logger: Logger = Logger(
            subsystem: "tofulati.StudyTracker", category: "Classifier")
    ) {
        self.ruleStore = ruleStore
        self.cache = cache
        self.llm = llm
        self.timeSource = timeSource
        self.logger = logger
    }

    /// Labels one activity relative to `goal`. Never throws; failures become `unknown`.
    public func classify(
        goal: String,
        appName: String,
        bundleID: String?,
        windowTitle: String?,
        url: String?
    ) async -> Classification {
        let goalHash = CacheKey.goalHash(goal)
        let rules = await loadRules(goalHash: goalHash)
        if let label = Rules.match(
            rules: rules,
            bundleID: bundleID,
            windowTitle: windowTitle,
            url: url,
            goalHash: goalHash
        ) {
            return Classification(label: label, source: .rule)
        }

        let key = CacheKey.make(bundleID: bundleID, url: url, windowTitle: windowTitle)
        if let cached = await lookupCache(goalHash: goalHash, key: key) {
            return cached
        }

        let job = LLMJob(
            goal: goal,
            appName: appName,
            windowTitle: windowTitle,
            url: url,
            goalHash: goalHash,
            key: key
        )
        return await runLLM(job)
    }
}

extension Classifier {
    fileprivate struct LLMJob: Sendable {
        let goal: String
        let appName: String
        let windowTitle: String?
        let url: String?
        let goalHash: String
        let key: String
    }

    fileprivate struct PendingLLM {
        let job: LLMJob
        var waiters: [CheckedContinuation<Classification, Never>]
    }

    fileprivate func loadRules(goalHash: String) async -> [Rule] {
        do {
            let stored = try await ruleStore.rules(goalHash: goalHash)
            return stored + Rules.defaults
        } catch {
            logger.warning(
                "Rule store failed; using defaults: \(String(describing: error), privacy: .public)"
            )
            return Rules.defaults
        }
    }

    fileprivate func lookupCache(goalHash: String, key: String) async -> Classification? {
        do {
            guard let entry = try await cache.lookup(goalHash: goalHash, key: key) else {
                return nil
            }
            let source: LabelSource = entry.source == .user ? .user : .cache
            return Classification(label: entry.label, source: source)
        } catch {
            logger.warning(
                "Cache lookup failed: \(String(describing: error), privacy: .public)"
            )
            return nil
        }
    }

    fileprivate func runLLM(_ job: LLMJob) async -> Classification {
        if llmBusy {
            return await withCheckedContinuation { continuation in
                enqueue(job, continuation)
            }
        }
        llmBusy = true
        currentKey = job.key
        currentWaiters = []
        let result = await performLLM(job)
        let waiters = currentWaiters
        currentWaiters = []
        currentKey = nil
        for waiter in waiters {
            waiter.resume(returning: result)
        }
        await drainPending()
        return result
    }

    fileprivate func enqueue(
        _ job: LLMJob,
        _ continuation: CheckedContinuation<Classification, Never>
    ) {
        if currentKey == job.key {
            currentWaiters.append(continuation)
            return
        }
        if let index = pending.firstIndex(where: { $0.job.key == job.key }) {
            pending[index].waiters.append(continuation)
            return
        }
        pending.append(PendingLLM(job: job, waiters: [continuation]))
    }

    fileprivate func drainPending() async {
        while !pending.isEmpty {
            let next = pending.removeFirst()
            currentKey = next.job.key
            currentWaiters = next.waiters
            let result = await performLLM(next.job)
            let waiters = currentWaiters
            currentWaiters = []
            currentKey = nil
            for waiter in waiters {
                waiter.resume(returning: result)
            }
        }
        llmBusy = false
    }

    fileprivate func performLLM(_ job: LLMJob) async -> Classification {
        if let cached = await lookupCache(goalHash: job.goalHash, key: job.key) {
            return cached
        }

        logger.debug("LLM classify title=\(job.windowTitle ?? "", privacy: .private)")
        logger.debug("LLM classify url=\(job.url ?? "", privacy: .private)")

        guard
            let reply = await llm.classify(
                goal: job.goal,
                appName: job.appName,
                windowTitle: job.windowTitle,
                url: job.url
            )
        else {
            return Classification(label: .unknown, source: nil)
        }

        if let existing = await lookupCache(goalHash: job.goalHash, key: job.key),
            existing.source == .user
        {
            return existing
        }

        await storeLLM(reply, job: job)

        if reply.confidence < Self.minimumConfidence {
            return Classification(label: .unknown, source: .llm)
        }
        return Classification(label: reply.label, source: .llm)
    }

    fileprivate func storeLLM(_ reply: LLMClassification, job: LLMJob) async {
        let entry = ClassificationCacheEntry(
            goalHash: job.goalHash,
            key: job.key,
            label: reply.label,
            source: .llm,
            createdAt: timeSource.now
        )
        do {
            try await cache.store(entry)
        } catch {
            logger.error(
                "Cache store failed: \(String(describing: error), privacy: .public)"
            )
        }
    }
}

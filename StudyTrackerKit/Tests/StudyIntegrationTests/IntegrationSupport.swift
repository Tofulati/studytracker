import Clocks
import Foundation
import StudyClassify
import StudyCore
import StudyLLM
import StudySession
import StudySignals
import StudyStorage

enum StubOllamaError: Error {
    case unavailable
}

actor StubOllama: OllamaChatting {
    enum Reply: Sendable {
        case text(String)
        case error
    }

    private var replies: [Reply]
    private(set) var chatCalls = 0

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
        guard !replies.isEmpty else {
            throw StubOllamaError.unavailable
        }
        switch replies.removeFirst() {
        case .text(let text):
            return text
        case .error:
            throw StubOllamaError.unavailable
        }
    }

    func isAvailable() async -> Bool { true }
}

final class MutableFrontmost: FrontmostAppProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var info: FrontmostAppInfo?

    init(_ info: FrontmostAppInfo?) {
        self.info = info
    }

    func set(_ info: FrontmostAppInfo?) {
        lock.withLock { self.info = info }
    }

    func frontmostApp() -> FrontmostAppInfo? {
        lock.withLock { info }
    }
}

final class MutableTitles: WindowTitleProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var titlesByPID: [Int32: String]

    init(_ titlesByPID: [Int32: String] = [:]) {
        self.titlesByPID = titlesByPID
    }

    func set(processID: Int32, title: String?) {
        lock.withLock { titlesByPID[processID] = title }
    }

    func windowTitle(processID: Int32) -> String? {
        lock.withLock { titlesByPID[processID] }
    }
}

struct FixedIdle: IdleTimeProviding {
    var seconds: TimeInterval
    func idleSeconds() -> TimeInterval? { seconds }
}

struct FixedPermissions: PermissionChecking {
    var granted: Bool

    func status(of permission: PermissionKind) -> PermissionStatus {
        granted ? .granted : .notDetermined
    }

    func request(_ permission: PermissionKind) async -> PermissionStatus {
        status(of: permission)
    }
}

final class MutableTimeSource: TimeSource, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Date

    init(_ stored: Date) {
        self.stored = stored
    }

    var now: Date {
        lock.withLock { stored }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { stored = stored.addingTimeInterval(seconds) }
    }
}

actor SilentNotifier: UserNotifying {
    private(set) var notes: [(String, String)] = []

    func notify(title: String, body: String) async {
        notes.append((title, body))
    }
}

struct OpenSleepSignal: SleepSignalProviding {
    let stream: AsyncStream<Void>
    let continuation: AsyncStream<Void>.Continuation

    init() {
        let pair = AsyncStream.makeStream(of: Void.self)
        stream = pair.stream
        continuation = pair.continuation
    }

    func sleepEvents() -> AsyncStream<Void> { stream }
}

struct LabelingEnv {
    let events: EventRepository
    let labeler: EventLabeler
    let client: StubOllama
    let sessionID: Int64
}

struct CollectorLabelingEnv {
    let env: LabelingEnv
    let collector: Collector<ContinuousClock>
    let frontmost: MutableFrontmost
    let titles: MutableTitles
    let time: MutableTimeSource
}

struct PipelineEnv {
    let engine: SessionEngine
    let labeler: EventLabeler
    let sessions: SessionRepository
    let frontmost: MutableFrontmost
    let titles: MutableTitles
    let time: MutableTimeSource
    let clock: TestClock<Duration>
    let client: StubOllama
    let notifier: SilentNotifier
}

func makeLabelingEnv(
    goal: String = "review b-trees",
    replies: [StubOllama.Reply] = []
) async throws -> LabelingEnv {
    let db = try StudyDatabase.openInMemory()
    let sessions = SessionRepository(db: db)
    let events = EventRepository(db: db)
    let session = try await sessions.createSession(
        goal: goal,
        startedAt: Date(unixSeconds: 1),
        focusMinutes: 25,
        breakMinutes: 5,
        longBreakMinutes: 15
    )
    guard let sessionID = session.id else {
        throw IntegrationTestError.missingSessionID
    }
    let client = StubOllama(replies: replies)
    let classifier = Classifier(
        ruleStore: RuleRepository(db: db),
        cache: ClassificationCacheRepository(db: db),
        llm: LLMClassifier(
            client: client,
            model: "stub",
            promptMessages: Prompts.classificationMessages
        ),
        timeSource: FixedTimeSource(Date(unixSeconds: 1_700_000_000))
    )
    let labeler = EventLabeler(inner: events, sessions: sessions, classifier: classifier)
    return LabelingEnv(
        events: events,
        labeler: labeler,
        client: client,
        sessionID: sessionID
    )
}

func makeCollectorLabelingEnv(
    replies: [StubOllama.Reply] = [],
    accessibilityGranted: Bool = true,
    title: String? = "StudyTracker"
) async throws -> CollectorLabelingEnv {
    let env = try await makeLabelingEnv(replies: replies)
    let frontmost = MutableFrontmost(
        FrontmostAppInfo(appName: "Xcode", bundleID: "com.apple.dt.Xcode", processID: 42)
    )
    let titles = MutableTitles()
    if let title {
        titles.set(processID: 42, title: title)
    }
    let time = MutableTimeSource(Date(unixSeconds: 100))
    let collector = Collector(
        frontmost: frontmost,
        windowTitles: titles,
        idleTime: FixedIdle(seconds: 1),
        permissions: FixedPermissions(granted: accessibilityGranted),
        events: env.labeler,
        timeSource: time,
        clock: ContinuousClock()
    )
    return CollectorLabelingEnv(
        env: env,
        collector: collector,
        frontmost: frontmost,
        titles: titles,
        time: time
    )
}

func makePipelineEnv(
    replies: [StubOllama.Reply] = []
) async throws -> PipelineEnv {
    let db = try StudyDatabase.openInMemory()
    let sessions = SessionRepository(db: db)
    let rawEvents = EventRepository(db: db)
    let client = StubOllama(replies: replies)
    let time = MutableTimeSource(Date(unixSeconds: 2_000_000_000))
    let labeler = EventLabeler(
        inner: rawEvents,
        sessions: sessions,
        classifier: stubClassifier(
            ruleStore: RuleRepository(db: db),
            cache: ClassificationCacheRepository(db: db),
            client: client,
            time: time
        )
    )
    let frontmost = MutableFrontmost(
        FrontmostAppInfo(appName: "Xcode", bundleID: "com.apple.dt.Xcode", processID: 42)
    )
    let titles = MutableTitles([42: "StudyTracker"])
    let clock = TestClock<Duration>()
    let collector = Collector(
        frontmost: frontmost,
        windowTitles: titles,
        idleTime: FixedIdle(seconds: 0),
        permissions: FixedPermissions(granted: true),
        events: labeler,
        timeSource: time,
        clock: clock,
        sleepSignal: OpenSleepSignal()
    )
    let notifier = SilentNotifier()
    let engine = SessionEngine(
        sessions: sessions,
        events: labeler,
        timeSource: time,
        idleTime: FixedIdle(seconds: 0),
        collector: collector,
        notifier: notifier
    )
    return PipelineEnv(
        engine: engine,
        labeler: labeler,
        sessions: sessions,
        frontmost: frontmost,
        titles: titles,
        time: time,
        clock: clock,
        client: client,
        notifier: notifier
    )
}

func stubClassifier(
    ruleStore: RuleRepository,
    cache: ClassificationCacheRepository,
    client: StubOllama,
    time: MutableTimeSource
) -> Classifier {
    Classifier(
        ruleStore: ruleStore,
        cache: cache,
        llm: LLMClassifier(
            client: client,
            model: "stub",
            promptMessages: Prompts.classificationMessages
        ),
        timeSource: time
    )
}

func xcodeObservation(at seconds: Int, title: String? = "StudyTracker") -> Observation {
    Observation(
        timestamp: Date(unixSeconds: seconds),
        appName: "Xcode",
        bundleID: "com.apple.dt.Xcode",
        windowTitle: title,
        url: nil,
        idleSeconds: 0
    )
}

func safariObservation(
    at seconds: Int,
    title: String? = "YouTube",
    url: String? = nil
) -> Observation {
    Observation(
        timestamp: Date(unixSeconds: seconds),
        appName: "Safari",
        bundleID: "com.apple.Safari",
        windowTitle: title,
        url: url,
        idleSeconds: 0
    )
}

func waitForEventCount(
    _ labeler: EventLabeler,
    sessionID: Int64,
    count: Int
) async throws -> [Event] {
    for _ in 0..<400 {
        let events = try await labeler.events(sessionID: sessionID)
        if events.count >= count {
            return events
        }
        await Task.yield()
    }
    throw IntegrationTestError.timedOutWaitingForEvents
}

enum IntegrationTestError: Error {
    case missingSessionID
    case timedOutWaitingForEvents
}

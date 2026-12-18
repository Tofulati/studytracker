import Foundation
import StudyCore
import Testing

// MARK: - TimeSource

@Suite("TimeSource")
struct TimeSourceTests {
    @Test("SystemTimeSource returns a post-epoch date")
    func systemTimeSourceReturnsADate() {
        let source = SystemTimeSource()
        let before = Date(timeIntervalSince1970: 0)
        #expect(source.now > before)
    }

    @Test("FixedTimeSource is stable across repeated reads")
    func fixedTimeSourceIsStable() {
        let instant = Date(unixSeconds: 1_700_000_000)
        let source = FixedTimeSource(instant)
        #expect(source.now == instant)
        #expect(source.now == source.now)
    }

    @Test(arguments: [0, 1, 1_704_067_200, -1, -86_400])
    func unixSecondsRoundTrips(_ seconds: Int) {
        let date = Date(unixSeconds: seconds)
        #expect(date.unixSeconds == seconds)
    }

    @Test("unixSeconds truncates fractional seconds toward zero")
    func unixSecondsTruncatesFraction() {
        let date = Date(timeIntervalSince1970: 10.9)
        #expect(date.unixSeconds == 10)
    }
}

// MARK: - Schema raw values

@Suite("Schema raw values")
struct SchemaRawValueTests {
    @Test(arguments: [
        (Label.onTask, "on_task"),
        (Label.offTask, "off_task"),
        (Label.unknown, "unknown"),
    ])
    func labelRawValuesMatchSchema(_ label: Label, expected: String) {
        #expect(label.rawValue == expected)
        #expect(Label(rawValue: expected) == label)
    }

    @Test(arguments: ["", "on-task", "ON_TASK", "distracted", "null"])
    func labelRejectsInvalidRawValues(_ raw: String) {
        #expect(Label(rawValue: raw) == nil)
    }

    @Test(arguments: LabelSource.allCases)
    func labelSourceRoundTrips(_ source: LabelSource) {
        #expect(LabelSource(rawValue: source.rawValue) == source)
    }

    @Test(arguments: ["", "LLM", "rules", "manual"])
    func labelSourceRejectsInvalidRawValues(_ raw: String) {
        #expect(LabelSource(rawValue: raw) == nil)
    }

    @Test(arguments: [
        (Phase.focus, "focus"),
        (Phase.break, "break"),
        (Phase.idle, "idle"),
    ])
    func phaseRawValuesMatchSchema(_ phase: Phase, expected: String) {
        #expect(phase.rawValue == expected)
        #expect(Phase(rawValue: expected) == phase)
    }

    @Test(arguments: ["", "FOCUS", "short_break", "long_break", "paused"])
    func phaseRejectsInvalidRawValues(_ raw: String) {
        #expect(Phase(rawValue: raw) == nil)
    }

    @Test(arguments: [
        (RuleKind.app, "app"),
        (RuleKind.domain, "domain"),
        (RuleKind.titleContains, "title_contains"),
    ])
    func ruleKindRawValuesMatchSchema(_ kind: RuleKind, expected: String) {
        #expect(kind.rawValue == expected)
        #expect(RuleKind(rawValue: expected) == kind)
    }

    @Test(arguments: ["", "title", "bundle_id", "TITLE_CONTAINS"])
    func ruleKindRejectsInvalidRawValues(_ raw: String) {
        #expect(RuleKind(rawValue: raw) == nil)
    }

    @Test(arguments: PermissionStatus.allCases)
    func permissionStatusRoundTrips(_ status: PermissionStatus) {
        #expect(PermissionStatus(rawValue: status.rawValue) == status)
    }

    @Test(arguments: PermissionKind.allCases)
    func permissionKindRoundTrips(_ kind: PermissionKind) {
        #expect(PermissionKind(rawValue: kind.rawValue) == kind)
    }
}

// MARK: - Event

@Suite("Event")
struct EventTests {
    @Test("typical duration is end minus start")
    func typicalDuration() {
        let event = Event(
            sessionID: 1,
            start: Date(unixSeconds: 100),
            end: Date(unixSeconds: 130),
            appName: "Xcode",
            bundleID: "com.apple.dt.Xcode",
            windowTitle: "Models.swift",
            url: nil,
            phase: .focus
        )
        #expect(event.duration == 30)
        #expect(event.label == nil)
        #expect(event.labelSource == nil)
        #expect(event.id == nil)
    }

    @Test("zero-length interval has duration 0")
    func emptyDuration() {
        let instant = Date(unixSeconds: 50)
        let event = Event(
            sessionID: 1,
            start: instant,
            end: instant,
            appName: "Safari",
            bundleID: nil,
            windowTitle: nil,
            url: nil,
            phase: .idle
        )
        #expect(event.duration == 0)
    }

    @Test("end before start yields a negative duration")
    func invertedInterval() {
        let event = Event(
            sessionID: 2,
            start: Date(unixSeconds: 200),
            end: Date(unixSeconds: 150),
            appName: "Notes",
            bundleID: nil,
            windowTitle: "",
            url: "",
            phase: .break
        )
        #expect(event.duration == -50)
    }

    @Test("classified event keeps label and source")
    func withClassification() {
        let event = Event(
            id: 9,
            sessionID: 3,
            start: Date(unixSeconds: 1),
            end: Date(unixSeconds: 4),
            appName: "Terminal",
            bundleID: "com.apple.Terminal",
            windowTitle: "zsh",
            url: nil,
            phase: .focus,
            label: .onTask,
            labelSource: .rule
        )
        #expect(event.id == 9)
        #expect(event.label == .onTask)
        #expect(event.labelSource == .rule)
    }
}

// MARK: - Session

@Suite("Session")
struct SessionTests {
    @Test("open session uses defaults and nil endedAt")
    func openDefaults() {
        let session = Session(goal: "Review B-trees", startedAt: Date(unixSeconds: 1))
        #expect(session.isOpen)
        #expect(session.endedAt == nil)
        #expect(session.focusMinutes == 25)
        #expect(session.breakMinutes == 5)
        #expect(session.longBreakMinutes == 15)
        #expect(session.cyclesDone == 0)
        #expect(session.id == nil)
    }

    @Test("closed session is not open")
    func closedSession() {
        let session = Session(
            id: 4,
            goal: "Networking lab",
            startedAt: Date(unixSeconds: 10),
            endedAt: Date(unixSeconds: 100),
            focusMinutes: 50,
            breakMinutes: 10,
            longBreakMinutes: 30,
            cyclesDone: 2
        )
        #expect(!session.isOpen)
        #expect(session.endedAt == Date(unixSeconds: 100))
        #expect(session.cyclesDone == 2)
    }

    @Test("empty goal string is preserved")
    func emptyGoal() {
        let session = Session(goal: "", startedAt: Date(unixSeconds: 0))
        #expect(session.goal.isEmpty)
        #expect(session.isOpen)
    }
}

// MARK: - Observation and signals

@Suite("Observation")
struct ObservationTests {
    @Test("typical observation holds app metadata")
    func typical() {
        let observation = Observation(
            timestamp: Date(unixSeconds: 50),
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: "WWDC",
            url: "https://developer.apple.com",
            idleSeconds: 1.5
        )
        #expect(observation.appName == "Safari")
        #expect(observation.windowTitle == "WWDC")
        #expect(observation.url == "https://developer.apple.com")
        #expect(observation.idleSeconds == 1.5)
    }

    @Test("missing title and URL stay nil")
    func emptyOptionals() {
        let observation = Observation(
            timestamp: Date(unixSeconds: 50),
            appName: "Safari",
            bundleID: "com.apple.Safari",
            windowTitle: nil,
            url: nil,
            idleSeconds: 0
        )
        #expect(observation.windowTitle == nil)
        #expect(observation.url == nil)
        #expect(observation.idleSeconds == 0)
    }

    @Test("empty app name and negative idle are preserved as given")
    func edgeValues() {
        let observation = Observation(
            timestamp: Date(unixSeconds: 0),
            appName: "",
            bundleID: nil,
            windowTitle: "",
            url: "",
            idleSeconds: -1
        )
        #expect(observation.appName.isEmpty)
        #expect(observation.bundleID == nil)
        #expect(observation.idleSeconds == -1)
    }
}

@Suite("FrontmostAppInfo")
struct FrontmostAppInfoTests {
    @Test("nil bundle ID is allowed")
    func nilBundleID() {
        let info = FrontmostAppInfo(appName: "Finder", bundleID: nil, processID: 1)
        #expect(info.bundleID == nil)
        #expect(info.processID == 1)
    }
}

// MARK: - Rules and cache

@Suite("Rule")
struct RuleTests {
    @Test("global rule defaults")
    func globalDefault() {
        let rule = Rule(kind: .app, pattern: "Xcode", label: .onTask)
        #expect(rule.id == nil)
        #expect(rule.scope == .global)
    }

    @Test("goal-scoped rule stores hash")
    func goalScope() {
        let rule = Rule(
            id: 2,
            kind: .domain,
            pattern: "reddit.com",
            label: .offTask,
            scope: .goal(hash: "abc")
        )
        #expect(rule.scope == .goal(hash: "abc"))
        #expect(rule.label == .offTask)
    }

    @Test("empty pattern is preserved")
    func emptyPattern() {
        let rule = Rule(kind: .titleContains, pattern: "", label: .unknown)
        #expect(rule.pattern.isEmpty)
        #expect(rule.label == .unknown)
    }
}

@Suite("ClassificationCacheEntry")
struct ClassificationCacheEntryTests {
    @Test("typical cache entry")
    func typical() {
        let entry = ClassificationCacheEntry(
            goalHash: "g1",
            key: "safari|docs",
            label: .onTask,
            source: .llm,
            createdAt: Date(unixSeconds: 99)
        )
        #expect(entry.source == .llm)
        #expect(entry.key == "safari|docs")
    }

    @Test("empty key and goal hash are preserved")
    func emptyFields() {
        let entry = ClassificationCacheEntry(
            goalHash: "",
            key: "",
            label: .unknown,
            source: .user,
            createdAt: Date(unixSeconds: 0)
        )
        #expect(entry.goalHash.isEmpty)
        #expect(entry.key.isEmpty)
    }
}

@Suite("ChatMessage")
struct ChatMessageTests {
    @Test("typical roles")
    func typical() {
        let message = ChatMessage(role: "user", content: "hello")
        #expect(message.role == "user")
        #expect(message.content == "hello")
    }

    @Test("empty content is preserved")
    func emptyContent() {
        let message = ChatMessage(role: "", content: "")
        #expect(message.role.isEmpty)
        #expect(message.content.isEmpty)
    }
}

// MARK: - Defaults

@Suite("StudyDefaults")
struct StudyDefaultsTests {
    @Test("defaults match the spec")
    func matchSpec() {
        #expect(StudyDefaults.pollInterval == 3)
        #expect(StudyDefaults.idleThreshold == 120)
        #expect(StudyDefaults.mergeGapPollMultiples == 2)
        #expect(StudyDefaults.focusMinutes == 25)
        #expect(StudyDefaults.breakMinutes == 5)
        #expect(StudyDefaults.longBreakMinutes == 15)
    }

    @Test("merge gap window is two poll intervals")
    func mergeGapWindow() {
        let gap = StudyDefaults.pollInterval * StudyDefaults.mergeGapPollMultiples
        #expect(gap == 6)
    }
}

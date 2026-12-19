import Foundation

// MARK: - Classification

/// Whether an activity counts as on-task relative to the session goal.
///
/// Raw values match the `events.label` and `rules.label` / cache columns.
public enum Label: String, Sendable, Codable, Equatable, CaseIterable {
    case onTask = "on_task"
    case offTask = "off_task"
    case unknown = "unknown"
}

/// Where a classification label came from.
///
/// Raw values match `events.label_source` and `classification_cache.source`.
public enum LabelSource: String, Sendable, Codable, Equatable, CaseIterable {
    case rule
    case cache
    case llm
    case user
}

/// Pomodoro / idle stamp stored on each activity event.
///
/// Distinct from the richer pomodoro state machine (Phase 2). Raw values match
/// `events.phase`: focus work, any break, or idle.
public enum Phase: String, Sendable, Codable, Equatable, CaseIterable {
    case focus
    case `break`
    case idle
}

// MARK: - Permissions

/// Result of checking or requesting a macOS TCC permission.
public enum PermissionStatus: String, Sendable, Equatable, CaseIterable {
    case granted
    case denied
    case notDetermined
    case unknown
}

/// Permissions the app may need. Only request those for enabled features.
public enum PermissionKind: String, Sendable, Equatable, CaseIterable {
    case accessibility
    case camera
    case screenRecording
    case automation
    case notifications
}

// MARK: - Rules (schema; matching lands in Phase 3)

/// How a user or built-in rule matches an activity.
public enum RuleKind: String, Sendable, Codable, Equatable, CaseIterable {
    case app
    case domain
    case titleContains = "title_contains"
}

/// Whether a rule applies to every goal or one normalized goal hash.
public enum RuleScope: Sendable, Equatable, Hashable {
    case global
    case goal(hash: String)
}

/// A classification rule row, independent of GRDB.
public struct Rule: Sendable, Equatable, Identifiable {
    /// Database primary key when persisted; nil for unsaved built-ins.
    public let id: Int64?
    /// Match strategy (`app`, `domain`, or title substring).
    public let kind: RuleKind
    /// Pattern compared according to `kind`.
    public let pattern: String
    /// Label to apply on a match (`onTask` / `offTask` for stored rules).
    public let label: Label
    /// Global versus goal-hash scope.
    public let scope: RuleScope

    /// Creates a rule value.
    public init(
        id: Int64? = nil,
        kind: RuleKind,
        pattern: String,
        label: Label,
        scope: RuleScope = .global
    ) {
        self.id = id
        self.kind = kind
        self.pattern = pattern
        self.label = label
        self.scope = scope
    }
}

// MARK: - Signals

/// Frontmost application metadata from `NSWorkspace` (no Accessibility needed).
public struct FrontmostAppInfo: Sendable, Equatable {
    /// Localized application name.
    public let appName: String
    /// Bundle identifier when the system provides one.
    public let bundleID: String?
    /// Process identifier used for Accessibility lookups.
    public let processID: Int32

    /// Creates a frontmost-app snapshot.
    public init(appName: String, bundleID: String?, processID: Int32) {
        self.appName = appName
        self.bundleID = bundleID
        self.processID = processID
    }
}

/// One collector poll: wall time plus cheap desktop signals.
public struct Observation: Sendable, Equatable {
    /// Wall-clock time from an injected `TimeSource`.
    public let timestamp: Date
    /// Frontmost application name.
    public let appName: String
    /// Frontmost bundle identifier, if known.
    public let bundleID: String?
    /// Focused window title; nil without Accessibility or on failure.
    public let windowTitle: String?
    /// Browser URL when available (Phase 5); otherwise nil.
    public let url: String?
    /// Seconds since the last keyboard or mouse input.
    public let idleSeconds: TimeInterval

    /// Creates an observation. `windowTitle` / `url` are nil when unavailable.
    public init(
        timestamp: Date,
        appName: String,
        bundleID: String?,
        windowTitle: String?,
        url: String?,
        idleSeconds: TimeInterval
    ) {
        self.timestamp = timestamp
        self.appName = appName
        self.bundleID = bundleID
        self.windowTitle = windowTitle
        self.url = url
        self.idleSeconds = idleSeconds
    }
}

// MARK: - Persistence-facing domain models

/// A study session: one declared goal and copied pomodoro settings.
public struct Session: Sendable, Equatable, Identifiable {
    /// Database primary key when persisted.
    public let id: Int64?
    /// Declared study goal for this session.
    public let goal: String
    /// Session start instant.
    public let startedAt: Date
    /// Session end instant; nil while the session is open.
    public let endedAt: Date?
    /// Focus interval length in minutes, copied at start.
    public let focusMinutes: Int
    /// Short break length in minutes, copied at start.
    public let breakMinutes: Int
    /// Long break length in minutes, copied at start.
    public let longBreakMinutes: Int
    /// Completed focus intervals in this session.
    public let cyclesDone: Int

    /// Creates a session value. `endedAt` is nil while the session is open.
    public init(
        id: Int64? = nil,
        goal: String,
        startedAt: Date,
        endedAt: Date? = nil,
        focusMinutes: Int = 25,
        breakMinutes: Int = 5,
        longBreakMinutes: Int = 15,
        cyclesDone: Int = 0
    ) {
        self.id = id
        self.goal = goal
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.focusMinutes = focusMinutes
        self.breakMinutes = breakMinutes
        self.longBreakMinutes = longBreakMinutes
        self.cyclesDone = cyclesDone
    }

    /// Whether the session has no end timestamp yet.
    public var isOpen: Bool { endedAt == nil }
}

/// A merged activity interval for one stretch of the same app / title / URL / phase.
public struct Event: Sendable, Equatable, Identifiable {
    /// Database primary key when persisted.
    public let id: Int64?
    /// Owning session id.
    public let sessionID: Int64
    /// Interval start.
    public let start: Date
    /// Interval end; extended while the activity continues.
    public let end: Date
    /// Application name for this interval.
    public let appName: String
    /// Bundle identifier when known.
    public let bundleID: String?
    /// Window title when captured.
    public let windowTitle: String?
    /// Sanitized URL when captured (Phase 5).
    public let url: String?
    /// Focus, break, or idle stamp at collection time.
    public let phase: Phase
    /// Classification relative to the session goal.
    public let label: Label?
    /// Origin of `label` when set.
    public let labelSource: LabelSource?

    /// Creates an event interval. Duration is always `end - start`, never stored separately.
    public init(
        id: Int64? = nil,
        sessionID: Int64,
        start: Date,
        end: Date,
        appName: String,
        bundleID: String?,
        windowTitle: String?,
        url: String?,
        phase: Phase,
        label: Label? = nil,
        labelSource: LabelSource? = nil
    ) {
        self.id = id
        self.sessionID = sessionID
        self.start = start
        self.end = end
        self.appName = appName
        self.bundleID = bundleID
        self.windowTitle = windowTitle
        self.url = url
        self.phase = phase
        self.label = label
        self.labelSource = labelSource
    }

    /// Elapsed seconds for this interval (`end - start`).
    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// One classification-cache row keyed by goal hash and activity key.
public struct ClassificationCacheEntry: Sendable, Equatable {
    /// Hash of the normalized goal text.
    public let goalHash: String
    /// Normalized activity key (`bundle|domain|title-pattern`).
    public let key: String
    /// Cached classification.
    public let label: Label
    /// Who wrote the entry (`llm` or `user` in practice).
    public let source: LabelSource
    /// When the entry was stored.
    public let createdAt: Date

    /// Creates a cache entry. `source` is normally `llm` or `user`.
    public init(
        goalHash: String,
        key: String,
        label: Label,
        source: LabelSource,
        createdAt: Date
    ) {
        self.goalHash = goalHash
        self.key = key
        self.label = label
        self.source = source
        self.createdAt = createdAt
    }
}

/// Chat turn for the Ollama `/api/chat` client (Phase 3+).
public struct ChatMessage: Sendable, Equatable {
    /// Ollama role string (`system`, `user`, `assistant`).
    public let role: String
    /// Message body text.
    public let content: String

    /// Creates a chat message with an Ollama role string.
    public init(role: String, content: String) {
        self.role = role
        self.content = content
    }
}

/// Default intervals used until Settings (Phase 2) overrides them.
public enum StudyDefaults: Sendable {
    /// Collector poll period in seconds.
    public static let pollInterval: TimeInterval = 3
    /// Idle seconds before events are stamped `idle` and the timer may auto-pause.
    public static let idleThreshold: TimeInterval = 120
    /// Max gap (as a multiple of poll interval) that still merges into the open event.
    public static let mergeGapPollMultiples: TimeInterval = 2
    /// Default focus length in minutes (copied onto each new session).
    public static let focusMinutes: Int = 25
    /// Default short break length in minutes.
    public static let breakMinutes: Int = 5
    /// Default long break length in minutes.
    public static let longBreakMinutes: Int = 15
    /// Seconds of continuous off-task activity before the first distraction nudge.
    public static let nudgeGrace: TimeInterval = 30
    /// Seconds of off-task time in one focus interval that also trigger a nudge.
    public static let nudgeAccumulation: TimeInterval = 90
    /// Minimum seconds between distraction nudges.
    public static let nudgeCooldown: TimeInterval = 120
}

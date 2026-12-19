import Foundation
import StudyCore

/// Pure distraction-nudge policy: no I/O, no UI, no clock reads (spec §8).
///
/// A nudge fires during focus when current activity is `off_task` and either
/// that off-task stretch has lasted the grace period, or off-task time in the
/// current focus interval has reached the accumulation threshold. Cooldown
/// then blocks another nudge. `unknown` never nudges.
public struct NudgePolicy: Equatable, Sendable {
    /// Thresholds copied from `StudyDefaults` unless a test overrides them.
    public struct Config: Equatable, Sendable {
        /// Seconds of continuous off-task activity before the first nudge.
        public var graceSeconds: TimeInterval
        /// Seconds of off-task time in one focus interval that also trigger a nudge.
        public var accumulationSeconds: TimeInterval
        /// Minimum seconds between nudges.
        public var cooldownSeconds: TimeInterval

        /// Spec defaults: 30s grace, 90s accumulation, 2 minute cooldown.
        public static let production = Config(
            graceSeconds: StudyDefaults.nudgeGrace,
            accumulationSeconds: StudyDefaults.nudgeAccumulation,
            cooldownSeconds: StudyDefaults.nudgeCooldown
        )

        /// Creates a config. Prefer `production` outside tests.
        public init(
            graceSeconds: TimeInterval,
            accumulationSeconds: TimeInterval,
            cooldownSeconds: TimeInterval
        ) {
            self.graceSeconds = graceSeconds
            self.accumulationSeconds = accumulationSeconds
            self.cooldownSeconds = cooldownSeconds
        }
    }

    /// One observation of the live session, built by `SessionEngine` on each tick.
    public struct Sample: Equatable, Sendable {
        /// Injected current time.
        public var now: Date
        /// `true` only while the pomodoro is in `FOCUS`.
        public var allowsNudges: Bool
        /// Label of the current (latest) event, if classified.
        public var currentLabel: Label?
        /// Domain, window title, or app name used in the notification body.
        public var activityName: String
        /// Off-task seconds in this focus interval, including the open event.
        public var intervalOffTaskSeconds: TimeInterval
        /// Session goal shown in the notification body.
        public var goal: String

        /// Creates a sample for `evaluate`.
        public init(
            now: Date,
            allowsNudges: Bool,
            currentLabel: Label?,
            activityName: String,
            intervalOffTaskSeconds: TimeInterval,
            goal: String
        ) {
            self.now = now
            self.allowsNudges = allowsNudges
            self.currentLabel = currentLabel
            self.activityName = activityName
            self.intervalOffTaskSeconds = intervalOffTaskSeconds
            self.goal = goal
        }
    }

    /// Side effect the engine turns into a notification.
    public enum Effect: Equatable, Sendable {
        /// Post a gentle distraction notification.
        case nudge(title: String, body: String)
    }

    /// Active thresholds.
    public let config: Config
    private var continuousStartedAt: Date?
    private var lastNudgeAt: Date?

    /// Creates a policy. Tests may pass a custom `config`.
    public init(config: Config = .production) {
        self.config = config
    }

    /// Clears the continuous timer at the start of a new focus interval.
    public mutating func beginFocusInterval() {
        continuousStartedAt = nil
    }

    /// Clears interval and cooldown state when a session ends.
    public mutating func reset() {
        continuousStartedAt = nil
        lastNudgeAt = nil
    }

    /// Returns a nudge when the sample crosses grace or accumulation and cooldown allows it.
    public mutating func evaluate(_ sample: Sample) -> [Effect] {
        guard sample.allowsNudges, sample.currentLabel == .offTask else {
            continuousStartedAt = nil
            return []
        }
        if continuousStartedAt == nil {
            continuousStartedAt = sample.now
        }
        let continuous: TimeInterval
        if let started = continuousStartedAt {
            continuous = max(0, sample.now.timeIntervalSince(started))
        } else {
            continuous = 0
        }
        let persisted = continuous >= config.graceSeconds
        let accumulated = sample.intervalOffTaskSeconds >= config.accumulationSeconds
        guard persisted || accumulated else {
            return []
        }
        if let last = lastNudgeAt,
            sample.now.timeIntervalSince(last) < config.cooldownSeconds
        {
            return []
        }
        lastNudgeAt = sample.now
        let duration = persisted ? continuous : sample.intervalOffTaskSeconds
        return [
            .nudge(
                title: "Back to your goal?",
                body: Self.body(
                    activityName: sample.activityName,
                    seconds: duration,
                    goal: sample.goal
                )
            )
        ]
    }

    /// Off-task focus seconds in `events` that overlap `intervalStartedAt`.
    public static func intervalOffTaskSeconds(
        events: [Event],
        intervalStartedAt: Date
    ) -> TimeInterval {
        var total: TimeInterval = 0
        for event in events {
            guard event.label == .offTask, event.phase == .focus else { continue }
            let start = max(event.start, intervalStartedAt)
            guard event.end > start else { continue }
            total += event.end.timeIntervalSince(start)
        }
        return total
    }

    /// Domain if the URL has a host, otherwise a non-empty title, otherwise the app name.
    public static func activityName(for event: Event) -> String {
        if let host = host(from: event.url) {
            return host
        }
        if let title = event.windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
            !title.isEmpty
        {
            return title
        }
        return event.appName
    }

    private static func body(activityName: String, seconds: TimeInterval, goal: String) -> String {
        let name =
            activityName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "another app" : activityName
        let goalText =
            goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "your session" : goal
        let wholeSeconds = max(1, Int(seconds.rounded()))
        return "You've been on \(name) for \(wholeSeconds)s. Back to: \(goalText)?"
    }

    /// Host of `url`, lowercased. `nil` when unparsable.
    ///
    /// StudySession cannot import `CacheKey` in StudyClassify, so this is a
    /// small URLComponents parse for notification copy only.
    private static func host(from url: String?) -> String? {
        guard let raw = url?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty
        else {
            return nil
        }
        if let host = host(fromURLString: raw) {
            return host
        }
        return host(fromURLString: "https://\(raw)")
    }

    private static func host(fromURLString raw: String) -> String? {
        guard let components = URLComponents(string: raw),
            var host = components.host?.lowercased(),
            !host.isEmpty
        else {
            return nil
        }
        if host.hasSuffix(".") {
            host.removeLast()
        }
        return host
    }
}

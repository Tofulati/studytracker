import Foundation
import StudyCore

/// Fields that must match for two observations to share one event interval.
struct EventIdentity: Equatable, Sendable {
    var appName: String
    var windowTitle: String?
    var url: String?
    var phase: Phase

    init(appName: String, windowTitle: String?, url: String?, phase: Phase) {
        self.appName = appName
        self.windowTitle = windowTitle
        self.url = url
        self.phase = phase
    }

    init(observation: Observation, phase: Phase) {
        self.init(
            appName: observation.appName,
            windowTitle: observation.windowTitle,
            url: observation.url,
            phase: phase
        )
    }
}

/// Pure merge decision for consecutive observations (spec §5).
///
/// Two observations merge when identity matches and the gap from the previous
/// `end` to the new timestamp is at most `pollInterval * mergeGapPollMultiples`.
enum EventMerge {
    /// Whether `observation` continues `latest` instead of opening a new interval.
    static func shouldExtend(
        latest: EventIdentity,
        latestEnd: Date,
        observation: Observation,
        phase: Phase,
        pollInterval: TimeInterval
    ) -> Bool {
        guard latest == EventIdentity(observation: observation, phase: phase) else {
            return false
        }
        let maxGap = pollInterval * StudyDefaults.mergeGapPollMultiples
        let gap = observation.timestamp.timeIntervalSince(latestEnd)
        return gap <= maxGap
    }
}

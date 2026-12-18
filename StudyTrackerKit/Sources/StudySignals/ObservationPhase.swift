import Foundation
import StudyCore

/// Chooses the event `Phase` stamp from idle time (pomodoro phases arrive in Phase 2).
enum ObservationPhase {
    /// Returns `.idle` when idle meets the threshold; otherwise `activePhase` (usually `.focus`).
    static func resolve(
        idleSeconds: TimeInterval,
        idleThreshold: TimeInterval,
        activePhase: Phase = .focus
    ) -> Phase {
        if idleSeconds >= idleThreshold {
            return .idle
        }
        return activePhase
    }
}

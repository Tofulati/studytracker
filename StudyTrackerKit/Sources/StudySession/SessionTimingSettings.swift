import Foundation
import StudyCore

/// Focus / break / idle lengths used when starting a session (spec §11 Settings).
///
/// Stored as seconds so a debug preset can use sub-minute intervals without a
/// schema change. Session rows still record whole minutes (ceil, minimum 1).
public struct SessionTimingSettings: Equatable, Sendable {
    /// Focus interval length in seconds.
    public var focusSeconds: Int
    /// Short break length in seconds.
    public var breakSeconds: Int
    /// Long break length in seconds.
    public var longBreakSeconds: Int
    /// Idle seconds before auto-pause.
    public var idleSeconds: Int

    /// Spec defaults: 25 / 5 / 15 minutes, 120s idle.
    public static let productionDefaults = SessionTimingSettings(
        focusSeconds: StudyDefaults.focusMinutes * 60,
        breakSeconds: StudyDefaults.breakMinutes * 60,
        longBreakSeconds: StudyDefaults.longBreakMinutes * 60,
        idleSeconds: Int(StudyDefaults.idleThreshold)
    )

    /// Short intervals for Phase 2 manual checklist without waiting 25 minutes.
    public static let debugFast = SessionTimingSettings(
        focusSeconds: 15,
        breakSeconds: 5,
        longBreakSeconds: 10,
        idleSeconds: 8
    )

    /// Creates timing settings. Prefer `sanitized()` before handing to the engine.
    public init(
        focusSeconds: Int,
        breakSeconds: Int,
        longBreakSeconds: Int,
        idleSeconds: Int
    ) {
        self.focusSeconds = focusSeconds
        self.breakSeconds = breakSeconds
        self.longBreakSeconds = longBreakSeconds
        self.idleSeconds = idleSeconds
    }

    /// Lower bound for any duration field (avoids zero-length pomodoro phases).
    public static let minimumSeconds = 1
    /// Upper bound (3 hours) so a typo cannot schedule a multi-day focus.
    public static let maximumSeconds = 3 * 60 * 60

    /// Clamps every field into `[minimumSeconds, maximumSeconds]`.
    public func sanitized() -> SessionTimingSettings {
        SessionTimingSettings(
            focusSeconds: Self.clamp(focusSeconds),
            breakSeconds: Self.clamp(breakSeconds),
            longBreakSeconds: Self.clamp(longBreakSeconds),
            idleSeconds: Self.clamp(idleSeconds)
        )
    }

    /// Whole minutes for the `sessions` row (ceil, at least 1).
    public var focusMinutesForStorage: Int { minutesForStorage(focusSeconds) }
    /// Whole minutes for the `sessions` row (ceil, at least 1).
    public var breakMinutesForStorage: Int { minutesForStorage(breakSeconds) }
    /// Whole minutes for the `sessions` row (ceil, at least 1).
    public var longBreakMinutesForStorage: Int { minutesForStorage(longBreakSeconds) }

    private func minutesForStorage(_ seconds: Int) -> Int {
        max(1, (Self.clamp(seconds) + 59) / 60)
    }

    private static func clamp(_ value: Int) -> Int {
        min(maximumSeconds, max(minimumSeconds, value))
    }
}

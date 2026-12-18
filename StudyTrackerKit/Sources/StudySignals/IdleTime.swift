import CoreGraphics
import Foundation
import StudyCore

/// Seconds since the last keyboard or mouse input (does not record keystrokes).
public struct SystemIdleTime: IdleTimeProviding, Sendable {
    /// Creates an idle-time reader.
    public init() {}

    /// Idle duration in seconds, or `nil` if the system call is unavailable.
    public func idleSeconds() -> TimeInterval? {
        // CGEventSource.secondsSinceLastEventType — any input (kCGAnyInputEventType == ~0).
        guard let anyInput = CGEventType(rawValue: ~UInt32(0)) else {
            return nil
        }
        let seconds = CGEventSource.secondsSinceLastEventType(
            .combinedSessionState,
            eventType: anyInput
        )
        guard seconds.isFinite, seconds >= 0 else {
            return nil
        }
        return seconds
    }
}

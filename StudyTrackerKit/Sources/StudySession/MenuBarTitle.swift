import Foundation

/// Pure menu-bar title formatting from a session snapshot (spec §11).
public enum MenuBarTitle {
    /// Idle label when no session is running.
    public static let idle = "Study"

    /// Builds the status-item text from an engine snapshot.
    public static func text(for snapshot: SessionEngine.Snapshot) -> String {
        guard snapshot.isSessionActive else { return idle }

        let clock = formatClock(snapshot.remaining)
        switch snapshot.pomodoroState {
        case .focus:
            return "🍅 \(clock)"
        case .shortBreak, .longBreak:
            return "☕ \(clock)"
        case .paused:
            return "⏸ \(clock)"
        case .idle:
            return idle
        }
    }

    /// Formats remaining seconds as `MM:SS` (floored). Nil or negative → `00:00`.
    public static func formatClock(_ remaining: TimeInterval?) -> String {
        let total = max(0, Int((remaining ?? 0).rounded(.down)))
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

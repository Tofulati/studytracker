import Foundation
import Observation

/// In-memory debug log for the Settings panel (local only; not a log file).
///
/// When enabled, recent lines are shown in the menu-bar panel so a developer can
/// inspect ingest/session activity without Console.app. `os.Logger` still receives
/// the same messages; titles stay at `debug` there (spec §13).
@MainActor
@Observable
final class DebugLogStore: @unchecked Sendable {
    /// UserDefaults key for the debug-log toggle.
    static let enabledKey = "debugLoggingEnabled"

    /// Maximum lines retained in the ring buffer.
    static let capacity = 100

    /// When `false`, appends are ignored and the panel hides the log view.
    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
        }
    }

    /// Newest lines last.
    private(set) var lines: [String] = []

    /// Loads the persisted toggle (default off).
    init() {
        isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    /// Appends one line when logging is enabled; drops oldest past `capacity`.
    func append(_ line: String) {
        guard isEnabled else { return }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lines.append(trimmed)
        let overflow = lines.count - Self.capacity
        if overflow > 0 {
            lines.removeFirst(overflow)
        }
    }

    /// Clears the in-panel buffer (does not affect system logs).
    func clear() {
        lines = []
    }

    /// Safe to call from `EventStore` / collector callbacks off the main actor.
    nonisolated func appendAsync(_ line: String) {
        Task { @MainActor in
            self.append(line)
        }
    }
}

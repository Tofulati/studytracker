import Foundation
import Observation
import os

/// `@MainActor` UI state and Phase 1 debug collector lifecycle.
@MainActor
@Observable
final class AppModel {
    /// Hard-coded goal for the debug Start Logging action (Phase 1 only).
    static let debugGoal = "Phase 1 debug activity log"

    /// Shared composition root when bootstrap succeeded.
    let environment: AppEnvironment?
    /// Non-nil when the database (or other live wiring) failed at launch.
    private(set) var bootstrapError: String?
    /// Whether the debug collector task is running.
    private(set) var isCollecting = false
    /// Cached Accessibility trust flag for the menu.
    private(set) var accessibilityTrusted = false
    /// Short status line shown under the debug controls.
    private(set) var statusMessage: String?

    private var collectorTask: Task<Void, Never>?
    private var activeSessionID: Int64?
    private let logger = Logger(subsystem: "tofulati.StudyTracker", category: "AppModel")

    /// Creates an app model with a live composition root.
    init(environment: AppEnvironment) {
        self.environment = environment
        self.bootstrapError = nil
        refreshAccessibilityStatus()
    }

    /// Creates an app model that only surfaces a bootstrap failure (no collector).
    init(bootstrapError: String) {
        self.environment = nil
        self.bootstrapError = bootstrapError
        self.accessibilityTrusted = false
    }

    /// Opens the live environment, or returns a model that shows the error in the menu.
    static func live() -> AppModel {
        do {
            return AppModel(environment: try AppEnvironment.live())
        } catch {
            return AppModel(bootstrapError: String(describing: error))
        }
    }

    /// Re-reads Accessibility trust without prompting.
    func refreshAccessibilityStatus() {
        guard let environment else {
            accessibilityTrusted = false
            return
        }
        accessibilityTrusted = environment.isAccessibilityGranted()
    }

    /// Shows the system Accessibility prompt when possible.
    func requestAccessibility() async {
        guard let environment else { return }
        _ = await environment.requestAccessibility()
        refreshAccessibilityStatus()
    }

    /// Creates a session with `debugGoal` and starts the collector until cancelled.
    func startDebugLogging() async {
        guard let environment else {
            statusMessage = "Cannot start: \(bootstrapError ?? "no environment")"
            return
        }
        guard !isCollecting else { return }

        do {
            try await environment.closeUnfinishedSessions()
            let sessionID = try await environment.createDebugSession(goal: Self.debugGoal)

            activeSessionID = sessionID
            isCollecting = true
            statusMessage = "Logging session \(sessionID)"
            logger.info("Started debug collector session \(sessionID, privacy: .public)")

            collectorTask = Task {
                await environment.runCollector(sessionID: sessionID)
            }
        } catch {
            isCollecting = false
            activeSessionID = nil
            statusMessage = "Start failed: \(error.localizedDescription)"
            logger.error("startDebugLogging failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Cancels the collector, closes the open event, and ends the debug session.
    func stopDebugLogging() async {
        guard let environment else { return }

        collectorTask?.cancel()
        // Await cancellation so pollLoop exits before we close the session row.
        await collectorTask?.value
        collectorTask = nil

        let sessionID = activeSessionID
        activeSessionID = nil
        isCollecting = false

        guard let sessionID else {
            statusMessage = "Stopped (no open session)"
            return
        }

        do {
            try await environment.endDebugSession(sessionID: sessionID)
            statusMessage = "Stopped session \(sessionID)"
            logger.info("Stopped debug collector session \(sessionID, privacy: .public)")
        } catch {
            statusMessage = "Stop failed: \(error.localizedDescription)"
            logger.error("stopDebugLogging failed: \(String(describing: error), privacy: .public)")
        }
    }
}

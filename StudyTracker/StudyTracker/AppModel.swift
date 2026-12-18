import AppKit
import Foundation
import Observation
import StudySession
import os

/// `@MainActor` UI state that mirrors `SessionEngine` and drives the menu bar.
@MainActor
@Observable
final class AppModel {
    /// UserDefaults key for the last typed session goal.
    static let lastGoalKey = "lastGoal"
    private static let focusSecondsKey = "timing.focusSeconds"
    private static let breakSecondsKey = "timing.breakSeconds"
    private static let longBreakSecondsKey = "timing.longBreakSeconds"
    private static let idleSecondsKey = "timing.idleSeconds"

    /// Shared composition root when bootstrap succeeded.
    let environment: AppEnvironment?
    /// In-panel debug log (toggle + recent lines).
    let debugLog: DebugLogStore
    /// Non-nil when the database (or other live wiring) failed at launch.
    private(set) var bootstrapError: String?
    /// Latest engine snapshot for the panel and menu-bar title.
    private(set) var snapshot = SessionEngine.Snapshot.idle
    /// Cached Accessibility trust flag for the panel.
    private(set) var accessibilityTrusted = false
    /// Short status / error line shown in the panel.
    private(set) var statusMessage: String?
    /// Draft goal bound to the in-panel start form.
    var goalDraft: String = ""
    /// Focus / break / idle lengths applied on the next `startSession`.
    var timing: SessionTimingSettings

    /// Menu-bar title derived from the current snapshot (spec §11).
    var menuBarTitle: String { MenuBarTitle.text(for: snapshot) }

    /// Whether a study session row is open.
    var isSessionActive: Bool { snapshot.isSessionActive }

    private var tickTask: Task<Void, Never>?
    private var sleepWatchTask: Task<Void, Never>?
    private let logger = Logger(subsystem: "tofulati.StudyTracker", category: "AppModel")

    /// Creates an app model with a live composition root.
    init(environment: AppEnvironment, debugLog: DebugLogStore) {
        self.environment = environment
        self.debugLog = debugLog
        self.bootstrapError = nil
        self.timing = Self.loadTiming()
        goalDraft = UserDefaults.standard.string(forKey: Self.lastGoalKey) ?? ""
        refreshAccessibilityStatus()
    }

    /// Creates an app model that only surfaces a bootstrap failure.
    init(bootstrapError: String) {
        self.environment = nil
        self.debugLog = DebugLogStore()
        self.bootstrapError = bootstrapError
        self.accessibilityTrusted = false
        self.timing = .productionDefaults
    }

    /// Opens the live environment, or returns a model that shows the error in the menu.
    static func live() -> AppModel {
        let debugLog = DebugLogStore()
        do {
            return AppModel(
                environment: try AppEnvironment.live(debugLog: debugLog),
                debugLog: debugLog
            )
        } catch {
            return AppModel(bootstrapError: String(describing: error))
        }
    }

    /// Crash-recovery close and sleep/wake observers. Call once after the scene appears.
    func bootstrap() async {
        guard let environment else { return }
        do {
            try await environment.closeUnfinishedSessions()
        } catch {
            statusMessage = "Recovery failed: \(error.localizedDescription)"
            logger.error(
                "closeUnfinishedSessions failed: \(String(describing: error), privacy: .public)")
        }
        startSleepWatch()
        apply(await environment.engine.snapshot())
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

    /// Prefills the in-panel goal field from the last session goal.
    func prepareStartForm() {
        goalDraft = UserDefaults.standard.string(forKey: Self.lastGoalKey) ?? goalDraft
    }

    /// Writes the current timing fields to UserDefaults (clamped).
    func saveTiming() {
        guard persistTiming() else {
            statusMessage = "Cannot save settings: app failed to start"
            return
        }
        statusMessage = "Settings saved"
    }

    /// Restores production 25 / 5 / 15 / 120s defaults.
    func resetTimingToDefaults() {
        timing = .productionDefaults
        guard persistTiming() else {
            statusMessage = "Cannot save settings: app failed to start"
            return
        }
        statusMessage = "Restored defaults"
    }

    /// Applies short intervals for manual Phase 2 checklist runs.
    func applyDebugFastTiming() {
        timing = .debugFast
        guard persistTiming() else {
            statusMessage = "Cannot save settings: app failed to start"
            return
        }
        statusMessage = "Debug timings: 15s / 5s / 10s, idle 8s"
    }

    /// Starts a session with the drafted goal and begins the 1s tick loop.
    func startSession() async {
        guard let environment else {
            statusMessage = "Cannot start: \(bootstrapError ?? "no environment")"
            return
        }
        let trimmed = goalDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "Enter a goal to start"
            return
        }
        guard !isSessionActive else { return }

        await environment.notifier.requestAuthorizationIfNeeded()
        _ = persistTiming()

        do {
            let next = try await environment.engine.startSession(
                goal: trimmed, timing: timing)
            UserDefaults.standard.set(trimmed, forKey: Self.lastGoalKey)
            apply(next)
            statusMessage = nil
            startTickLoop()
            logger.info("Started session \(next.sessionID ?? -1, privacy: .public)")
            debugLog.append(
                "session start id=\(next.sessionID.map(String.init) ?? "?") goal=\(trimmed)")
        } catch {
            statusMessage = "Start failed: \(error.localizedDescription)"
            logger.error("startSession failed: \(String(describing: error), privacy: .public)")
            debugLog.append("session start failed: \(error.localizedDescription)")
        }
    }

    /// User pause of a running focus/break.
    func pause() async {
        await mutateEngine { try await $0.pause() }
    }

    /// Resume after pause, idle prompt, or wake prompt.
    func resume() async {
        await mutateEngine { try await $0.resume() }
    }

    /// Skip the current pomodoro phase.
    func skip() async {
        await mutateEngine { try await $0.skip() }
    }

    /// End the session and stop the tick loop (only on success).
    func endSession() async {
        guard let environment else { return }
        do {
            apply(try await environment.engine.endSession())
            statusMessage = nil
            stopTickLoop()
            debugLog.append("session ended")
        } catch {
            statusMessage = error.localizedDescription
            logger.error("endSession failed: \(String(describing: error), privacy: .public)")
            debugLog.append("session end failed: \(error.localizedDescription)")
        }
    }

    /// Ends any active session before quit.
    func prepareToQuit() async {
        if isSessionActive {
            await endSession()
        }
        stopTickLoop()
        sleepWatchTask?.cancel()
        sleepWatchTask = nil
    }

    // MARK: - Internals

    private func mutateEngine(
        _ body: (SessionEngine) async throws -> SessionEngine.Snapshot
    ) async {
        guard let environment else { return }
        do {
            apply(try await body(environment.engine))
            statusMessage = nil
        } catch {
            statusMessage = error.localizedDescription
            logger.error("engine call failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func apply(_ snapshot: SessionEngine.Snapshot) {
        self.snapshot = snapshot
    }

    private func startTickLoop() {
        stopTickLoop()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                guard let environment = self.environment, self.isSessionActive else { return }
                do {
                    self.apply(try await environment.engine.tick())
                } catch {
                    self.statusMessage = error.localizedDescription
                    self.logger.error(
                        "tick failed: \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    private func stopTickLoop() {
        tickTask?.cancel()
        tickTask = nil
    }

    private func startSleepWatch() {
        sleepWatchTask?.cancel()
        sleepWatchTask = Task { [weak self] in
            let center = NSWorkspace.shared.notificationCenter
            await withTaskGroup(of: Void.self) { group in
                group.addTask { [weak self] in
                    for await _ in center.notifications(named: NSWorkspace.willSleepNotification) {
                        guard let self else { return }
                        await self.handleWillSleep()
                    }
                }
                group.addTask { [weak self] in
                    for await _ in center.notifications(named: NSWorkspace.didWakeNotification) {
                        guard let self else { return }
                        await self.handleDidWake()
                    }
                }
            }
        }
    }

    private func handleWillSleep() async {
        guard let environment, isSessionActive else { return }
        do {
            apply(try await environment.engine.handleWillSleep())
        } catch {
            logger.error("handleWillSleep failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func handleDidWake() async {
        guard let environment, isSessionActive else { return }
        do {
            apply(try await environment.engine.handleDidWake())
        } catch {
            logger.error("handleDidWake failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Persists sanitized timing. Returns `false` when bootstrap failed (no env).
    @discardableResult
    private func persistTiming() -> Bool {
        guard environment != nil else { return false }
        timing = timing.sanitized()
        let defaults = UserDefaults.standard
        defaults.set(timing.focusSeconds, forKey: Self.focusSecondsKey)
        defaults.set(timing.breakSeconds, forKey: Self.breakSecondsKey)
        defaults.set(timing.longBreakSeconds, forKey: Self.longBreakSecondsKey)
        defaults.set(timing.idleSeconds, forKey: Self.idleSecondsKey)
        return true
    }

    private static func loadTiming() -> SessionTimingSettings {
        let defaults = UserDefaults.standard
        let production = SessionTimingSettings.productionDefaults
        guard defaults.object(forKey: focusSecondsKey) != nil else {
            return production
        }
        return SessionTimingSettings(
            focusSeconds: defaults.integer(forKey: focusSecondsKey),
            breakSeconds: defaults.integer(forKey: breakSecondsKey),
            longBreakSeconds: defaults.integer(forKey: longBreakSecondsKey),
            idleSeconds: defaults.integer(forKey: idleSecondsKey)
        ).sanitized()
    }
}

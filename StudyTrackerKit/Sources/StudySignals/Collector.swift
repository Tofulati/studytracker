import Foundation
import StudyCore
import os

/// Polls desktop signals, builds `Observation`s, and merges them through `EventStore`.
public struct Collector<ClockType: Clock>: Sendable where ClockType.Duration == Duration {
    private let frontmost: any FrontmostAppProviding
    private let windowTitles: any WindowTitleProviding
    private let idleTime: any IdleTimeProviding
    private let permissions: any PermissionChecking
    private let events: any EventStore
    private let timeSource: any TimeSource
    private let clock: ClockType
    private let sleepSignal: any SleepSignalProviding
    private let titleRedactor: @Sendable (String?, String?) -> String?
    private let logger = Logger(
        subsystem: "com.studytracker.StudySignals",
        category: "Collector"
    )

    /// Creates a collector with injected dependencies (system or fakes).
    public init(
        frontmost: any FrontmostAppProviding,
        windowTitles: any WindowTitleProviding,
        idleTime: any IdleTimeProviding,
        permissions: any PermissionChecking,
        events: any EventStore,
        timeSource: any TimeSource,
        clock: ClockType,
        sleepSignal: any SleepSignalProviding = NoSleepSignal(),
        titleRedactor: @escaping @Sendable (String?, String?) -> String? = { _, title in title }
    ) {
        self.frontmost = frontmost
        self.windowTitles = windowTitles
        self.idleTime = idleTime
        self.permissions = permissions
        self.events = events
        self.timeSource = timeSource
        self.clock = clock
        self.sleepSignal = sleepSignal
        self.titleRedactor = titleRedactor
    }

    /// Runs until cancelled: poll → ingest → sleep, and close the open event on system sleep.
    ///
    /// Prefer `activePhaseProvider` when the session engine may change focus/break mid-run.
    public func run(
        sessionID: Int64,
        pollInterval: TimeInterval = StudyDefaults.pollInterval,
        idleThreshold: TimeInterval = StudyDefaults.idleThreshold,
        activePhase: Phase = .focus
    ) async {
        await run(
            sessionID: sessionID,
            pollInterval: pollInterval,
            idleThreshold: idleThreshold,
            activePhaseProvider: { activePhase }
        )
    }

    /// Runs until cancelled, reading the collector stamp from `activePhaseProvider` each poll.
    public func run(
        sessionID: Int64,
        pollInterval: TimeInterval = StudyDefaults.pollInterval,
        idleThreshold: TimeInterval = StudyDefaults.idleThreshold,
        activePhaseProvider: @escaping @Sendable () -> Phase
    ) async {
        if permissions.status(of: .accessibility) != .granted {
            logger.warning(
                "Accessibility not granted; logging app names only (window titles disabled)"
            )
        }

        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await self.pollLoop(
                    sessionID: sessionID,
                    pollInterval: pollInterval,
                    idleThreshold: idleThreshold,
                    activePhaseProvider: activePhaseProvider
                )
            }
            group.addTask {
                await self.watchSleep(sessionID: sessionID)
            }
            await group.next()
            group.cancelAll()
        }
    }

    /// One poll: build an observation and ingest it. Exposed for tests.
    @discardableResult
    public func pollOnce(
        sessionID: Int64,
        idleThreshold: TimeInterval = StudyDefaults.idleThreshold,
        activePhase: Phase = .focus
    ) async throws -> Event? {
        try await pollOnce(
            sessionID: sessionID,
            idleThreshold: idleThreshold,
            activePhaseProvider: { activePhase }
        )
    }

    /// One poll using a dynamic active-phase provider.
    @discardableResult
    public func pollOnce(
        sessionID: Int64,
        idleThreshold: TimeInterval = StudyDefaults.idleThreshold,
        activePhaseProvider: @escaping @Sendable () -> Phase
    ) async throws -> Event? {
        guard let observation = makeObservation() else {
            return nil
        }
        let phase = ObservationPhase.resolve(
            idleSeconds: observation.idleSeconds,
            idleThreshold: idleThreshold,
            activePhase: activePhaseProvider()
        )
        return try await events.ingest(
            observation,
            sessionID: sessionID,
            phase: phase,
            pollInterval: StudyDefaults.pollInterval
        )
    }

    private func pollLoop(
        sessionID: Int64,
        pollInterval: TimeInterval,
        idleThreshold: TimeInterval,
        activePhaseProvider: @escaping @Sendable () -> Phase
    ) async {
        while !Task.isCancelled {
            do {
                _ = try await pollOnce(
                    sessionID: sessionID,
                    idleThreshold: idleThreshold,
                    activePhaseProvider: activePhaseProvider
                )
            } catch {
                logger.error("Ingest failed: \(String(describing: error), privacy: .public)")
            }
            do {
                try await clock.sleep(for: .seconds(pollInterval))
            } catch {
                break
            }
        }
    }

    private func watchSleep(sessionID: Int64) async {
        for await _ in sleepSignal.sleepEvents() {
            if Task.isCancelled { break }
            do {
                try await events.closeCurrentEvent(sessionID: sessionID, at: timeSource.now)
                logger.info("Closed open event on willSleep")
            } catch {
                let detail = String(describing: error)
                logger.error("closeCurrentEvent on sleep failed: \(detail, privacy: .public)")
            }
        }
    }

    private func makeObservation() -> Observation? {
        let timestamp = timeSource.now
        guard let app = frontmost.frontmostApp() else {
            logger.debug("No frontmost app")
            return nil
        }

        let rawTitle: String?
        if permissions.status(of: .accessibility) == .granted {
            rawTitle = windowTitles.windowTitle(processID: app.processID)
        } else {
            rawTitle = nil
        }
        let title = titleRedactor(app.bundleID, rawTitle)
        let idle = idleTime.idleSeconds() ?? 0

        return Observation(
            timestamp: timestamp,
            appName: app.appName,
            bundleID: app.bundleID,
            windowTitle: title,
            url: nil,
            idleSeconds: idle
        )
    }
}

extension Collector: ActivityCollecting {
    /// `ActivityCollecting` entry point used by `SessionEngine`.
    public func run(
        sessionID: Int64,
        activePhase: @escaping @Sendable () -> Phase
    ) async {
        await run(sessionID: sessionID, activePhaseProvider: activePhase)
    }
}

extension Collector where ClockType == ContinuousClock {
    /// Convenience for production wiring with `ContinuousClock`.
    public static func system(
        events: any EventStore,
        timeSource: any TimeSource = SystemTimeSource(),
        redactedBundleIDs: Set<String> = []
    ) -> Collector<ContinuousClock> {
        let titles = SystemWindowTitle(redactedBundleIDs: redactedBundleIDs)
        return Collector(
            frontmost: SystemFrontmostApp(),
            windowTitles: titles,
            idleTime: SystemIdleTime(),
            permissions: SystemPermissions(),
            events: events,
            timeSource: timeSource,
            clock: ContinuousClock(),
            sleepSignal: SystemSleepSignal(),
            titleRedactor: { bundleID, title in
                titles.redactedTitle(bundleID: bundleID, title: title)
            }
        )
    }
}

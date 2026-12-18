import Foundation
import StudyCore
import os

extension LoggingEventStore {
    /// Production wrapper that logs each ingest with `os.Logger`.
    ///
    /// App names and phases use public privacy; window titles stay private and
    /// debug-only on the system logger. When `debugLog` is enabled, a one-line
    /// summary is also mirrored into the in-panel buffer for the developer.
    static func withOSLogger(
        inner: any EventStore,
        debugLog: DebugLogStore
    ) -> LoggingEventStore {
        let logger = Logger(subsystem: "tofulati.StudyTracker", category: "Events")
        return LoggingEventStore(inner: inner) { event in
            let idText = event.id.map(String.init) ?? "nil"
            logger.info(
                """
                ingest id=\(idText, privacy: .public) \
                app=\(event.appName, privacy: .public) \
                phase=\(event.phase.rawValue, privacy: .public) \
                duration=\(event.duration, format: .fixed(precision: 1), privacy: .public)s
                """
            )
            if let title = event.windowTitle {
                logger.debug("title=\(title, privacy: .private)")
            }

            var line =
                "\(event.appName) [\(event.phase.rawValue)] \(Int(event.duration))s"
            if let title = event.windowTitle, !title.isEmpty {
                line += " — \(title)"
            }
            debugLog.appendAsync(line)
        }
    }
}

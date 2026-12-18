import Foundation
import StudyCore
import os

extension LoggingEventStore {
    /// Production wrapper that logs each ingest with `os.Logger`.
    ///
    /// App names and phases use public privacy; window titles stay private and debug-only.
    static func withOSLogger(inner: any EventStore) -> LoggingEventStore {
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
        }
    }
}

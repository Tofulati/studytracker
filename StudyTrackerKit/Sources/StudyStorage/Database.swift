import Foundation
import GRDB

/// Opens and migrates the Study Tracker SQLite database.
public enum StudyDatabase {
    /// Default on-disk location: Application Support / StudyTracker / studytracker.db.
    public static var defaultURL: URL {
        let base =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return
            base
            .appendingPathComponent("StudyTracker", isDirectory: true)
            .appendingPathComponent("studytracker.db", isDirectory: false)
    }

    /// Opens a pool at `url` with `0700`/`0600` permissions, busy timeout, and migrations.
    ///
    /// `DatabasePool` uses WAL mode (concurrent readers, one writer).
    public static func openPool(at url: URL = defaultURL) throws -> DatabasePool {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        var configuration = Configuration()
        configuration.busyMode = .timeout(5)

        let pool = try DatabasePool(path: url.path, configuration: configuration)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: url.path
        )
        try Migrations.makeMigrator().migrate(pool)
        return pool
    }

    /// In-memory queue for unit tests. Runs the same migrations as the on-disk pool.
    public static func openInMemory() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try Migrations.makeMigrator().migrate(queue)
        return queue
    }
}

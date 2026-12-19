import Foundation
import GRDB
import StudyCore
import Testing

@testable import StudyStorage

struct StorageTestHarness {
    let db: DatabaseQueue
    let sessions: SessionRepository
    let events: EventRepository
    let cache: ClassificationCacheRepository
    let rules: RuleRepository
}

func makeStores() throws -> StorageTestHarness {
    let db = try StudyDatabase.openInMemory()
    return StorageTestHarness(
        db: db,
        sessions: SessionRepository(db: db),
        events: EventRepository(db: db),
        cache: ClassificationCacheRepository(db: db),
        rules: RuleRepository(db: db)
    )
}

func observation(
    at seconds: Int,
    app: String = "Xcode",
    bundle: String? = "com.apple.dt.Xcode",
    title: String? = "Models.swift",
    url: String? = nil,
    idle: TimeInterval = 0
) -> Observation {
    Observation(
        timestamp: Date(unixSeconds: seconds),
        appName: app,
        bundleID: bundle,
        windowTitle: title,
        url: url,
        idleSeconds: idle
    )
}

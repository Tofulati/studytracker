import Foundation
import GRDB
import StudyCore
import Testing

@testable import StudyStorage

struct StorageTestHarness {
    let db: DatabaseQueue
    let sessions: SessionRepository
    let events: EventRepository
}

func makeStores() throws -> StorageTestHarness {
    let db = try StudyDatabase.openInMemory()
    return StorageTestHarness(
        db: db,
        sessions: SessionRepository(db: db),
        events: EventRepository(db: db)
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

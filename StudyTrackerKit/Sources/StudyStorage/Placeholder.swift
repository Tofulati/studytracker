import Foundation
import GRDB
import StudyCore

/// Phase 0 placeholder. GRDB-backed storage lands in Phase 1.
public enum StudyStoragePlaceholder {
    /// Stable marker used by the Phase 0 smoke test.
    public static let moduleName = "StudyStorage"

    /// Confirms the GRDB product links without opening a database.
    public static var grdbLinked: Bool {
        _ = DatabaseQueue.self
        return true
    }
}

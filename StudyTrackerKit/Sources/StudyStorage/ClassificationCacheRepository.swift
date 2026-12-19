import Foundation
import GRDB
import StudyCore

/// GRDB-backed `ClassificationCache`. User rows are never overwritten by the LLM.
public struct ClassificationCacheRepository: ClassificationCache, Sendable {
    private let db: any DatabaseWriter

    /// Creates a cache repository that reads and writes through `db`.
    public init(db: any DatabaseWriter) {
        self.db = db
    }

    /// Looks up a cached label for `(goalHash, key)`, or `nil` on a miss.
    public func lookup(goalHash: String, key: String) async throws -> ClassificationCacheEntry? {
        try await db.read { database in
            try ClassificationCacheRecord
                .filter(Column("goal_hash") == goalHash)
                .filter(Column("key") == key)
                .fetchOne(database)?
                .toDomain()
        }
    }

    /// Inserts or replaces a cache row, keeping an existing `user` label against `llm`.
    public func store(_ entry: ClassificationCacheEntry) async throws {
        try Self.validate(entry)
        try await db.write { database in
            let existing =
                try ClassificationCacheRecord
                .filter(Column("goal_hash") == entry.goalHash)
                .filter(Column("key") == entry.key)
                .fetchOne(database)
            if let existing, existing.source == LabelSource.user.rawValue,
                entry.source != .user
            {
                return
            }
            try ClassificationCacheRecord.from(entry).save(database)
        }
    }

    private static func validate(_ entry: ClassificationCacheEntry) throws {
        if entry.label == .unknown {
            throw StorageError.invalidWrite("classification_cache.label=unknown")
        }
        if entry.source != .llm && entry.source != .user {
            throw StorageError.invalidWrite(
                "classification_cache.source=\(entry.source.rawValue)"
            )
        }
    }
}

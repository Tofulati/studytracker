import Foundation
import GRDB
import StudyCore
import Testing

@testable import StudyStorage

@Suite("ClassificationCacheRepository")
struct ClassificationCacheRepositoryTests {
    private let createdAt = Date(unixSeconds: 1_700_000_000)

    @Test("typical store then lookup round-trips an llm row")
    func typicalRoundTrip() async throws {
        let stores = try makeStores()
        let entry = cacheEntry(label: .offTask, source: .llm)
        try await stores.cache.store(entry)
        let loaded = try await stores.cache.lookup(goalHash: entry.goalHash, key: entry.key)
        #expect(loaded == entry)
    }

    @Test("lookup miss returns nil")
    func lookupMiss() async throws {
        let stores = try makeStores()
        let loaded = try await stores.cache.lookup(goalHash: "review b trees", key: "a|b|c")
        #expect(loaded == nil)
    }

    @Test("empty goal hash and key are stored and found")
    func emptyKeys() async throws {
        let stores = try makeStores()
        let entry = cacheEntry(goalHash: "", key: "", label: .onTask, source: .user)
        try await stores.cache.store(entry)
        let loaded = try await stores.cache.lookup(goalHash: "", key: "")
        #expect(loaded == entry)
        let miss = try await stores.cache.lookup(goalHash: "", key: "other")
        #expect(miss == nil)
    }

    @Test("same activity under another goal is a miss")
    func goalScoped() async throws {
        let stores = try makeStores()
        let entry = cacheEntry(goalHash: "goal a", key: "safari|example.com|notes")
        try await stores.cache.store(entry)
        let other = try await stores.cache.lookup(
            goalHash: "goal b",
            key: "safari|example.com|notes"
        )
        #expect(other == nil)
    }

    @Test("llm store replaces a previous llm row")
    func llmReplacesLLM() async throws {
        let stores = try makeStores()
        try await stores.cache.store(cacheEntry(label: .onTask, source: .llm))
        let updated = cacheEntry(
            label: .offTask,
            source: .llm,
            createdAt: Date(unixSeconds: 1_700_000_100)
        )
        try await stores.cache.store(updated)
        let loaded = try await stores.cache.lookup(
            goalHash: updated.goalHash,
            key: updated.key
        )
        #expect(loaded == updated)
    }

    @Test("user store overwrites an llm row")
    func userOverwritesLLM() async throws {
        let stores = try makeStores()
        try await stores.cache.store(cacheEntry(label: .offTask, source: .llm))
        let correction = cacheEntry(label: .onTask, source: .user)
        try await stores.cache.store(correction)
        let loaded = try await stores.cache.lookup(
            goalHash: correction.goalHash,
            key: correction.key
        )
        #expect(loaded == correction)
    }

    @Test("later user store replaces an earlier user label")
    func userReplacesUser() async throws {
        let stores = try makeStores()
        try await stores.cache.store(cacheEntry(label: .onTask, source: .user))
        let revised = cacheEntry(label: .offTask, source: .user)
        try await stores.cache.store(revised)
        let loaded = try await stores.cache.lookup(goalHash: revised.goalHash, key: revised.key)
        #expect(loaded == revised)
    }

    @Test("llm store does not overwrite a user row")
    func llmDoesNotOverwriteUser() async throws {
        let stores = try makeStores()
        let user = cacheEntry(label: .onTask, source: .user)
        try await stores.cache.store(user)
        try await stores.cache.store(cacheEntry(label: .offTask, source: .llm))
        let loaded = try await stores.cache.lookup(goalHash: user.goalHash, key: user.key)
        #expect(loaded == user)
    }

    @Test("keys with quotes and punctuation round-trip")
    func quotedKey() async throws {
        let stores = try makeStores()
        let entry = cacheEntry(
            goalHash: "review o'reilly",
            key: #"safari|ex.com|title "quoted"; DROP"#
        )
        try await stores.cache.store(entry)
        let loaded = try await stores.cache.lookup(goalHash: entry.goalHash, key: entry.key)
        #expect(loaded == entry)
    }

    @Test("unknown label writes are rejected")
    func rejectUnknownLabel() async throws {
        let stores = try makeStores()
        await #expect(throws: StorageError.invalidWrite("classification_cache.label=unknown")) {
            try await stores.cache.store(cacheEntry(label: .unknown, source: .llm))
        }
    }

    @Test(
        "non cache sources are rejected",
        arguments: [LabelSource.rule, LabelSource.cache]
    )
    func rejectBadSource(_ source: LabelSource) async throws {
        let stores = try makeStores()
        await #expect(
            throws: StorageError.invalidWrite(
                "classification_cache.source=\(source.rawValue)"
            )
        ) {
            try await stores.cache.store(cacheEntry(label: .onTask, source: source))
        }
    }

    @Test("malformed stored label throws invalidRow")
    func malformedLabel() async throws {
        let stores = try makeStores()
        try await insertRawCache(stores, label: "maybe", source: "llm")
        await #expect(throws: StorageError.invalidRow("classification_cache.label=maybe")) {
            _ = try await stores.cache.lookup(goalHash: "g", key: "k")
        }
    }

    @Test("malformed stored source throws invalidRow")
    func malformedSource() async throws {
        let stores = try makeStores()
        try await insertRawCache(stores, label: "on_task", source: "robot")
        await #expect(throws: StorageError.invalidRow("classification_cache.source=robot")) {
            _ = try await stores.cache.lookup(goalHash: "g", key: "k")
        }
    }

    @Test("stored rule source is rejected as a cache row")
    func storedRuleSource() async throws {
        let stores = try makeStores()
        try await insertRawCache(stores, label: "on_task", source: "rule")
        await #expect(throws: StorageError.invalidRow("classification_cache.source=rule")) {
            _ = try await stores.cache.lookup(goalHash: "g", key: "k")
        }
    }

    @Test("unknown stored in the table throws invalidRow")
    func storedUnknownLabel() async throws {
        let stores = try makeStores()
        try await insertRawCache(stores, label: "unknown", source: "llm")
        await #expect(throws: StorageError.invalidRow("classification_cache.label=unknown")) {
            _ = try await stores.cache.lookup(goalHash: "g", key: "k")
        }
    }

    private func cacheEntry(
        goalHash: String = "review b trees",
        key: String = "com.apple.safari|example.com|notes",
        label: Label = .onTask,
        source: LabelSource = .llm,
        createdAt: Date? = nil
    ) -> ClassificationCacheEntry {
        ClassificationCacheEntry(
            goalHash: goalHash,
            key: key,
            label: label,
            source: source,
            createdAt: createdAt ?? self.createdAt
        )
    }

    private func insertRawCache(
        _ stores: StorageTestHarness,
        label: String,
        source: String
    ) async throws {
        try await stores.db.write { database in
            try database.execute(
                sql: """
                    INSERT INTO classification_cache
                    (goal_hash, key, label, source, created_ts)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: ["g", "k", label, source, 1]
            )
        }
    }
}

import Foundation
import GRDB
import StudyCore
import Testing

@testable import StudyStorage

@Suite("RuleRepository")
struct RuleRepositoryTests {
    @Test("typical load returns global plus matching goal rules")
    func typicalLoad() async throws {
        let stores = try makeStores()
        let global = try await stores.rules.insert(
            Rule(kind: .app, pattern: "com.apple.dt.Xcode", label: .onTask)
        )
        let scoped = try await stores.rules.insert(
            Rule(
                kind: .domain,
                pattern: "youtube.com",
                label: .onTask,
                scope: .goal(hash: "watch lecture")
            )
        )
        _ = try await stores.rules.insert(
            Rule(
                kind: .domain,
                pattern: "reddit.com",
                label: .offTask,
                scope: .goal(hash: "other goal")
            )
        )

        let loaded = try await stores.rules.rules(goalHash: "watch lecture")
        #expect(loaded.map(\.id) == [global.id, scoped.id])
        #expect(loaded.map(\.pattern) == ["com.apple.dt.Xcode", "youtube.com"])
    }

    @Test("nil goal hash returns only global rules")
    func nilGoalHash() async throws {
        let stores = try makeStores()
        let global = try await stores.rules.insert(
            Rule(kind: .titleContains, pattern: "notes", label: .onTask)
        )
        _ = try await stores.rules.insert(
            Rule(
                kind: .app,
                pattern: "com.apple.Safari",
                label: .offTask,
                scope: .goal(hash: "lab")
            )
        )
        let loaded = try await stores.rules.rules(goalHash: nil)
        #expect(loaded == [global])
    }

    @Test("empty goal hash returns only global rules")
    func emptyGoalHash() async throws {
        let stores = try makeStores()
        _ = try await stores.rules.insert(
            Rule(kind: .app, pattern: "com.apple.Notes", label: .onTask)
        )
        _ = try await stores.rules.insert(
            Rule(
                kind: .domain,
                pattern: "tiktok.com",
                label: .offTask,
                scope: .goal(hash: "lab")
            )
        )
        let loaded = try await stores.rules.rules(goalHash: "")
        #expect(loaded.count == 1)
        #expect(loaded.first?.scope == .global)
    }

    @Test("empty table returns an empty list")
    func emptyTable() async throws {
        let stores = try makeStores()
        let loaded = try await stores.rules.rules(goalHash: "anything")
        #expect(loaded.isEmpty)
    }

    @Test("empty pattern is stored and returned")
    func emptyPattern() async throws {
        let stores = try makeStores()
        let inserted = try await stores.rules.insert(
            Rule(kind: .titleContains, pattern: "", label: .offTask)
        )
        let loaded = try await stores.rules.rules(goalHash: nil)
        #expect(loaded == [inserted])
        #expect(inserted.pattern.isEmpty)
        #expect(inserted.id != nil)
    }

    @Test("insert assigns an id and preserves goal scope")
    func insertGoalScope() async throws {
        let stores = try makeStores()
        let inserted = try await stores.rules.insert(
            Rule(
                kind: .domain,
                pattern: "docs.example",
                label: .onTask,
                scope: .goal(hash: "read docs")
            )
        )
        #expect(inserted.id != nil)
        #expect(inserted.scope == .goal(hash: "read docs"))
        let loaded = try await stores.rules.rules(goalHash: "read docs")
        #expect(loaded == [inserted])
    }

    @Test("unknown rule labels are rejected on insert")
    func rejectUnknownLabel() async throws {
        let stores = try makeStores()
        await #expect(throws: StorageError.invalidWrite("rules.label=unknown")) {
            _ = try await stores.rules.insert(
                Rule(kind: .app, pattern: "com.apple.dt.Xcode", label: .unknown)
            )
        }
    }

    @Test("empty goal scope is rejected on insert")
    func rejectEmptyGoalScope() async throws {
        let stores = try makeStores()
        await #expect(throws: StorageError.invalidWrite("rules.scope=")) {
            _ = try await stores.rules.insert(
                Rule(
                    kind: .app,
                    pattern: "com.apple.dt.Xcode",
                    label: .onTask,
                    scope: .goal(hash: "")
                )
            )
        }
    }

    @Test("goal hash global is rejected because it collides with scope global")
    func rejectGlobalHashCollision() async throws {
        let stores = try makeStores()
        await #expect(throws: StorageError.invalidWrite("rules.scope=global")) {
            _ = try await stores.rules.insert(
                Rule(
                    kind: .app,
                    pattern: "com.apple.dt.Xcode",
                    label: .onTask,
                    scope: .goal(hash: "global")
                )
            )
        }
    }

    @Test("malformed stored kind throws invalidRow")
    func malformedKind() async throws {
        let stores = try makeStores()
        try await insertRawRule(stores, kind: "regex", label: "on_task", scope: "global")
        await #expect(throws: StorageError.invalidRow("rules.kind=regex")) {
            _ = try await stores.rules.rules(goalHash: nil)
        }
    }

    @Test("malformed stored label throws invalidRow")
    func malformedLabel() async throws {
        let stores = try makeStores()
        try await insertRawRule(stores, kind: "app", label: "maybe", scope: "global")
        await #expect(throws: StorageError.invalidRow("rules.label=maybe")) {
            _ = try await stores.rules.rules(goalHash: nil)
        }
    }

    @Test("empty stored scope throws invalidRow")
    func emptyStoredScope() async throws {
        let stores = try makeStores()
        try await insertRawRule(stores, kind: "app", label: "on_task", scope: "")
        await #expect(throws: StorageError.invalidRow("rules.scope=")) {
            _ = try await stores.rules.rules(goalHash: "lab")
        }
    }

    @Test("patterns with quotes round-trip")
    func quotedPattern() async throws {
        let stores = try makeStores()
        let inserted = try await stores.rules.insert(
            Rule(kind: .titleContains, pattern: #"lab "final"; DROP"#, label: .onTask)
        )
        let loaded = try await stores.rules.rules(goalHash: nil)
        #expect(loaded == [inserted])
    }

    private func insertRawRule(
        _ stores: StorageTestHarness,
        kind: String,
        label: String,
        scope: String
    ) async throws {
        try await stores.db.write { database in
            try database.execute(
                sql: """
                    INSERT INTO rules (kind, pattern, label, scope)
                    VALUES (?, ?, ?, ?)
                    """,
                arguments: [kind, "pattern", label, scope]
            )
        }
    }
}

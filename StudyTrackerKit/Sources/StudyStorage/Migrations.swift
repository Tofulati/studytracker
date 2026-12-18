import GRDB

/// Registers numbered schema migrations. Never edit a registered migration; add a new one.
enum Migrations {
    /// Identifier for the initial schema (sessions, events, cache, rules, summaries).
    static let init001 = "001_init"

    /// Builds the migrator used by both on-disk and in-memory databases.
    static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration(init001) { db in
            try createSessionsTable(db)
            try createEventsTable(db)
            try createClassificationCacheTable(db)
            try createRulesTable(db)
            try createSummariesTable(db)
        }
        return migrator
    }

    private static func createSessionsTable(_ db: Database) throws {
        try db.create(table: "sessions") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("goal", .text).notNull()
            table.column("started_ts", .integer).notNull()
            table.column("ended_ts", .integer)
            table.column("focus_min", .integer).notNull().defaults(to: 25)
            table.column("break_min", .integer).notNull().defaults(to: 5)
            table.column("long_break_min", .integer).notNull().defaults(to: 15)
            table.column("cycles_done", .integer).notNull().defaults(to: 0)
        }
    }

    private static func createEventsTable(_ db: Database) throws {
        try db.create(table: "events") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("session_id", .integer).notNull()
                .references("sessions", onDelete: .cascade)
            table.column("start_ts", .integer).notNull()
            table.column("end_ts", .integer).notNull()
            table.column("app_name", .text).notNull()
            table.column("bundle_id", .text)
            table.column("window_title", .text)
            table.column("url", .text)
            table.column("phase", .text).notNull()
            table.column("label", .text)
            table.column("label_source", .text)
        }
        try db.create(
            index: "idx_events_session",
            on: "events",
            columns: ["session_id", "start_ts"]
        )
    }

    private static func createClassificationCacheTable(_ db: Database) throws {
        try db.create(table: "classification_cache") { table in
            table.column("goal_hash", .text).notNull()
            table.column("key", .text).notNull()
            table.column("label", .text).notNull()
            table.column("source", .text).notNull()
            table.column("created_ts", .integer).notNull()
            table.primaryKey(["goal_hash", "key"])
        }
    }

    private static func createRulesTable(_ db: Database) throws {
        try db.create(table: "rules") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("kind", .text).notNull()
            table.column("pattern", .text).notNull()
            table.column("label", .text).notNull()
            table.column("scope", .text).notNull().defaults(to: "global")
        }
    }

    private static func createSummariesTable(_ db: Database) throws {
        try db.create(table: "summaries") { table in
            table.column("session_id", .integer).primaryKey()
                .references("sessions", onDelete: .cascade)
            table.column("summary", .text).notNull()
            table.column("todo_json", .text).notNull()
            table.column("model", .text).notNull()
            table.column("created_ts", .integer).notNull()
        }
    }
}

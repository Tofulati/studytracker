import Foundation
import GRDB
import StudyCore

/// GRDB-backed `RuleStore`. Built-in defaults stay in `StudyClassify`, not this table.
public struct RuleRepository: RuleStore, Sendable {
    private let db: any DatabaseWriter

    /// Creates a rule repository that reads and writes through `db`.
    public init(db: any DatabaseWriter) {
        self.db = db
    }

    /// Global rules, plus goal-scoped rules whose hash matches `goalHash`.
    public func rules(goalHash: String?) async throws -> [Rule] {
        try await db.read { database in
            let records =
                try RuleRecord
                .order(Column("id"))
                .fetchAll(database)
            let mapped = try records.map { try $0.toDomain() }
            return mapped.filter { rule in
                switch rule.scope {
                case .global:
                    return true
                case .goal(let hash):
                    guard let goalHash, !goalHash.isEmpty else { return false }
                    return hash == goalHash
                }
            }
        }
    }

    /// Inserts a rule and returns it with its database id.
    @discardableResult
    public func insert(_ rule: Rule) async throws -> Rule {
        if rule.label == .unknown {
            throw StorageError.invalidWrite("rules.label=unknown")
        }
        let scope = try RuleRecord.scopeColumn(for: rule.scope)
        return try await db.write { database in
            var record = RuleRecord(
                id: nil,
                kind: rule.kind.rawValue,
                pattern: rule.pattern,
                label: rule.label.rawValue,
                scope: scope
            )
            try record.insert(database)
            return try record.toDomain()
        }
    }
}

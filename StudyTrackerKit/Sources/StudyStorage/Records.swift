import Foundation
import GRDB
import StudyCore

// Records stay inside StudyStorage. Repositories map them to StudyCore value types.

struct SessionRecord: Codable, FetchableRecord, MutablePersistableRecord, Identifiable, Sendable,
    Equatable
{
    static let databaseTableName = "sessions"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    var id: Int64?
    var goal: String
    var startedTs: Int
    var endedTs: Int?
    var focusMin: Int
    var breakMin: Int
    var longBreakMin: Int
    var cyclesDone: Int

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    func toDomain() -> Session {
        Session(
            id: id,
            goal: goal,
            startedAt: Date(unixSeconds: startedTs),
            endedAt: endedTs.map(Date.init(unixSeconds:)),
            focusMinutes: focusMin,
            breakMinutes: breakMin,
            longBreakMinutes: longBreakMin,
            cyclesDone: cyclesDone
        )
    }

    static func from(_ session: Session) -> SessionRecord {
        SessionRecord(
            id: session.id,
            goal: session.goal,
            startedTs: session.startedAt.unixSeconds,
            endedTs: session.endedAt.map(\.unixSeconds),
            focusMin: session.focusMinutes,
            breakMin: session.breakMinutes,
            longBreakMin: session.longBreakMinutes,
            cyclesDone: session.cyclesDone
        )
    }
}

struct EventRecord: Codable, FetchableRecord, MutablePersistableRecord, Identifiable, Sendable,
    Equatable
{
    static let databaseTableName = "events"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    var id: Int64?
    var sessionId: Int64
    var startTs: Int
    var endTs: Int
    var appName: String
    var bundleId: String?
    var windowTitle: String?
    var url: String?
    var phase: String
    var label: String?
    var labelSource: String?

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    func toDomain() throws -> Event {
        guard let phase = Phase(rawValue: phase) else {
            throw StorageError.invalidRow("events.phase=\(phase)")
        }
        let parsedLabel: Label?
        if let label {
            guard let value = Label(rawValue: label) else {
                throw StorageError.invalidRow("events.label=\(label)")
            }
            parsedLabel = value
        } else {
            parsedLabel = nil
        }
        let parsedSource: LabelSource?
        if let labelSource {
            guard let value = LabelSource(rawValue: labelSource) else {
                throw StorageError.invalidRow("events.label_source=\(labelSource)")
            }
            parsedSource = value
        } else {
            parsedSource = nil
        }
        return Event(
            id: id,
            sessionID: sessionId,
            start: Date(unixSeconds: startTs),
            end: Date(unixSeconds: endTs),
            appName: appName,
            bundleID: bundleId,
            windowTitle: windowTitle,
            url: url,
            phase: phase,
            label: parsedLabel,
            labelSource: parsedSource
        )
    }
}

struct ClassificationCacheRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "classification_cache"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    var goalHash: String
    var key: String
    var label: String
    var source: String
    var createdTs: Int

    func toDomain() throws -> ClassificationCacheEntry {
        guard let parsedLabel = Label(rawValue: label) else {
            throw StorageError.invalidRow("classification_cache.label=\(label)")
        }
        guard parsedLabel != .unknown else {
            throw StorageError.invalidRow("classification_cache.label=\(label)")
        }
        guard let parsedSource = LabelSource(rawValue: source) else {
            throw StorageError.invalidRow("classification_cache.source=\(source)")
        }
        guard parsedSource == .llm || parsedSource == .user else {
            throw StorageError.invalidRow("classification_cache.source=\(source)")
        }
        return ClassificationCacheEntry(
            goalHash: goalHash,
            key: key,
            label: parsedLabel,
            source: parsedSource,
            createdAt: Date(unixSeconds: createdTs)
        )
    }

    static func from(_ entry: ClassificationCacheEntry) -> ClassificationCacheRecord {
        ClassificationCacheRecord(
            goalHash: entry.goalHash,
            key: entry.key,
            label: entry.label.rawValue,
            source: entry.source.rawValue,
            createdTs: entry.createdAt.unixSeconds
        )
    }
}

struct RuleRecord: Codable, FetchableRecord, MutablePersistableRecord, Identifiable, Sendable,
    Equatable
{
    static let databaseTableName = "rules"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    var id: Int64?
    var kind: String
    var pattern: String
    var label: String
    var scope: String

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    func toDomain() throws -> Rule {
        guard let parsedKind = RuleKind(rawValue: kind) else {
            throw StorageError.invalidRow("rules.kind=\(kind)")
        }
        guard let parsedLabel = Label(rawValue: label) else {
            throw StorageError.invalidRow("rules.label=\(label)")
        }
        guard parsedLabel != .unknown else {
            throw StorageError.invalidRow("rules.label=\(label)")
        }
        let parsedScope: RuleScope
        if scope == RuleRecord.globalScope {
            parsedScope = .global
        } else if scope.isEmpty {
            throw StorageError.invalidRow("rules.scope=")
        } else {
            parsedScope = .goal(hash: scope)
        }
        return Rule(
            id: id,
            kind: parsedKind,
            pattern: pattern,
            label: parsedLabel,
            scope: parsedScope
        )
    }

    static func scopeColumn(for scope: RuleScope) throws -> String {
        switch scope {
        case .global:
            return globalScope
        case .goal(let hash):
            if hash.isEmpty || hash == globalScope {
                throw StorageError.invalidWrite("rules.scope=\(hash)")
            }
            return hash
        }
    }

    static let globalScope = "global"
}

struct SummaryRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "summaries"
    static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    var sessionId: Int64
    var summary: String
    var todoJson: String
    var model: String
    var createdTs: Int
}

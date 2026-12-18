import Foundation

/// Failures produced by StudyStorage repositories and row mapping.
public enum StorageError: Error, Sendable, Equatable {
    /// No session row exists for the given id.
    case sessionNotFound(Int64)
    /// A stored column value could not be mapped to a StudyCore type.
    case invalidRow(String)
}

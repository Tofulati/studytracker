import Foundation

/// Provides the current wall-clock time without calling `Date()` at use sites.
///
/// Logic modules inject a `TimeSource` so tests can freeze or advance time.
/// Sleeping uses Swift's `Clock` separately (`ContinuousClock` / `TestClock`).
public protocol TimeSource: Sendable {
    /// The current instant according to this source.
    var now: Date { get }
}

/// Wall clock backed by the system clock.
///
/// This is the only StudyCore type allowed to call `Date()` directly.
public struct SystemTimeSource: TimeSource {
    /// Creates a system-backed time source.
    public init() {}

    /// Current system date and time.
    public var now: Date { Date() }
}

/// Time source that always returns a fixed instant (unit tests).
public struct FixedTimeSource: TimeSource {
    /// Frozen instant returned by every read.
    public let now: Date

    /// Creates a time source locked to `now`.
    public init(_ now: Date) {
        self.now = now
    }
}

extension Date {
    /// Whole Unix seconds since 1970-01-01 UTC (database boundary).
    public var unixSeconds: Int {
        Int(timeIntervalSince1970)
    }

    /// Builds a `Date` from integer Unix seconds UTC.
    public init(unixSeconds: Int) {
        self.init(timeIntervalSince1970: TimeInterval(unixSeconds))
    }
}

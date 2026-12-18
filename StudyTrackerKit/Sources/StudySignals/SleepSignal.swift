import AppKit
import Foundation

/// Yields when the Mac is about to sleep (`NSWorkspace.willSleepNotification`).
public protocol SleepSignalProviding: Sendable {
    /// Stream of sleep-imminent events. Ends when cancelled or the provider finishes.
    func sleepEvents() -> AsyncStream<Void>
}

/// Never emits; used in unit tests.
public struct NoSleepSignal: SleepSignalProviding {
    /// Creates a silent sleep signal.
    public init() {}

    /// Empty finished stream.
    public func sleepEvents() -> AsyncStream<Void> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
}

/// Observes `NSWorkspace.willSleepNotification` on the workspace notification center.
public final class SystemSleepSignal: SleepSignalProviding, @unchecked Sendable {
    private let center: NotificationCenter

    /// Creates a sleep observer. Defaults to `NSWorkspace.shared.notificationCenter`.
    public init(center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.center = center
    }

    /// Live stream of `NSWorkspace.willSleepNotification` events.
    public func sleepEvents() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let box = ObserverTokenBox()
            box.token = self.center.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: nil
            ) { _ in
                continuation.yield()
            }
            continuation.onTermination = { _ in
                if let token = box.token {
                    self.center.removeObserver(token)
                }
            }
        }
    }
}

/// Holds a non-Sendable observer token for cleanup from a `@Sendable` termination handler.
private final class ObserverTokenBox: @unchecked Sendable {
    var token: (any NSObjectProtocol)?
}

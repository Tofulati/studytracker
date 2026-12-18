import Foundation
import Observation

/// `@MainActor` UI state. Phase 0 holds no session data yet.
@MainActor
@Observable
final class AppModel {
    /// Shared environment reserved for future dependency injection.
    let environment: AppEnvironment

    /// Creates an app model with a fresh composition root.
    ///
    /// A parameterless overload is used instead of a default argument because
    /// the app target enables default MainActor isolation: default-argument
    /// expressions are evaluated in a nonisolated context and cannot call
    /// `AppEnvironment()` safely.
    init() {
        self.environment = AppEnvironment()
    }

    /// Creates an app model with the given composition root (tests / wiring).
    init(environment: AppEnvironment) {
        self.environment = environment
    }
}

import AppKit
import Foundation
import StudyCore

/// Reads the frontmost app via `NSWorkspace` (no Accessibility permission).
public struct SystemFrontmostApp: FrontmostAppProviding, Sendable {
    /// Creates a frontmost-app reader.
    public init() {}

    /// Current frontmost application, or `nil` if none is available.
    public func frontmostApp() -> FrontmostAppInfo? {
        // NSWorkspace.shared.frontmostApplication
        guard let app = NSWorkspace.shared.frontmostApplication else {
            return nil
        }
        let name = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
        return FrontmostAppInfo(
            appName: name,
            bundleID: app.bundleIdentifier,
            processID: app.processIdentifier
        )
    }
}

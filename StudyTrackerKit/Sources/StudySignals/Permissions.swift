import ApplicationServices
import Foundation
import StudyCore

/// System TCC checks for permissions the app may need.
///
/// Phase 1 uses Accessibility. Other kinds return `.unknown` until later phases wire them.
public struct SystemPermissions: PermissionChecking, Sendable {
    /// Creates a system permission checker.
    public init() {}

    /// Current status without necessarily prompting.
    public func status(of permission: PermissionKind) -> PermissionStatus {
        switch permission {
        case .accessibility:
            // AXIsProcessTrusted
            return AXIsProcessTrusted() ? .granted : .notDetermined
        case .camera, .screenRecording, .automation, .notifications:
            return .unknown
        }
    }

    /// Requests the permission (may show a system dialog).
    public func request(_ permission: PermissionKind) async -> PermissionStatus {
        switch permission {
        case .accessibility:
            // AXIsProcessTrustedWithOptions — use the string key to avoid a Swift 6
            // concurrency warning on kAXTrustedCheckOptionPrompt.
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            return status(of: .accessibility)
        case .camera, .screenRecording, .automation, .notifications:
            return .unknown
        }
    }
}

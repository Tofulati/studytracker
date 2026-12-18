import ApplicationServices
import Foundation
import StudyCore
import os

/// Reads the focused window title via the Accessibility API.
public struct SystemWindowTitle: WindowTitleProviding, Sendable {
    private let logger = Logger(
        subsystem: "com.studytracker.StudySignals",
        category: "WindowTitle"
    )
    private let messagingTimeoutSeconds: Float
    private let redactedBundleIDs: Set<String>

    /// Creates a window-title reader.
    ///
    /// - Parameters:
    ///   - messagingTimeoutSeconds: Per-element AX timeout (`AXUIElementSetMessagingTimeout`).
    ///   - redactedBundleIDs: Bundle IDs whose titles are replaced with `[redacted]`.
    public init(
        messagingTimeoutSeconds: Float = 0.5,
        redactedBundleIDs: Set<String> = []
    ) {
        self.messagingTimeoutSeconds = messagingTimeoutSeconds
        self.redactedBundleIDs = redactedBundleIDs
    }

    /// Title for `processID`, or `nil` when Accessibility is missing or the call fails.
    public func windowTitle(processID: Int32) -> String? {
        // AXIsProcessTrusted — fail closed so we never debug empty titles for an hour.
        guard AXIsProcessTrusted() else {
            logger.warning("Accessibility not trusted; skipping window title")
            return nil
        }

        // AXUIElementCreateApplication
        let appElement = AXUIElementCreateApplication(processID)
        // AXUIElementSetMessagingTimeout — keep an unresponsive app from stalling the poll.
        _ = AXUIElementSetMessagingTimeout(appElement, messagingTimeoutSeconds)

        guard let window = copyAXElement(appElement, attribute: kAXFocusedWindowAttribute as String)
        else {
            return nil
        }
        guard let title = copyString(window, attribute: kAXTitleAttribute as String) else {
            return nil
        }
        if title.isEmpty {
            return nil
        }
        return title
    }

    /// Applies redaction for configured sensitive bundle IDs.
    public func redactedTitle(bundleID: String?, title: String?) -> String? {
        guard let title else { return nil }
        if let bundleID, redactedBundleIDs.contains(bundleID) {
            return "[redacted]"
        }
        return title
    }

    private func copyAXElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        guard let value = copyAttribute(element, attribute: attribute) else {
            return nil
        }
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        // Accessibility returns CFTypeRef; downcast after CFGetTypeID (avoids as!).
        return unsafeDowncast(value as AnyObject, to: AXUIElement.self)
    }

    private func copyString(_ element: AXUIElement, attribute: String) -> String? {
        guard let value = copyAttribute(element, attribute: attribute) else {
            return nil
        }
        guard CFGetTypeID(value) == CFStringGetTypeID() else {
            return nil
        }
        return value as? String
    }

    private func copyAttribute(_ element: AXUIElement, attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        // AXUIElementCopyAttributeValue
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard error == .success else {
            return nil
        }
        return value
    }
}

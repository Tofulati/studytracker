import AppKit
import ApplicationServices
import SwiftUI

/// Menu-bar entry point. Phase 0: placeholder title and Accessibility probe only.
@main
struct StudyTrackerApp: App {
    @State private var accessibilityTrusted = AXIsProcessTrusted()

    var body: some Scene {
        MenuBarExtra("Study", systemImage: "book") {
            Text("Study Tracker — Phase 0")
            Divider()
            Text(accessibilityTrusted ? "Accessibility: trusted" : "Accessibility: not trusted")
            Button("Request Accessibility…") {
                requestAccessibilityPrompt()
                accessibilityTrusted = AXIsProcessTrusted()
            }
            Divider()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    /// Calls `AXIsProcessTrustedWithOptions` with the prompt option (Phase 0 probe only).
    private func requestAccessibilityPrompt() {
        let options =
            [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}

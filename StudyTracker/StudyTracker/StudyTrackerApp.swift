import AppKit
import SwiftUI

/// Menu-bar entry point. Phase 1: Accessibility status plus DEBUG collector controls.
@main
struct StudyTrackerApp: App {
    @State private var model = AppModel.live()

    var body: some Scene {
        MenuBarExtra("Study", systemImage: "book") {
            if let error = model.bootstrapError {
                Text("Setup failed")
                Text(error)
                    .lineLimit(3)
                Divider()
            } else {
                Text(
                    model.accessibilityTrusted
                        ? "Accessibility: trusted" : "Accessibility: not trusted")
                Button("Request Accessibility…") {
                    Task { await model.requestAccessibility() }
                }
                Divider()
                #if DEBUG
                    Text(model.isCollecting ? "Collector: running" : "Collector: stopped")
                    if let status = model.statusMessage {
                        Text(status)
                            .lineLimit(2)
                    }
                    Button("Start Logging") {
                        Task { await model.startDebugLogging() }
                    }
                    .disabled(model.isCollecting || model.environment == nil)
                    Button("Stop Logging") {
                        Task { await model.stopDebugLogging() }
                    }
                    .disabled(!model.isCollecting)
                    Divider()
                #endif
            }
            Button("Quit") {
                Task {
                    if model.isCollecting {
                        await model.stopDebugLogging()
                    }
                    NSApplication.shared.terminate(nil)
                }
            }
        }
    }
}

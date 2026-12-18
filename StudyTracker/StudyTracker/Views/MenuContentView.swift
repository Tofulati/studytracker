import AppKit
import StudySession
import SwiftUI

/// Menu-bar panel: session controls, Accessibility status, quit (spec §11 Phase 2 subset).
struct MenuContentView: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error = model.bootstrapError {
                Text("Setup failed")
                    .font(.headline)
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            } else if model.isSessionActive {
                sessionSection
            } else {
                Button("Start session…") {
                    model.presentStartSession()
                    openWindow(id: AppWindowID.startSession)
                }
                .keyboardShortcut("n", modifiers: [.command])
            }

            if let status = model.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            Divider()

            statusSection

            Divider()

            Button("Quit") {
                Task {
                    await model.prepareToQuit()
                    NSApplication.shared.terminate(nil)
                }
            }
            .keyboardShortcut("q", modifiers: [.command])
        }
        .padding(12)
        .frame(minWidth: 260)
    }

    @ViewBuilder
    private var sessionSection: some View {
        Text(model.menuBarTitle)
            .font(.title2.monospacedDigit())

        if let goal = model.snapshot.goal {
            Text("Goal: \(goal)")
                .font(.subheadline)
                .lineLimit(2)
        }

        Text("Cycles: \(model.snapshot.cyclesDone)")
            .font(.caption)
            .foregroundStyle(.secondary)

        switch model.snapshot.pendingDecision {
        case .idleReturn:
            Text("You were idle. Resume or end?")
                .font(.caption)
            HStack {
                Button("Resume") { Task { await model.resume() } }
                Button("End session", role: .destructive) {
                    Task { await model.endSession() }
                }
            }
        case .afterWake:
            Text("Mac woke from sleep. Resume or end?")
                .font(.caption)
            HStack {
                Button("Resume") { Task { await model.resume() } }
                Button("End session", role: .destructive) {
                    Task { await model.endSession() }
                }
            }
        case .none:
            HStack {
                if isPaused {
                    Button("Resume") { Task { await model.resume() } }
                } else {
                    Button("Pause") { Task { await model.pause() } }
                }
                Button("Skip") { Task { await model.skip() } }
            }
            Button("End session", role: .destructive) {
                Task { await model.endSession() }
            }
        }
    }

    private var isPaused: Bool {
        if case .paused = model.snapshot.pomodoroState { return true }
        return false
    }

    @ViewBuilder
    private var statusSection: some View {
        Text(
            model.accessibilityTrusted
                ? "Accessibility: OK" : "Accessibility: Needs access…"
        )
        .font(.caption)
        if !model.accessibilityTrusted {
            Button("Request Accessibility…") {
                Task { await model.requestAccessibility() }
            }
        }
        // Ollama / model status arrive in Phase 3+.
    }
}

/// Stable window identifiers used with `openWindow` / `Window`.
enum AppWindowID {
    static let startSession = "start-session"
}

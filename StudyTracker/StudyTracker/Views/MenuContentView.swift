import AppKit
import StudySession
import SwiftUI

/// Menu-bar panel: all session interaction lives here (no pop-out windows).
struct MenuContentView: View {
    @Bindable var model: AppModel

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
                startSessionSection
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
        .onAppear {
            model.prepareStartForm()
        }
    }

    /// Goal entry and Start — stays inside the menu-bar panel.
    @ViewBuilder
    private var startSessionSection: some View {
        Text("Start session")
            .font(.headline)

        Text("What are you working on?")
            .font(.caption)
            .foregroundStyle(.secondary)

        TextField("Goal", text: $model.goalDraft)
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                Task { await model.startSession() }
            }

        Button("Start") {
            Task { await model.startSession() }
        }
        .keyboardShortcut(.defaultAction)
        .disabled(
            model.goalDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || model.isSessionActive)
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

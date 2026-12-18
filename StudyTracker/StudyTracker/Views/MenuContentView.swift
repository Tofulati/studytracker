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

            if model.bootstrapError == nil {
                Divider()
                settingsSection
            }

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
        .frame(minWidth: 280)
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

    /// In-panel Settings for Phase 2 debugging (no pop-out window).
    @ViewBuilder
    private var settingsSection: some View {
        DisclosureGroup("Settings") {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    timingRow(title: "Focus (sec)", value: $model.timing.focusSeconds)
                    timingRow(title: "Break (sec)", value: $model.timing.breakSeconds)
                    timingRow(title: "Long break (sec)", value: $model.timing.longBreakSeconds)
                    timingRow(title: "Idle pause (sec)", value: $model.timing.idleSeconds)

                    Text("Applied when the next session starts.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    HStack {
                        Button("Save") { model.saveTiming() }
                        Button("Defaults") { model.resetTimingToDefaults() }
                    }

                    #if DEBUG
                        Button("Debug fast (15s / 5s / 10s)") {
                            model.applyDebugFastTiming()
                        }
                    #endif
                }
                .disabled(model.isSessionActive)

                Divider()

                Toggle("Debug log", isOn: Bindable(model.debugLog).isEnabled)
                Text(debugLogHelpText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if model.debugLog.isEnabled {
                    ScrollView {
                        Text(
                            model.debugLog.lines.isEmpty
                                ? "(no lines yet)"
                                : model.debugLog.lines.joined(separator: "\n")
                        )
                        .font(.system(.caption2, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                    }
                    .frame(minHeight: 72, maxHeight: 140)

                    Button("Clear log") {
                        model.debugLog.clear()
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private var debugLogHelpText: String {
        if model.debugLog.isEnabled {
            return """
                Recent activity below. For system debug logs: \
                log stream --predicate 'subsystem == "tofulati.StudyTracker"' --level debug
                """
        }
        return "Off — enable to mirror session/ingest lines here."
    }

    private func timingRow(title: String, value: Binding<Int>) -> some View {
        HStack {
            Text(title)
                .font(.caption)
            Spacer()
            TextField("", value: value, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 72)
                .multilineTextAlignment(.trailing)
        }
    }
}

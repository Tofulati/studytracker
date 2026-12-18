import AppKit
import SwiftUI

/// Start-session window: goal field pre-filled with the last goal (spec §11).
///
/// Phase 4 will add carry-over to-do checkboxes here.
struct StartSessionView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Start session")
                .font(.title2)

            Text("What are you working on?")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField("Goal", text: $model.goalDraft)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    Task { await confirm() }
                }

            if let status = model.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    model.isStartSessionPresented = false
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Start") {
                    Task { await confirm() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(
                    model.goalDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || model.isSessionActive)
            }
        }
        .padding(20)
        .frame(minWidth: 360)
        .onAppear {
            model.goalDraft =
                UserDefaults.standard.string(forKey: AppModel.lastGoalKey) ?? model.goalDraft
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func confirm() async {
        await model.startSession()
        if model.isSessionActive {
            dismiss()
        }
    }
}

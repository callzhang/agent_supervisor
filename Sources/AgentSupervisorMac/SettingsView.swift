import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: SupervisorStore

    var body: some View {
        Form {
            Section("Run Parameters") {
                TextField("Prompt", text: $store.configuration.prompt, axis: .vertical)
                    .lineLimit(3...6)
                TextField("Workdir", text: $store.configuration.workdir)
                TextField("Codex Bin", text: $store.configuration.codexBin)
                TextField("Model", text: $store.configuration.model)
                TextField("Done Marker", text: $store.configuration.doneMarker)
                TextField("Done Command", text: $store.configuration.doneCommand)
                TextField("Resume Session ID", text: $store.configuration.resumeSessionID)
            }

            Section("Loop Control") {
                Stepper("Max Iterations: \(store.configuration.maxIterations)", value: $store.configuration.maxIterations, in: 1...20)
                Stepper("Repeat Threshold: \(store.configuration.repeatThreshold)", value: $store.configuration.repeatThreshold, in: 1...5)
                Picker("Auto Mode", selection: $store.configuration.autoMode) {
                    ForEach(AutoMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                Toggle("Start by resuming last session", isOn: $store.configuration.startByResumingLastSession)
                Text(store.configuration.autoMode.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Resume Prompt") {
                TextEditor(text: $store.configuration.resumePrompt)
                    .frame(minHeight: 120)
                    .font(.body)
            }

            Section("Development") {
                Button("Use Mock Codex In This Repo") {
                    let mockPath = URL(fileURLWithPath: store.configuration.workdir, isDirectory: true)
                        .appendingPathComponent("scripts/mock_codex")
                        .path
                    store.configuration.codexBin = mockPath
                    store.configuration.startByResumingLastSession = false
                    store.configuration.resumeSessionID = ""
                    if store.configuration.doneMarker.isEmpty {
                        store.configuration.doneMarker = "TASK_DONE"
                    }
                }

                Button("Reset Config To Defaults") {
                    store.configuration = .default
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
    }
}

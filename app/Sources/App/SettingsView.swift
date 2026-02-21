import SwiftUI

struct SettingsView: View {
    let initialSettings: AppSettings
    let dotEnvPath: String
    let onSave: (AppSettings) -> String?
    let onClose: () -> Void

    @State private var pasteMode: PasteMode
    @State private var formatterModel: String
    @State private var formatterAPIBase: String
    @State private var formatterAPIKey: String
    @State private var statusMessage: String?

    init(
        initialSettings: AppSettings,
        dotEnvPath: String,
        onSave: @escaping (AppSettings) -> String?,
        onClose: @escaping () -> Void
    ) {
        self.initialSettings = initialSettings
        self.dotEnvPath = dotEnvPath
        self.onSave = onSave
        self.onClose = onClose

        _pasteMode = State(initialValue: initialSettings.pasteMode)
        _formatterModel = State(initialValue: initialSettings.formatterModel)
        _formatterAPIBase = State(initialValue: initialSettings.formatterAPIBase)
        _formatterAPIKey = State(initialValue: initialSettings.formatterAPIKey)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("DictateMD Settings")
                .font(.title3.weight(.semibold))

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Paste mode")
                    Picker("Paste mode", selection: $pasteMode) {
                        ForEach(PasteMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                }

                GridRow {
                    Text("DSPy model")
                    TextField("openai/gpt-4o-mini", text: $formatterModel)
                        .textFieldStyle(.roundedBorder)
                }

                GridRow {
                    Text("DSPy API base")
                    TextField("https://api.example.com/v1", text: $formatterAPIBase)
                        .textFieldStyle(.roundedBorder)
                }

                GridRow {
                    Text("DSPy API key")
                    SecureField("sk-...", text: $formatterAPIKey)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Text("Formatter values are persisted in .env at: \(dotEnvPath)")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            Text("Hotkey remains locked to Option+Space for MVP.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if let statusMessage {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Save") {
                    save()
                }
                .buttonStyle(.borderedProminent)

                Button("Close") {
                    onClose()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .frame(width: 560)
    }

    private func save() {
        let normalizedModel = formatterModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedModel.isEmpty else {
            statusMessage = "DSPy model cannot be empty."
            return
        }

        let updated = AppSettings(
            pasteMode: pasteMode,
            formatterModel: normalizedModel,
            formatterAPIBase: formatterAPIBase.trimmingCharacters(in: .whitespacesAndNewlines),
            formatterAPIKey: formatterAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        if let error = onSave(updated) {
            statusMessage = error
        } else {
            statusMessage = "Settings saved. Changes apply to the next run."
        }
    }
}

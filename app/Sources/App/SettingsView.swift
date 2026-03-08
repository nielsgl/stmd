import Combine
import SwiftUI

enum SettingsTestID {
    static let window = "stmd.settings.window"
    static let onboardingSection = "stmd.settings.onboarding.section"
    static let onboardingDownloadRecommended = "stmd.settings.onboarding.downloadRecommended"
    static let onboardingRefresh = "stmd.settings.onboarding.refresh"
    static let modelCatalogSection = "stmd.settings.modelCatalog.section"
    static let modelCatalogRefresh = "stmd.settings.modelCatalog.refresh"
    static let modelCatalogCancelDownload = "stmd.settings.modelCatalog.cancelDownload"
    static let pipelineModePicker = "stmd.settings.pipelineMode.picker"
    static let saveButton = "stmd.settings.save"
    static let testConfigurationButton = "stmd.settings.testConfiguration"
    static let closeButton = "stmd.settings.close"

    static func modelRow(_ modelID: String) -> String {
        "stmd.settings.model.\(modelID).row"
    }

    static func modelUseButton(_ modelID: String) -> String {
        "stmd.settings.model.\(modelID).use"
    }

    static func modelDeleteButton(_ modelID: String) -> String {
        "stmd.settings.model.\(modelID).delete"
    }

    static func modelDownloadButton(_ modelID: String) -> String {
        "stmd.settings.model.\(modelID).download"
    }
}

struct SettingsView: View {
    let initialSettings: AppSettings
    let dotEnvPath: String
    let initialModelCatalog: [ModelCatalogEntry]
    let initialModelProgress: ModelDownloadProgress?
    let showOnboarding: Bool
    let onSave: (AppSettings) -> [String]
    let onTestConfiguration: (AppSettings) -> [String]
    let onRefreshModels: () -> [ModelCatalogEntry]
    let onDownloadRecommendedModel: () async -> String
    let onDownloadModel: (String) async -> String
    let onDeleteModel: (String) -> String
    let onSelectModel: (String) -> String
    let onCancelModelDownload: (String) -> Void
    let onGetDownloadProgress: () -> ModelDownloadProgress?
    let onClose: () -> Void

    @State private var pasteMode: PasteMode
    @State private var formatterModel: String
    @State private var formatterAPIBase: String
    @State private var formatterAPIKey: String
    @State private var sttEngineDefault: TranscriptionEngineType
    @State private var whisperKitCLIPath: String
    @State private var whisperKitModelMode: WhisperKitModelMode
    @State private var whisperKitModelPreset: WhisperKitModelPreset
    @State private var whisperKitCustomModelID: String
    @State private var whisperKitModelPath: String
    @State private var sherpaOnnxCLIPath: String
    @State private var sherpaOnnxModelPath: String
    @State private var selectedModelID: String
    @State private var pipelineMode: PipelineMode
    @State private var autoDownloadRecommendedModelOnFirstRun: Bool
    @State private var modelUnloadTimeout: ModelUnloadTimeout
    @State private var artifactLoggingEnabled: Bool
    @State private var modelCatalog: [ModelCatalogEntry]
    @State private var modelDownloadProgress: ModelDownloadProgress?
    @State private var statusMessage: String?
    @State private var validationMessages: [String] = []

    init(
        initialSettings: AppSettings,
        dotEnvPath: String,
        initialModelCatalog: [ModelCatalogEntry],
        initialModelProgress: ModelDownloadProgress?,
        showOnboarding: Bool,
        onSave: @escaping (AppSettings) -> [String],
        onTestConfiguration: @escaping (AppSettings) -> [String],
        onRefreshModels: @escaping () -> [ModelCatalogEntry],
        onDownloadRecommendedModel: @escaping () async -> String,
        onDownloadModel: @escaping (String) async -> String,
        onDeleteModel: @escaping (String) -> String,
        onSelectModel: @escaping (String) -> String,
        onCancelModelDownload: @escaping (String) -> Void,
        onGetDownloadProgress: @escaping () -> ModelDownloadProgress?,
        onClose: @escaping () -> Void
    ) {
        self.initialSettings = initialSettings
        self.dotEnvPath = dotEnvPath
        self.initialModelCatalog = initialModelCatalog
        self.initialModelProgress = initialModelProgress
        self.showOnboarding = showOnboarding
        self.onSave = onSave
        self.onTestConfiguration = onTestConfiguration
        self.onRefreshModels = onRefreshModels
        self.onDownloadRecommendedModel = onDownloadRecommendedModel
        self.onDownloadModel = onDownloadModel
        self.onDeleteModel = onDeleteModel
        self.onSelectModel = onSelectModel
        self.onCancelModelDownload = onCancelModelDownload
        self.onGetDownloadProgress = onGetDownloadProgress
        self.onClose = onClose

        _pasteMode = State(initialValue: initialSettings.pasteMode)
        _formatterModel = State(initialValue: initialSettings.formatterModel)
        _formatterAPIBase = State(initialValue: initialSettings.formatterAPIBase)
        _formatterAPIKey = State(initialValue: initialSettings.formatterAPIKey)
        _sttEngineDefault = State(initialValue: initialSettings.sttEngineDefault)
        _whisperKitCLIPath = State(initialValue: initialSettings.whisperKitCLIPath)
        _whisperKitModelMode = State(initialValue: initialSettings.whisperKitModelMode)
        _whisperKitModelPreset = State(initialValue: initialSettings.whisperKitModelPreset)
        _whisperKitCustomModelID = State(initialValue: initialSettings.whisperKitCustomModelID)
        _whisperKitModelPath = State(initialValue: initialSettings.whisperKitModelPath)
        _sherpaOnnxCLIPath = State(initialValue: initialSettings.sherpaOnnxCLIPath)
        _sherpaOnnxModelPath = State(initialValue: initialSettings.sherpaOnnxModelPath)
        _selectedModelID = State(initialValue: initialSettings.selectedModelID)
        _pipelineMode = State(initialValue: initialSettings.pipelineMode)
        _autoDownloadRecommendedModelOnFirstRun = State(initialValue: initialSettings.autoDownloadRecommendedModelOnFirstRun)
        _modelUnloadTimeout = State(initialValue: initialSettings.modelUnloadTimeout)
        _artifactLoggingEnabled = State(initialValue: initialSettings.artifactLoggingEnabled)
        _modelCatalog = State(initialValue: initialModelCatalog)
        _modelDownloadProgress = State(initialValue: initialModelProgress)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("DictateMD Settings")
                .font(.title3.weight(.semibold))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if shouldShowOnboarding {
                        onboardingSection
                    }
                    modelCatalogSection
                    formatterSection
                    sttSection
                    loggingSection
                }
            }

            Text("Runtime fallback values are persisted in .env at: \(dotEnvPath)")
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

            ForEach(validationMessages, id: \.self) { item in
                Text("• \(item)")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            HStack {
                Button("Save") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(SettingsTestID.saveButton)

                Button("Test Configuration") {
                    testConfiguration()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier(SettingsTestID.testConfigurationButton)

                Button("Close") {
                    onClose()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier(SettingsTestID.closeButton)
            }
        }
        .padding(16)
        .frame(width: 640, height: 640)
        .accessibilityIdentifier(SettingsTestID.window)
        .onAppear {
            syncModelState()
        }
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { _ in
            syncModelState()
        }
    }

    private var onboardingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Parakeet Onboarding")
                .font(.headline)
            Text("No local STT model is installed. Recommended: Parakeet V3 int8.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack {
                Button("Download Recommended Model") {
                    Task {
                        statusMessage = await onDownloadRecommendedModel()
                        modelCatalog = onRefreshModels()
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier(SettingsTestID.onboardingDownloadRecommended)

                Button("Refresh") {
                    modelCatalog = onRefreshModels()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier(SettingsTestID.onboardingRefresh)
            }
        }
        .accessibilityIdentifier(SettingsTestID.onboardingSection)
    }

    private var shouldShowOnboarding: Bool {
        showOnboarding || !modelCatalog.contains(where: { $0.isDownloaded })
    }

    private var modelCatalogSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Model Catalog")
                .font(.headline)

            if let modelDownloadProgress {
                Text("Download: \(modelDownloadProgress.modelID) \(Int(modelDownloadProgress.percentage))% (\(modelDownloadProgress.phase.rawValue))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ProgressView(value: max(0, min(1, modelDownloadProgress.percentage / 100)))
                    .progressViewStyle(.linear)
            }

            ForEach(modelCatalog) { model in
                HStack {
                    Text(model.name + (model.isRecommended ? " (Recommended)" : ""))
                    Spacer()
                    Text(model.isDownloaded ? "Installed" : "\(model.sizeMB) MB")
                        .foregroundStyle(.secondary)
                    if model.isDownloaded {
                        Button("Use") {
                            statusMessage = onSelectModel(model.id)
                            selectedModelID = model.id
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier(SettingsTestID.modelUseButton(model.id))
                        Button("Delete") {
                            statusMessage = onDeleteModel(model.id)
                            modelCatalog = onRefreshModels()
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier(SettingsTestID.modelDeleteButton(model.id))
                    } else {
                        Button("Download") {
                            Task {
                                statusMessage = await onDownloadModel(model.id)
                                syncModelState()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isDownloadInProgress)
                        .accessibilityIdentifier(SettingsTestID.modelDownloadButton(model.id))
                    }
                }
                .accessibilityIdentifier(SettingsTestID.modelRow(model.id))
            }

            HStack {
                Button("Refresh Catalog") {
                    modelCatalog = onRefreshModels()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier(SettingsTestID.modelCatalogRefresh)

                if let modelDownloadProgress {
                    Button("Cancel Active Download") {
                        onCancelModelDownload(modelDownloadProgress.modelID)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(SettingsTestID.modelCatalogCancelDownload)
                }
            }
        }
        .accessibilityIdentifier(SettingsTestID.modelCatalogSection)
    }

    private var isDownloadInProgress: Bool {
        guard let modelDownloadProgress else {
            return false
        }
        return modelDownloadProgress.phase == .downloading || modelDownloadProgress.phase == .extracting
    }

    private var formatterSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Formatter")
                .font(.headline)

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
                    Text("Pipeline mode")
                    Picker("Pipeline mode", selection: $pipelineMode) {
                        ForEach(PipelineMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier(SettingsTestID.pipelineModePicker)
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
        }
    }

    private var sttSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Speech To Text")
                .font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Default engine")
                    Picker("Default engine", selection: $sttEngineDefault) {
                        ForEach(TranscriptionEngineType.allCases, id: \.self) { engine in
                            Text(engine.displayName).tag(engine)
                        }
                    }
                    .labelsHidden()
                }

                GridRow {
                    Text("WhisperKit CLI")
                    TextField("whisperkit-cli or /path/to/whisperkit-cli", text: $whisperKitCLIPath)
                        .textFieldStyle(.roundedBorder)
                }

                GridRow {
                    Text("WhisperKit model source")
                    Picker("WhisperKit model source", selection: $whisperKitModelMode) {
                        Text("Preset").tag(WhisperKitModelMode.preset)
                        Text("Custom model ID").tag(WhisperKitModelMode.customModelID)
                        Text("Local model path").tag(WhisperKitModelMode.localModelPath)
                    }
                    .labelsHidden()
                }

                if whisperKitModelMode == .preset {
                    GridRow {
                        Text("WhisperKit preset")
                        Picker("WhisperKit preset", selection: $whisperKitModelPreset) {
                            ForEach(WhisperKitModelPreset.allCases, id: \.self) { preset in
                                Text(preset.displayName).tag(preset)
                            }
                        }
                        .labelsHidden()
                    }
                }

                if whisperKitModelMode == .customModelID {
                    GridRow {
                        Text("WhisperKit model ID")
                        TextField("large-v3", text: $whisperKitCustomModelID)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                if whisperKitModelMode == .localModelPath {
                    GridRow {
                        Text("WhisperKit model path")
                        TextField("/path/to/model", text: $whisperKitModelPath)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                GridRow {
                    Text("Sherpa CLI")
                    TextField("sherpa-onnx or /path/to/sherpa-onnx", text: $sherpaOnnxCLIPath)
                        .textFieldStyle(.roundedBorder)
                }

                GridRow {
                    Text("Sherpa model path")
                    TextField("/path/to/model.nemo", text: $sherpaOnnxModelPath)
                        .textFieldStyle(.roundedBorder)
                }

                GridRow {
                    Text("Selected model")
                    Picker("Selected model", selection: $selectedModelID) {
                        Text("None").tag("")
                        ForEach(modelCatalog.filter(\.isDownloaded)) { model in
                            Text(model.name).tag(model.id)
                        }
                    }
                    .labelsHidden()
                }

                GridRow {
                    Text("Model unload")
                    Picker("Model unload", selection: $modelUnloadTimeout) {
                        ForEach(ModelUnloadTimeout.allCases, id: \.self) { timeout in
                            Text(timeout.displayName).tag(timeout)
                        }
                    }
                    .labelsHidden()
                }
            }
        }
    }

    private var loggingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Run Artifacts")
                .font(.headline)

            Toggle("Write transcript/formatter/metrics sidecars next to recordings", isOn: $artifactLoggingEnabled)
            Toggle("Auto-download recommended model on first run", isOn: $autoDownloadRecommendedModelOnFirstRun)

            Text("When enabled, each recording writes <base>.transcript.json, <base>.formatter.json, and <base>.metrics.json.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func save() {
        let normalizedModel = formatterModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedModel.isEmpty else {
            statusMessage = "DSPy model cannot be empty."
            return
        }

        let updated = makeSettings()
        let inlineWarnings = buildInlineWarnings(settings: updated)
        let runtimeWarnings = onSave(updated)
        validationMessages = inlineWarnings + runtimeWarnings

        if validationMessages.isEmpty {
            statusMessage = "Settings saved. Changes apply to the next run."
        } else {
            statusMessage = "Settings saved with warnings. Use Test Configuration before running."
        }
    }

    private func testConfiguration() {
        let updated = makeSettings()
        let inlineWarnings = buildInlineWarnings(settings: updated)
        let runtimeWarnings = onTestConfiguration(updated)
        validationMessages = inlineWarnings + runtimeWarnings

        if validationMessages.isEmpty {
            statusMessage = "Configuration check passed."
        } else {
            statusMessage = "Configuration check found issues."
        }
    }

    private func makeSettings() -> AppSettings {
        AppSettings(
            pasteMode: pasteMode,
            formatterModel: formatterModel.trimmingCharacters(in: .whitespacesAndNewlines),
            formatterAPIBase: formatterAPIBase.trimmingCharacters(in: .whitespacesAndNewlines),
            formatterAPIKey: formatterAPIKey.trimmingCharacters(in: .whitespacesAndNewlines),
            sttEngineDefault: sttEngineDefault,
            whisperKitCLIPath: whisperKitCLIPath.trimmingCharacters(in: .whitespacesAndNewlines),
            whisperKitModelMode: whisperKitModelMode,
            whisperKitModelPreset: whisperKitModelPreset,
            whisperKitCustomModelID: whisperKitCustomModelID.trimmingCharacters(in: .whitespacesAndNewlines),
            whisperKitModelPath: whisperKitModelPath.trimmingCharacters(in: .whitespacesAndNewlines),
            sherpaOnnxCLIPath: sherpaOnnxCLIPath.trimmingCharacters(in: .whitespacesAndNewlines),
            sherpaOnnxModelPath: sherpaOnnxModelPath.trimmingCharacters(in: .whitespacesAndNewlines),
            selectedModelID: selectedModelID.trimmingCharacters(in: .whitespacesAndNewlines),
            pipelineMode: pipelineMode,
            autoDownloadRecommendedModelOnFirstRun: autoDownloadRecommendedModelOnFirstRun,
            modelUnloadTimeout: modelUnloadTimeout,
            artifactLoggingEnabled: artifactLoggingEnabled
        )
    }

    private func buildInlineWarnings(settings: AppSettings) -> [String] {
        var warnings: [String] = []

        if settings.whisperKitModelMode == .localModelPath {
            let path = settings.whisperKitModelPath
            if path.isEmpty {
                warnings.append("WhisperKit model path is empty while local model path mode is selected.")
            } else if !FileManager.default.fileExists(atPath: path) {
                warnings.append("WhisperKit model path does not exist: \(path)")
            }
        }

        if !settings.sherpaOnnxModelPath.isEmpty && !FileManager.default.fileExists(atPath: settings.sherpaOnnxModelPath) {
            warnings.append("Sherpa model path does not exist: \(settings.sherpaOnnxModelPath)")
        }

        if settings.sttEngineDefault == .sherpaOnnxParakeet,
           settings.sherpaOnnxModelPath.isEmpty,
           settings.selectedModelID.isEmpty {
            warnings.append("Sherpa engine selected but no model is selected. Choose a downloaded model or set a manual model path.")
        }

        return warnings
    }

    private func syncModelState() {
        modelCatalog = onRefreshModels()
        modelDownloadProgress = onGetDownloadProgress()
    }
}

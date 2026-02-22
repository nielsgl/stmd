import Foundation

final class AppSettingsStore {
    private enum Keys {
        static let pasteMode = "stmd.settings.pasteMode"
        static let sttEngineDefault = "stmd.settings.sttEngineDefault"
        static let whisperKitModelMode = "stmd.settings.whisperKitModelMode"
        static let whisperKitModelPreset = "stmd.settings.whisperKitModelPreset"
        static let whisperKitCustomModelID = "stmd.settings.whisperKitCustomModelID"
        static let whisperKitCLIPath = "stmd.settings.whisperKitCLIPath"
        static let whisperKitModelPath = "stmd.settings.whisperKitModelPath"
        static let sherpaOnnxCLIPath = "stmd.settings.sherpaOnnxCLIPath"
        static let sherpaOnnxModelPath = "stmd.settings.sherpaOnnxModelPath"
        static let selectedModelID = "stmd.settings.selectedModelID"
        static let pipelineMode = "stmd.settings.pipelineMode"
        static let autoDownloadRecommendedModelOnFirstRun = "stmd.settings.autoDownloadRecommendedModelOnFirstRun"
        static let modelUnloadTimeout = "stmd.settings.modelUnloadTimeout"
        static let artifactLoggingEnabled = "stmd.settings.artifactLoggingEnabled"
    }

    private let userDefaults: UserDefaults
    private let dotEnvStore: DotEnvConfigStore

    init(
        userDefaults: UserDefaults = .standard,
        dotEnvStore: DotEnvConfigStore = DotEnvConfigStore()
    ) {
        self.userDefaults = userDefaults
        self.dotEnvStore = dotEnvStore
    }

    var dotEnvPath: URL {
        dotEnvStore.dotEnvPath
    }

    func load() -> AppSettings {
        let formatterEnvValues = dotEnvStore.loadValues(keys: FormatterEnvKeys.managed)
        let sttEnvValues = dotEnvStore.loadValues(keys: STTEnvKeys.managed)

        let pasteMode = PasteMode(rawValue: userDefaults.string(forKey: Keys.pasteMode) ?? "")
            ?? .defaultMode
        let sttEngine = TranscriptionEngineType(configValue: userDefaults.string(forKey: Keys.sttEngineDefault) ?? "")
            ?? TranscriptionEngineType(configValue: sttEnvValues[STTEnvKeys.engineDefault] ?? "")
            ?? .defaultEngine
        let whisperMode = WhisperKitModelMode(rawValue: userDefaults.string(forKey: Keys.whisperKitModelMode) ?? "")
            ?? inferWhisperKitModelMode(
                userDefaultsModelPath: userDefaults.string(forKey: Keys.whisperKitModelPath),
                envModelPath: sttEnvValues[STTEnvKeys.whisperKitModelPath],
                userDefaultsModelID: userDefaults.string(forKey: Keys.whisperKitCustomModelID),
                envModelID: sttEnvValues[STTEnvKeys.whisperKitModel]
            )
        let whisperPreset = WhisperKitModelPreset(rawValue: userDefaults.string(forKey: Keys.whisperKitModelPreset) ?? "")
            ?? WhisperKitModelPreset(rawValue: sttEnvValues[STTEnvKeys.whisperKitModel] ?? "")
            ?? .largeV3
        let artifactLoggingEnabled = userDefaults.object(forKey: Keys.artifactLoggingEnabled) as? Bool
            ?? true
        let pipelineMode = PipelineMode(rawValue: userDefaults.string(forKey: Keys.pipelineMode) ?? "")
            ?? .default
        let autoDownloadRecommendedModelOnFirstRun = userDefaults.object(forKey: Keys.autoDownloadRecommendedModelOnFirstRun) as? Bool
            ?? true
        let modelUnloadTimeout = ModelUnloadTimeout(rawValue: userDefaults.string(forKey: Keys.modelUnloadTimeout) ?? "")
            ?? .never
        let whisperModelID = normalize(
            userDefaults.string(forKey: Keys.whisperKitCustomModelID),
            fallback: sttEnvValues[STTEnvKeys.whisperKitModel]
        ) ?? AppSettings.defaultWhisperKitCustomModelID

        return AppSettings(
            pasteMode: pasteMode,
            formatterModel: formatterEnvValues[FormatterEnvKeys.model]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? formatterEnvValues[FormatterEnvKeys.model] ?? AppSettings.defaultFormatterModel
                : AppSettings.defaultFormatterModel,
            formatterAPIBase: formatterEnvValues[FormatterEnvKeys.apiBase] ?? "",
            formatterAPIKey: formatterEnvValues[FormatterEnvKeys.apiKey] ?? "",
            sttEngineDefault: sttEngine,
            whisperKitCLIPath: normalize(
                userDefaults.string(forKey: Keys.whisperKitCLIPath),
                fallback: sttEnvValues[STTEnvKeys.whisperKitCLIPath]
            ) ?? "",
            whisperKitModelMode: whisperMode,
            whisperKitModelPreset: whisperPreset,
            whisperKitCustomModelID: whisperModelID,
            whisperKitModelPath: normalize(
                userDefaults.string(forKey: Keys.whisperKitModelPath),
                fallback: sttEnvValues[STTEnvKeys.whisperKitModelPath]
            ) ?? "",
            sherpaOnnxCLIPath: normalize(
                userDefaults.string(forKey: Keys.sherpaOnnxCLIPath),
                fallback: sttEnvValues[STTEnvKeys.sherpaOnnxCLIPath]
            ) ?? "",
            sherpaOnnxModelPath: normalize(
                userDefaults.string(forKey: Keys.sherpaOnnxModelPath),
                fallback: sttEnvValues[STTEnvKeys.sherpaOnnxModelPath]
            ) ?? "",
            selectedModelID: normalize(userDefaults.string(forKey: Keys.selectedModelID), fallback: nil) ?? "",
            pipelineMode: pipelineMode,
            autoDownloadRecommendedModelOnFirstRun: autoDownloadRecommendedModelOnFirstRun,
            modelUnloadTimeout: modelUnloadTimeout,
            artifactLoggingEnabled: artifactLoggingEnabled
        )
    }

    func save(_ settings: AppSettings) throws {
        userDefaults.set(settings.pasteMode.rawValue, forKey: Keys.pasteMode)
        userDefaults.set(settings.sttEngineDefault.rawValue, forKey: Keys.sttEngineDefault)
        userDefaults.set(settings.whisperKitModelMode.rawValue, forKey: Keys.whisperKitModelMode)
        userDefaults.set(settings.whisperKitModelPreset.rawValue, forKey: Keys.whisperKitModelPreset)
        userDefaults.set(settings.effectiveWhisperKitModelID, forKey: Keys.whisperKitCustomModelID)
        userDefaults.set(settings.whisperKitCLIPath, forKey: Keys.whisperKitCLIPath)
        userDefaults.set(settings.whisperKitModelPath, forKey: Keys.whisperKitModelPath)
        userDefaults.set(settings.sherpaOnnxCLIPath, forKey: Keys.sherpaOnnxCLIPath)
        userDefaults.set(settings.sherpaOnnxModelPath, forKey: Keys.sherpaOnnxModelPath)
        userDefaults.set(settings.selectedModelID, forKey: Keys.selectedModelID)
        userDefaults.set(settings.pipelineMode.rawValue, forKey: Keys.pipelineMode)
        userDefaults.set(settings.autoDownloadRecommendedModelOnFirstRun, forKey: Keys.autoDownloadRecommendedModelOnFirstRun)
        userDefaults.set(settings.modelUnloadTimeout.rawValue, forKey: Keys.modelUnloadTimeout)
        userDefaults.set(settings.artifactLoggingEnabled, forKey: Keys.artifactLoggingEnabled)

        let formatterValues: [String: String] = [
            FormatterEnvKeys.model: settings.formatterModel,
            FormatterEnvKeys.apiBase: settings.formatterAPIBase,
            FormatterEnvKeys.apiKey: settings.formatterAPIKey,
        ]
        let sttFallbackValues: [String: String] = [
            STTEnvKeys.whisperKitCLIPath: settings.whisperKitCLIPath,
            STTEnvKeys.whisperKitModel: settings.whisperKitModelMode == .localModelPath ? "" : settings.effectiveWhisperKitModelID,
            STTEnvKeys.whisperKitModelPath: settings.whisperKitModelMode == .localModelPath ? settings.whisperKitModelPath : "",
            STTEnvKeys.sherpaOnnxCLIPath: settings.sherpaOnnxCLIPath,
            STTEnvKeys.sherpaOnnxModelPath: settings.sherpaOnnxModelPath,
        ]

        try dotEnvStore.update(values: formatterValues.merging(sttFallbackValues) { _, new in new })
    }

    private func normalize(_ preferred: String?, fallback: String?) -> String? {
        let preferredTrimmed = preferred?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let preferredTrimmed, !preferredTrimmed.isEmpty {
            return preferredTrimmed
        }

        let fallbackTrimmed = fallback?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let fallbackTrimmed, !fallbackTrimmed.isEmpty {
            return fallbackTrimmed
        }
        return nil
    }

    private func inferWhisperKitModelMode(
        userDefaultsModelPath: String?,
        envModelPath: String?,
        userDefaultsModelID: String?,
        envModelID: String?
    ) -> WhisperKitModelMode {
        let resolvedPath = normalize(userDefaultsModelPath, fallback: envModelPath) ?? ""
        if !resolvedPath.isEmpty {
            return .localModelPath
        }

        let resolvedModelID = normalize(userDefaultsModelID, fallback: envModelID) ?? AppSettings.defaultWhisperKitCustomModelID
        if WhisperKitModelPreset(rawValue: resolvedModelID) != nil {
            return .preset
        }

        return .customModelID
    }
}

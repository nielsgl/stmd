import Foundation

enum PasteMode: String, CaseIterable {
    case autoPasteWhenTrusted
    case clipboardOnly

    static let defaultMode: Self = .autoPasteWhenTrusted

    var displayName: String {
        switch self {
        case .autoPasteWhenTrusted:
            return "Auto-paste when Accessibility is granted"
        case .clipboardOnly:
            return "Clipboard only"
        }
    }
}

enum WhisperKitModelMode: String, CaseIterable {
    case preset
    case customModelID
    case localModelPath
}

enum WhisperKitModelPreset: String, CaseIterable {
    case largeV3 = "large-v3"
    case largeV3Turbo = "large-v3_turbo"
    case distilLargeV3 = "distil-large-v3"

    var displayName: String {
        switch self {
        case .largeV3:
            return "large-v3"
        case .largeV3Turbo:
            return "large-v3_turbo"
        case .distilLargeV3:
            return "distil-large-v3"
        }
    }
}

enum PipelineMode: String, CaseIterable {
    case transcribeOnly
    case transcribeThenFormat

    static let `default`: Self = .transcribeThenFormat

    var displayName: String {
        switch self {
        case .transcribeOnly:
            return "Transcribe only"
        case .transcribeThenFormat:
            return "Transcribe then format"
        }
    }
}

enum ModelUnloadTimeout: String, CaseIterable {
    case never
    case immediate
    case min2
    case min5
    case min10
    case min15
    case hour1

    var displayName: String {
        switch self {
        case .never:
            return "Never"
        case .immediate:
            return "Immediately"
        case .min2:
            return "2 minutes"
        case .min5:
            return "5 minutes"
        case .min10:
            return "10 minutes"
        case .min15:
            return "15 minutes"
        case .hour1:
            return "1 hour"
        }
    }

    var delaySeconds: Int? {
        switch self {
        case .never:
            return nil
        case .immediate:
            return 0
        case .min2:
            return 2 * 60
        case .min5:
            return 5 * 60
        case .min10:
            return 10 * 60
        case .min15:
            return 15 * 60
        case .hour1:
            return 60 * 60
        }
    }
}

struct AppSettings {
    var pasteMode: PasteMode
    var formatterModel: String
    var formatterAPIBase: String
    var formatterAPIKey: String
    var sttEngineDefault: TranscriptionEngineType
    var whisperKitCLIPath: String
    var whisperKitModelMode: WhisperKitModelMode
    var whisperKitModelPreset: WhisperKitModelPreset
    var whisperKitCustomModelID: String
    var whisperKitModelPath: String
    var sherpaOnnxCLIPath: String
    var sherpaOnnxModelPath: String
    var selectedModelID: String
    var pipelineMode: PipelineMode
    var autoDownloadRecommendedModelOnFirstRun: Bool
    var modelUnloadTimeout: ModelUnloadTimeout
    var artifactLoggingEnabled: Bool

    static let defaultFormatterModel = "openai/gpt-4o-mini"
    static let defaultWhisperKitCustomModelID = "large-v3"

    static var `default`: Self {
        Self(
            pasteMode: .defaultMode,
            formatterModel: defaultFormatterModel,
            formatterAPIBase: "",
            formatterAPIKey: "",
            sttEngineDefault: .defaultEngine,
            whisperKitCLIPath: "",
            whisperKitModelMode: .preset,
            whisperKitModelPreset: .largeV3,
            whisperKitCustomModelID: defaultWhisperKitCustomModelID,
            whisperKitModelPath: "",
            sherpaOnnxCLIPath: "",
            sherpaOnnxModelPath: "",
            selectedModelID: "",
            pipelineMode: .default,
            autoDownloadRecommendedModelOnFirstRun: true,
            modelUnloadTimeout: .never,
            artifactLoggingEnabled: true
        )
    }

    var effectiveWhisperKitModelID: String {
        let trimmed = whisperKitCustomModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultWhisperKitCustomModelID : trimmed
    }

    func runtimeSTTOverrides(resolvedSherpaModelPath: String?) -> [String: String] {
        var output: [String: String] = [
            STTEnvKeys.engineDefault: sttEngineDefault.rawValue,
            STTEnvKeys.whisperKitCLIPath: whisperKitCLIPath,
            STTEnvKeys.sherpaOnnxCLIPath: sherpaOnnxCLIPath,
            STTEnvKeys.sherpaOnnxModelPath: sherpaOnnxModelPath,
        ]

        switch whisperKitModelMode {
        case .preset:
            output[STTEnvKeys.whisperKitModel] = whisperKitModelPreset.rawValue
            output[STTEnvKeys.whisperKitModelPath] = ""
        case .customModelID:
            output[STTEnvKeys.whisperKitModel] = effectiveWhisperKitModelID
            output[STTEnvKeys.whisperKitModelPath] = ""
        case .localModelPath:
            output[STTEnvKeys.whisperKitModel] = ""
            output[STTEnvKeys.whisperKitModelPath] = whisperKitModelPath
        }

        if sttEngineDefault == .sherpaOnnxParakeet,
           let resolvedSherpaModelPath = resolvedSherpaModelPath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !resolvedSherpaModelPath.isEmpty {
            output[STTEnvKeys.sherpaOnnxModelPath] = resolvedSherpaModelPath
        }

        return output
    }

    var runLoggingConfigSnapshot: [String: String] {
        var output: [String: String] = [
            "stt_engine_default": sttEngineDefault.rawValue,
            "whisperkit_cli_path": whisperKitCLIPath,
            "whisperkit_model_mode": whisperKitModelMode.rawValue,
            "whisperkit_model_preset": whisperKitModelPreset.rawValue,
            "whisperkit_custom_model_id": effectiveWhisperKitModelID,
            "whisperkit_model_path": whisperKitModelPath,
            "sherpa_onnx_cli_path": sherpaOnnxCLIPath,
            "sherpa_onnx_model_path": sherpaOnnxModelPath,
            "selected_model_id": selectedModelID,
            "pipeline_mode": pipelineMode.rawValue,
            "auto_download_recommended_model_on_first_run": autoDownloadRecommendedModelOnFirstRun ? "true" : "false",
            "model_unload_timeout": modelUnloadTimeout.rawValue,
            "artifact_logging_enabled": artifactLoggingEnabled ? "true" : "false",
        ]
        for (key, value) in runtimeSTTOverrides(resolvedSherpaModelPath: nil) {
            output["runtime_override_\(key.lowercased())"] = value
        }
        return output
    }
}

struct FormatterEnvKeys {
    static let apiKey = "DSPY_API_KEY"
    static let apiBase = "DSPY_API_BASE"
    static let model = "DSPY_MODEL"

    static let managed: [String] = [apiKey, apiBase, model]
}

struct STTEnvKeys {
    static let engineDefault = "STT_ENGINE_DEFAULT"
    static let whisperKitCLIPath = "WHISPERKIT_CLI_PATH"
    static let whisperKitModel = "WHISPERKIT_MODEL"
    static let whisperKitModelPath = "WHISPERKIT_MODEL_PATH"
    static let sherpaOnnxCLIPath = "SHERPA_ONNX_CLI_PATH"
    static let sherpaOnnxModelPath = "SHERPA_ONNX_MODEL_PATH"

    static let managed: [String] = [
        engineDefault,
        whisperKitCLIPath,
        whisperKitModel,
        whisperKitModelPath,
        sherpaOnnxCLIPath,
        sherpaOnnxModelPath,
    ]
}

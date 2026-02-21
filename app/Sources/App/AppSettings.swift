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

struct AppSettings {
    var pasteMode: PasteMode
    var formatterModel: String
    var formatterAPIBase: String
    var formatterAPIKey: String

    static let defaultFormatterModel = "openai/gpt-4o-mini"

    static var `default`: Self {
        Self(
            pasteMode: .defaultMode,
            formatterModel: defaultFormatterModel,
            formatterAPIBase: "",
            formatterAPIKey: ""
        )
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

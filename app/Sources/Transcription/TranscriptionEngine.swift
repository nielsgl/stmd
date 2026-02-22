import Foundation

protocol TranscriptionEngine {
    func transcribe(audioURL: URL) async throws -> String
}

protocol TranscriptionModelUnloadControlling {
    func unloadModel() async
}

struct TranscriptionRunDiagnostics {
    let engineIdentifier: String
    let executablePath: String?
    let arguments: [String]
    let rawStdout: String
    let rawStderr: String
    let durationMs: Int
    let transcriptPreview: String
}

protocol TranscriptionDiagnosticsProviding {
    var lastDiagnostics: TranscriptionRunDiagnostics? { get }
}

protocol TranscriptionConfigurationValidating {
    func validateConfiguration() -> [String]
}

protocol TranscriptionEngineStatusHinting {
    var shouldShowModelPreparationState: Bool { get }
}

enum TranscriptionEngineType: String, CaseIterable {
    case whisperkit
    case sherpaOnnxParakeet

    static let defaultEngine: Self = .whisperkit

    init?(configValue: String) {
        let normalized = configValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return nil
        }
        self.init(rawValue: normalized)
    }

    var displayName: String {
        switch self {
        case .whisperkit:
            return "WhisperKit"
        case .sherpaOnnxParakeet:
            return "Sherpa ONNX (Parakeet)"
        }
    }
}

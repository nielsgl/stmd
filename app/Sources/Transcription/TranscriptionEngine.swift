import Foundation

protocol TranscriptionEngine {
    func transcribe(audioURL: URL) async throws -> String
}

enum TranscriptionEngineType: String {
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
}

import Foundation

protocol TranscriptionEngine {
    func transcribe(audioURL: URL) async throws -> String
}

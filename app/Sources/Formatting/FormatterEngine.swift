import Foundation

protocol FormatterEngine {
    func format(transcript: String) async throws -> (markdown: String, debugTranscript: String)
}

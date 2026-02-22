import Foundation

protocol FormatterEngine {
    func format(transcript: String) async throws -> (markdown: String, debugTranscript: String)
}

struct FormatterRunDiagnostics {
    let executablePath: String?
    let arguments: [String]
    let rawStdout: String
    let rawStderr: String
    let durationMs: Int
    let markdownPreview: String
    let meta: [String: String]
}

protocol FormatterDiagnosticsProviding {
    var lastDiagnostics: FormatterRunDiagnostics? { get }
}

import Foundation

struct RunLoggingContext {
    let enabled: Bool
    let configSnapshot: [String: String]
    let pipelineMode: PipelineMode
    let selectedModelID: String?
    let downloadDurationMs: Int?
    let cacheHit: Bool?
    let modelUnloadDelaySeconds: Int?
}

final class RunArtifactWriter {
    private let fileManager: FileManager

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    func writeArtifacts(
        recordingURL: URL,
        transcriptPayload: [String: Any],
        formatterPayload: [String: Any],
        metricsPayload: [String: Any]
    ) {
        let baseName = recordingURL.deletingPathExtension().lastPathComponent
        let baseDirectory = recordingURL.deletingLastPathComponent()

        let targets: [(String, [String: Any])] = [
            ("\(baseName).transcript.json", transcriptPayload),
            ("\(baseName).formatter.json", formatterPayload),
            ("\(baseName).metrics.json", metricsPayload),
        ]

        for (filename, payload) in targets {
            let url = baseDirectory.appendingPathComponent(filename)
            writeJSON(payload: payload, to: url)
        }
    }

    private func writeJSON(payload: [String: Any], to url: URL) {
        do {
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let redacted = redactSecrets(payload)
            let data = try JSONSerialization.data(withJSONObject: redacted, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
        } catch {
            // Writing artifacts is best-effort and should not break dictation flow.
        }
    }

    private func redactSecrets(_ value: Any) -> Any {
        if let dictionary = value as? [String: Any] {
            var output: [String: Any] = [:]
            for (key, item) in dictionary {
                output[key] = redactSecrets(item)
            }
            return output
        }

        if let array = value as? [Any] {
            return array.map { redactSecrets($0) }
        }

        if let string = value as? String {
            return SecretRedactor.redact(string)
        }

        return value
    }
}

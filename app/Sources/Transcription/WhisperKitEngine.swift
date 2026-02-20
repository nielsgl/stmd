import Foundation

final class WhisperKitEngine: TranscriptionEngine {
    private let environment: [String: String]
    private let timeoutSeconds: Int
    private let fileManager: FileManager

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        timeoutSeconds: Int = 60,
        fileManager: FileManager = .default
    ) {
        self.environment = environment
        self.timeoutSeconds = timeoutSeconds
        self.fileManager = fileManager
    }

    func transcribe(audioURL: URL) async throws -> String {
        guard let cliPath = TranscriptionCLIShared.resolveCLIPath(
            explicitPathOrName: environment["WHISPERKIT_CLI_PATH"],
            fallbackCLIName: "whisperkit-cli",
            environment: environment,
            fileManager: fileManager
        ) else {
            throw TranscriptionError.cliMissing
        }

        let model = try resolveModel()
        let result = try await TranscriptionCLIShared.runProcess(
            executablePath: cliPath,
            arguments: ["transcribe", "--model", model, "--audio-path", audioURL.path],
            environment: environment,
            timeoutSeconds: timeoutSeconds
        )

        if result.exitCode != 0 {
            let details = TranscriptionCLIShared.sanitizedDetails(from: result.stderr)
            throw TranscriptionError.runtimeFailure(exitCode: result.exitCode, details: details)
        }

        return try TranscriptionCLIShared.parseTranscript(from: result.stdout)
    }

    private func resolveModel() throws -> String {
        guard let model = environment["WHISPERKIT_MODEL"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !model.isEmpty else {
            throw TranscriptionError.modelMissing(expectedPath: "WHISPERKIT_MODEL")
        }

        if model.contains("/") {
            guard fileManager.fileExists(atPath: model) else {
                throw TranscriptionError.modelMissing(expectedPath: model)
            }
        }

        return model
    }
}

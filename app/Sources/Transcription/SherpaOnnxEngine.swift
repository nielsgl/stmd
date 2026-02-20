import Foundation

final class SherpaOnnxEngine: TranscriptionEngine {
    static let defaultParakeetModelPath = "/Users/niels.van.Galen.last/code/stmd/models/parakeet/model.nemo"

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
            explicitPathOrName: environment["SHERPA_ONNX_CLI_PATH"] ?? environment["PARAKEET_CLI_PATH"],
            fallbackCLIName: "parakeet_cli",
            environment: environment,
            fileManager: fileManager
        ) else {
            throw TranscriptionError.cliMissing
        }

        let modelPath = try resolveModelPath()
        let result = try await TranscriptionCLIShared.runProcess(
            executablePath: cliPath,
            arguments: ["--model", modelPath, "--audio", audioURL.path, "--lang", "auto"],
            environment: environment,
            timeoutSeconds: timeoutSeconds
        )

        if result.exitCode != 0 {
            let details = TranscriptionCLIShared.sanitizedDetails(from: result.stderr)
            throw TranscriptionError.runtimeFailure(exitCode: result.exitCode, details: details)
        }

        return try TranscriptionCLIShared.parseTranscript(from: result.stdout)
    }

    private func resolveModelPath() throws -> String {
        if let sherpaModelPath = environment["SHERPA_ONNX_MODEL_PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sherpaModelPath.isEmpty,
           fileManager.fileExists(atPath: sherpaModelPath) {
            return sherpaModelPath
        }

        if let parakeetModelPath = environment["PARAKEET_MODEL_PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !parakeetModelPath.isEmpty,
           fileManager.fileExists(atPath: parakeetModelPath) {
            return parakeetModelPath
        }

        if fileManager.fileExists(atPath: Self.defaultParakeetModelPath) {
            return Self.defaultParakeetModelPath
        }

        let expectedPath = environment["SHERPA_ONNX_MODEL_PATH"]
            ?? environment["PARAKEET_MODEL_PATH"]
            ?? Self.defaultParakeetModelPath
        throw TranscriptionError.modelMissing(expectedPath: expectedPath)
    }
}

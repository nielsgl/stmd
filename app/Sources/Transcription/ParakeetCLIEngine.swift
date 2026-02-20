import Foundation

@available(*, deprecated, message: "Use SherpaOnnxEngine via TranscriptionEngineFactory")
final class ParakeetCLIEngine: TranscriptionEngine {
    private let wrapped: SherpaOnnxEngine

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        timeoutSeconds: Int = 60,
        cliName: String = "parakeet_cli",
        fileManager: FileManager = .default
    ) {
        var mergedEnvironment = environment
        if mergedEnvironment["SHERPA_ONNX_CLI_PATH"] == nil,
           mergedEnvironment["PARAKEET_CLI_PATH"] == nil,
           !cliName.isEmpty {
            mergedEnvironment["PARAKEET_CLI_PATH"] = cliName
        }

        wrapped = SherpaOnnxEngine(
            environment: mergedEnvironment,
            timeoutSeconds: timeoutSeconds,
            fileManager: fileManager
        )
    }

    func transcribe(audioURL: URL) async throws -> String {
        try await wrapped.transcribe(audioURL: audioURL)
    }
}

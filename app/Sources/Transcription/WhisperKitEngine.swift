import Foundation

final class WhisperKitEngine: TranscriptionEngine, TranscriptionEngineStatusHinting {
    private static let defaultModel = "large-v3"
    private static let defaultTimeoutSeconds = 60
    private static let defaultModelDownloadTimeoutSeconds = 300

    private enum ModelArgument {
        case model(String)
        case modelPath(String)

        var cliArguments: [String] {
            switch self {
            case let .model(model):
                return ["--model", model]
            case let .modelPath(path):
                return ["--model-path", path]
            }
        }
    }

    private let environment: [String: String]
    private let timeoutSeconds: Int
    private let modelDownloadTimeoutSeconds: Int
    private let fileManager: FileManager

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        timeoutSeconds: Int = WhisperKitEngine.defaultTimeoutSeconds,
        modelDownloadTimeoutSeconds: Int = WhisperKitEngine.defaultModelDownloadTimeoutSeconds,
        fileManager: FileManager = .default
    ) {
        self.environment = environment
        self.timeoutSeconds = timeoutSeconds
        self.modelDownloadTimeoutSeconds = modelDownloadTimeoutSeconds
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

        let modelArgument = try resolveModelArgument()
        var arguments = ["transcribe"]
        arguments.append(contentsOf: modelArgument.cliArguments)
        arguments.append(contentsOf: ["--audio-path", audioURL.path])

        let result = try await TranscriptionCLIShared.runProcess(
            executablePath: cliPath,
            arguments: arguments,
            environment: environment,
            timeoutSeconds: effectiveTimeoutSeconds(for: modelArgument)
        )

        if result.exitCode != 0 {
            let details = TranscriptionCLIShared.sanitizedDetails(from: result.stderr)
            throw TranscriptionError.runtimeFailure(exitCode: result.exitCode, details: details)
        }

        return try TranscriptionCLIShared.parseTranscript(from: result.stdout)
    }

    private func resolveModelArgument() throws -> ModelArgument {
        if let modelPath = environment["WHISPERKIT_MODEL_PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !modelPath.isEmpty {
            guard fileManager.fileExists(atPath: modelPath) else {
                throw TranscriptionError.modelMissing(expectedPath: modelPath)
            }
            return .modelPath(modelPath)
        }

        let modelValue = environment["WHISPERKIT_MODEL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? Self.defaultModel

        if modelValue.contains("/") {
            guard fileManager.fileExists(atPath: modelValue) else {
                throw TranscriptionError.modelMissing(expectedPath: modelValue)
            }
            return .modelPath(modelValue)
        }

        return .model(modelValue)
    }

    private func effectiveTimeoutSeconds(for modelArgument: ModelArgument) -> Int {
        switch modelArgument {
        case .modelPath:
            return timeoutSeconds
        case .model:
            return modelDownloadTimeoutSeconds
        }
    }

    var shouldShowModelPreparationState: Bool {
        if let explicitModelPath = environment["WHISPERKIT_MODEL_PATH"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !explicitModelPath.isEmpty {
            return false
        }

        let modelValue = environment["WHISPERKIT_MODEL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? Self.defaultModel

        return !modelValue.contains("/")
    }
}

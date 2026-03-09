import Foundation

final class SherpaOnnxEngine: TranscriptionEngine, TranscriptionDiagnosticsProviding, TranscriptionConfigurationValidating, TranscriptionModelUnloadControlling {
    private static let fallbackCLINames = [
        "sherpa-onnx",
        "sherpa-onnx-offline",
        "sherpa-onnx-offline-cli",
    ]

    private let environment: [String: String]
    private let timeoutSeconds: Int
    private let fileManager: FileManager
    private var cachedCLIPath: String?
    private var cachedModelPath: String?
    private(set) var lastDiagnostics: TranscriptionRunDiagnostics?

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
        let cliPath: String
        if let cachedCLIPath, fileManager.isExecutableFile(atPath: cachedCLIPath) {
            cliPath = cachedCLIPath
        } else if let resolvedCLI = TranscriptionCLIShared.resolveCLIPath(
            explicitPathOrName: environment["SHERPA_ONNX_CLI_PATH"] ?? environment["PARAKEET_CLI_PATH"],
            fallbackCLINames: Self.fallbackCLINames,
            environment: environment,
            fileManager: fileManager
        ) {
            cachedCLIPath = resolvedCLI
            cliPath = resolvedCLI
        } else {
            cliPath = try await ManagedSherpaRuntime.shared.ensureCLIPath(environment: environment)
            cachedCLIPath = cliPath
        }

        let modelPath = try resolveModelPathUsingCache()
        let arguments = try buildArguments(modelPath: modelPath, audioPath: audioURL.path)
        let result = try await TranscriptionCLIShared.runProcess(
            executablePath: cliPath,
            arguments: arguments,
            environment: environment,
            timeoutSeconds: timeoutSeconds
        )

        lastDiagnostics = TranscriptionRunDiagnostics(
            engineIdentifier: TranscriptionEngineType.sherpaOnnxParakeet.rawValue,
            executablePath: result.executablePath,
            arguments: result.arguments,
            rawStdout: TranscriptionCLIShared.boundedPayload(result.stdout),
            rawStderr: TranscriptionCLIShared.boundedPayload(result.stderr),
            durationMs: result.durationMs,
            transcriptPreview: ""
        )

        if result.exitCode != 0 {
            let details = TranscriptionCLIShared.sanitizedDetails(from: result.stderr)
            throw TranscriptionError.runtimeFailure(exitCode: result.exitCode, details: details)
        }

        let transcript: String
        if let parsed = try? TranscriptionCLIShared.parseTranscript(from: result.stdout) {
            transcript = parsed
        } else if let parsed = try? TranscriptionCLIShared.parseTranscript(from: result.stderr) {
            transcript = parsed
        } else {
            throw TranscriptionError.malformedOutput
        }

        lastDiagnostics = TranscriptionRunDiagnostics(
            engineIdentifier: TranscriptionEngineType.sherpaOnnxParakeet.rawValue,
            executablePath: result.executablePath,
            arguments: result.arguments,
            rawStdout: TranscriptionCLIShared.boundedPayload(result.stdout),
            rawStderr: TranscriptionCLIShared.boundedPayload(result.stderr),
            durationMs: result.durationMs,
            transcriptPreview: TranscriptionCLIShared.boundedPayload(transcript, maxCharacters: 1000)
        )
        return transcript
    }

    func unloadModel() async {
        cachedCLIPath = nil
        cachedModelPath = nil
        lastDiagnostics = nil
        await ManagedSherpaRuntime.shared.clearTransientCache()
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

        let expectedPath = environment["SHERPA_ONNX_MODEL_PATH"]
            ?? environment["PARAKEET_MODEL_PATH"]
            ?? "configure SHERPA_ONNX_MODEL_PATH in Settings"
        throw TranscriptionError.modelMissing(expectedPath: expectedPath)
    }

    private func resolveModelPathUsingCache() throws -> String {
        if let cachedModelPath, fileManager.fileExists(atPath: cachedModelPath) {
            return cachedModelPath
        }
        let resolved = try resolveModelPath()
        cachedModelPath = resolved
        return resolved
    }

    private func buildArguments(modelPath: String, audioPath: String) throws -> [String] {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: modelPath, isDirectory: &isDirectory) else {
            throw TranscriptionError.modelMissing(expectedPath: modelPath)
        }

        if !isDirectory.boolValue {
            // Keep compatibility with existing smoke harness fixtures that provide
            // a generic file path instead of an ONNX extension.
            return [
                "--nemo-ctc-model=\(modelPath)",
                audioPath,
            ]
        }

        let folderURL = URL(fileURLWithPath: modelPath, isDirectory: true)
        let nemo = folderURL.appendingPathComponent("model.nemo").path
        if fileManager.fileExists(atPath: nemo) {
            return [
                "--nemo-ctc-model=\(nemo)",
                audioPath,
            ]
        }

        let tokens = folderURL.appendingPathComponent("tokens.txt").path
        let encoder = firstModelPath(prefix: "encoder", in: folderURL)
        let decoder = firstModelPath(prefix: "decoder", in: folderURL)
        let joiner = firstModelPath(prefix: "joiner", in: folderURL)

        if let encoder, let decoder, let joiner,
           fileManager.fileExists(atPath: tokens) {
            return [
                "--model-type",
                "nemo_transducer",
                "--tokens=\(tokens)",
                "--encoder=\(encoder)",
                "--decoder=\(decoder)",
                "--joiner=\(joiner)",
                audioPath,
            ]
        }

        if let onnxModel = firstONNXModel(in: folderURL),
           fileManager.fileExists(atPath: tokens) {
            return [
                "--tokens=\(tokens)",
                "--nemo-ctc-model=\(onnxModel)",
                audioPath,
            ]
        }

        throw TranscriptionError.modelMissing(expectedPath: modelPath)
    }

    private func firstONNXModel(in folderURL: URL) -> String? {
        let contents = (try? fileManager.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil)) ?? []
        return contents.first(where: { $0.pathExtension.lowercased() == "onnx" })?.path
    }

    private func firstModelPath(prefix: String, in folderURL: URL) -> String? {
        let contents = (try? fileManager.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil)) ?? []
        return contents
            .first(where: { url in
                let filename = url.lastPathComponent.lowercased()
                return filename.hasPrefix(prefix.lowercased()) && filename.hasSuffix(".onnx")
            })?
            .path
    }

    func validateConfiguration() -> [String] {
        var warnings: [String] = []

        if TranscriptionCLIShared.resolveCLIPath(
            explicitPathOrName: environment["SHERPA_ONNX_CLI_PATH"] ?? environment["PARAKEET_CLI_PATH"],
            fallbackCLINames: Self.fallbackCLINames,
            environment: environment,
            fileManager: fileManager
        ) == nil {
            warnings.append("Sherpa ONNX CLI not in PATH. DictateMD will auto-download a managed runtime on first Parakeet run.")
        }

        do {
            _ = try resolveModelPath()
        } catch let error as TranscriptionError {
            warnings.append(error.localizedDescription)
        } catch {
            warnings.append("Sherpa/Parakeet model configuration is invalid.")
        }

        return warnings
    }
}

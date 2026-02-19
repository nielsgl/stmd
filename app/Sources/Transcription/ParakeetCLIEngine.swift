import Foundation

final class ParakeetCLIEngine: TranscriptionEngine {
    static let defaultModelPath = "/Users/niels.van.Galen.last/code/stmd/models/parakeet/model.nemo"

    private let environment: [String: String]
    private let timeoutSeconds: Int
    private let cliName: String
    private let fileManager: FileManager

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        timeoutSeconds: Int = 60,
        cliName: String = "parakeet_cli",
        fileManager: FileManager = .default
    ) {
        self.environment = environment
        self.timeoutSeconds = timeoutSeconds
        self.cliName = cliName
        self.fileManager = fileManager
    }

    func transcribe(audioURL: URL) async throws -> String {
        guard let cliPath = resolveCLIPath() else {
            throw TranscriptionError.cliMissing
        }

        let modelPath = try resolveModelPath()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: cliPath)
        process.arguments = [
            "--model", modelPath,
            "--audio", audioURL.path,
            "--lang", "auto",
        ]

        var processEnvironment = environment
        processEnvironment["PATH"] = environment["PATH"]
        process.environment = processEnvironment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let result = try await runProcess(process, stdoutPipe: stdoutPipe, stderrPipe: stderrPipe)

        if result.exitCode != 0 {
            let details = sanitizedDetails(from: result.stderr)
            throw TranscriptionError.runtimeFailure(exitCode: result.exitCode, details: details)
        }

        return try parseTranscript(from: result.stdout)
    }

    private func resolveModelPath() throws -> String {
        if let envPath = environment["PARAKEET_MODEL_PATH"],
           !envPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           fileManager.fileExists(atPath: envPath) {
            return envPath
        }

        if fileManager.fileExists(atPath: Self.defaultModelPath) {
            return Self.defaultModelPath
        }

        let expectedPath = environment["PARAKEET_MODEL_PATH"] ?? Self.defaultModelPath
        throw TranscriptionError.modelMissing(expectedPath: expectedPath)
    }

    private func resolveCLIPath() -> String? {
        if cliName.contains("/") {
            return fileManager.isExecutableFile(atPath: cliName) ? cliName : nil
        }

        let pathValue = environment["PATH"] ?? ""
        for component in pathValue.split(separator: ":") {
            let candidate = String(component) + "/" + cliName
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private func runProcess(
        _ process: Process,
        stdoutPipe: Pipe,
        stderrPipe: Pipe
    ) async throws -> (exitCode: Int32, stdout: String, stderr: String) {
        let timeoutNanos = UInt64(timeoutSeconds) * 1_000_000_000

        return try await withThrowingTaskGroup(of: (exitCode: Int32, stdout: String, stderr: String).self) { group in
            group.addTask {
                try process.run()
                process.waitUntilExit()

                let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
                let stderr = String(data: stderrData, encoding: .utf8) ?? ""

                return (process.terminationStatus, stdout, stderr)
            }

            group.addTask {
                try await Task.sleep(nanoseconds: timeoutNanos)
                if process.isRunning {
                    process.terminate()
                    throw TranscriptionError.timeout(seconds: self.timeoutSeconds)
                }

                // Process has already completed; wait for cancellation so this watcher
                // cannot win the race and misclassify a completed run as timeout.
                while !Task.isCancelled {
                    try await Task.sleep(nanoseconds: 50_000_000)
                }
                throw CancellationError()
            }

            defer { group.cancelAll() }
            guard let first = try await group.next() else {
                throw TranscriptionError.runtimeFailure(exitCode: -1, details: "No process result returned")
            }
            return first
        }
    }

    private func parseTranscript(from stdout: String) throws -> String {
        let trimmed = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranscriptionError.malformedOutput
        }

        if trimmed.first == "{" {
            guard let data = trimmed.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw TranscriptionError.malformedOutput
            }

            if let transcript = json["transcript"] as? String {
                let normalized = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !normalized.isEmpty else {
                    throw TranscriptionError.malformedOutput
                }
                return normalized
            }

            if let text = json["text"] as? String {
                let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !normalized.isEmpty else {
                    throw TranscriptionError.malformedOutput
                }
                return normalized
            }

            throw TranscriptionError.malformedOutput
        }

        return trimmed
    }

    private func sanitizedDetails(from stderr: String) -> String {
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "No stderr output."
        }

        if trimmed.count <= 240 {
            return trimmed
        }
        let endIndex = trimmed.index(trimmed.startIndex, offsetBy: 240)
        return String(trimmed[..<endIndex]) + "..."
    }
}

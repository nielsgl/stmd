import Foundation

struct TranscriptionCLIShared {
    struct ProcessRunResult {
        let executablePath: String
        let arguments: [String]
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let durationMs: Int
    }

    static func resolveCLIPath(
        explicitPathOrName: String?,
        fallbackCLIName: String,
        environment: [String: String],
        fileManager: FileManager
    ) -> String? {
        resolveCLIPath(
            explicitPathOrName: explicitPathOrName,
            fallbackCLINames: [fallbackCLIName],
            environment: environment,
            fileManager: fileManager
        )
    }

    static func resolveCLIPath(
        explicitPathOrName: String?,
        fallbackCLINames: [String],
        environment: [String: String],
        fileManager: FileManager
    ) -> String? {
        if let explicitPathOrName {
            let trimmed = explicitPathOrName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return resolveExecutable(namedOrPathed: trimmed, environment: environment, fileManager: fileManager)
            }
        }

        for candidate in fallbackCLINames {
            if let resolved = resolveExecutable(namedOrPathed: candidate, environment: environment, fileManager: fileManager) {
                return resolved
            }
        }
        return nil
    }

    static func runProcess(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        timeoutSeconds: Int
    ) async throws -> ProcessRunResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        var processEnvironment = environment
        processEnvironment["PATH"] = environment["PATH"]
        process.environment = processEnvironment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let timeoutNanos = UInt64(timeoutSeconds) * 1_000_000_000
        let start = Date()

        return try await withThrowingTaskGroup(of: ProcessRunResult.self) { group in
            group.addTask {
                try process.run()
                process.waitUntilExit()

                let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
                let stderr = String(data: stderrData, encoding: .utf8) ?? ""
                let durationMs = Int(Date().timeIntervalSince(start) * 1000)

                return ProcessRunResult(
                    executablePath: executablePath,
                    arguments: arguments,
                    exitCode: process.terminationStatus,
                    stdout: stdout,
                    stderr: stderr,
                    durationMs: durationMs
                )
            }

            group.addTask {
                try await Task.sleep(nanoseconds: timeoutNanos)
                if process.isRunning {
                    process.terminate()
                    throw TranscriptionError.timeout(seconds: timeoutSeconds)
                }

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

    static func parseTranscript(from stdout: String) throws -> String {
        let trimmed = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranscriptionError.malformedOutput
        }

        if let parsed = parseTranscriptFromJSONPayload(trimmed) {
            return parsed
        }

        let lines = trimmed
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for line in lines.reversed() {
            if let parsed = parseTranscriptFromJSONPayload(line) {
                return parsed
            }
        }

        return trimmed
    }

    private static func parseTranscriptFromJSONPayload(_ payload: String) -> String? {
        guard payload.first == "{",
              let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }

        if let transcript = json["transcript"] as? String {
            let normalized = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            return normalized.isEmpty ? nil : normalized
        }

        if let text = json["text"] as? String {
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return normalized.isEmpty ? nil : normalized
        }

        return nil
    }

    static func sanitizedDetails(from stderr: String) -> String {
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "No stderr output."
        }

        let redacted = SecretRedactor.redact(trimmed)

        if redacted.count <= 240 {
            return redacted
        }
        let endIndex = redacted.index(redacted.startIndex, offsetBy: 240)
        return String(redacted[..<endIndex]) + "..."
    }

    static func boundedPayload(_ text: String, maxCharacters: Int = 4000) -> String {
        if text.count <= maxCharacters {
            return text
        }
        let endIndex = text.index(text.startIndex, offsetBy: maxCharacters)
        return String(text[..<endIndex]) + "...(truncated)"
    }

    private static func resolveExecutable(
        namedOrPathed value: String,
        environment: [String: String],
        fileManager: FileManager
    ) -> String? {
        if value.contains("/") {
            return fileManager.isExecutableFile(atPath: value) ? value : nil
        }

        let pathValue = environment["PATH"] ?? ""
        for component in pathValue.split(separator: ":") {
            let candidate = String(component) + "/" + value
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }

        for component in fallbackSearchPaths {
            let candidate = component + "/" + value
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private static let fallbackSearchPaths: [String] = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
        "/bin",
    ]
}

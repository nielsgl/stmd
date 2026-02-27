import Foundation

final class DSPySubprocessFormatter: FormatterEngine, FormatterDiagnosticsProviding {
    private struct CommandSpec {
        let executable: String
        let arguments: [String]
        let workingDirectory: URL
        let additionalEnvironment: [String: String]
    }

    private struct FormatterResponse {
        let markdown: String
        let debugTranscript: String
        let meta: [String: Any]?
    }

    private enum LaunchError: Error {
        case executableNotFound
    }

    private static let defaultTimeoutSeconds = 30
    private static let sourceFilePath = #filePath

    private let environment: [String: String]
    private let timeoutSeconds: Int
    private(set) var lastDiagnostics: FormatterRunDiagnostics?

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        timeoutSeconds: Int = DSPySubprocessFormatter.defaultTimeoutSeconds
    ) {
        self.environment = environment
        self.timeoutSeconds = timeoutSeconds
    }

    func format(transcript: String) async throws -> (markdown: String, debugTranscript: String) {
        let request = try makeRequestPayload(dictation: transcript)
        var launchFailures = 0

        for command in commandChain() {
            do {
                let result = try await runProcess(command: command, requestPayload: request)
                if result.exitCode != 0 {
                    let details = sanitizedDetails(from: result.stderr)
                    lastDiagnostics = FormatterRunDiagnostics(
                        executablePath: result.executablePath,
                        arguments: result.arguments,
                        rawStdout: TranscriptionCLIShared.boundedPayload(result.stdout),
                        rawStderr: TranscriptionCLIShared.boundedPayload(result.stderr),
                        durationMs: result.durationMs,
                        markdownPreview: "",
                        meta: [:]
                    )
                    throw FormatterError.runtimeFailure(exitCode: result.exitCode, details: details)
                }

                let parsed = try parseResponse(stdout: result.stdout, originalTranscript: transcript)
                let normalizedMeta = normalizeMeta(parsed.meta)
                lastDiagnostics = FormatterRunDiagnostics(
                    executablePath: result.executablePath,
                    arguments: result.arguments,
                    rawStdout: TranscriptionCLIShared.boundedPayload(result.stdout),
                    rawStderr: TranscriptionCLIShared.boundedPayload(result.stderr),
                    durationMs: result.durationMs,
                    markdownPreview: TranscriptionCLIShared.boundedPayload(parsed.markdown, maxCharacters: 1000),
                    meta: normalizedMeta
                )
                return (markdown: parsed.markdown, debugTranscript: parsed.debugTranscript)
            } catch LaunchError.executableNotFound {
                launchFailures += 1
                continue
            }
        }

        if launchFailures > 0 {
            throw FormatterError.cliMissing
        }

        throw FormatterError.runtimeFailure(exitCode: -1, details: "No formatter command attempts were available.")
    }

    private func commandChain() -> [CommandSpec] {
        let repoRoot = resolvedRepoRoot()
        var commands: [CommandSpec] = []

        if let explicitCommand = environment["FORMATTER_CMD"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !explicitCommand.isEmpty,
           let parsed = parseCommandLine(explicitCommand) {
            commands.append(
                CommandSpec(
                    executable: parsed.executable,
                    arguments: parsed.arguments,
                    workingDirectory: repoRoot,
                    additionalEnvironment: [:]
                )
            )
        }

        commands.append(
            CommandSpec(
                executable: "uv",
                arguments: ["run", "--project", repoRoot.path, "stmd"],
                workingDirectory: repoRoot,
                additionalEnvironment: [:]
            )
        )

        let repoVenvPython = repoRoot
            .appendingPathComponent(".venv", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("python")
            .path
        commands.append(
            CommandSpec(
                executable: repoVenvPython,
                arguments: ["-m", "stmd"],
                workingDirectory: repoRoot,
                additionalEnvironment: ["PYTHONPATH": repoRoot.path]
            )
        )

        commands.append(
            CommandSpec(
                executable: "python3",
                arguments: ["-m", "stmd"],
                workingDirectory: repoRoot,
                additionalEnvironment: ["PYTHONPATH": repoRoot.path]
            )
        )

        return commands
    }

    private func resolvedRepoRoot() -> URL {
        if let configured = environment["FORMATTER_PROJECT_ROOT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !configured.isEmpty {
            return URL(fileURLWithPath: configured, isDirectory: true)
        }

        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        if let discovered = findRepoRoot(startingAt: cwd) {
            return discovered
        }

        let sourceRoot = URL(fileURLWithPath: Self.sourceFilePath)
            .deletingLastPathComponent() // Formatting
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // app
            .deletingLastPathComponent() // repo root
        if let discovered = findRepoRoot(startingAt: sourceRoot) {
            return discovered
        }

        return sourceRoot
    }

    private func findRepoRoot(startingAt start: URL) -> URL? {
        let fileManager = FileManager.default
        var current = start

        for _ in 0..<10 {
            let pyprojectPath = current.appendingPathComponent("pyproject.toml").path
            let packagePath = current.appendingPathComponent("stmd", isDirectory: true).path
            if fileManager.fileExists(atPath: pyprojectPath), fileManager.fileExists(atPath: packagePath) {
                return current
            }

            let parent = current.deletingLastPathComponent()
            if parent.path == current.path {
                break
            }
            current = parent
        }

        return nil
    }

    private func parseCommandLine(_ command: String) -> (executable: String, arguments: [String])? {
        let parts = command.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let executable = parts.first else {
            return nil
        }

        return (executable: executable, arguments: Array(parts.dropFirst()))
    }

    private func makeRequestPayload(dictation: String) throws -> Data {
        let request: [String: Any] = [
            "dictation": dictation,
            "preset": "auto",
        ]

        let requestData = try JSONSerialization.data(withJSONObject: request)
        var payload = requestData
        payload.append(0x0A)
        return payload
    }

    private struct ProcessRunResult {
        let executablePath: String
        let arguments: [String]
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let durationMs: Int
    }

    private func runProcess(command: CommandSpec, requestPayload: Data) async throws -> ProcessRunResult {
        let process = Process()
        guard let executablePath = resolveExecutablePath(namedOrPathed: command.executable) else {
            throw LaunchError.executableNotFound
        }
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = command.arguments
        process.currentDirectoryURL = command.workingDirectory

        var processEnvironment = environment
        processEnvironment["PATH"] = environment["PATH"]
        for (key, value) in command.additionalEnvironment {
            if key == "PYTHONPATH",
               let existing = processEnvironment[key],
               !existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                processEnvironment[key] = "\(value):\(existing)"
            } else {
                processEnvironment[key] = value
            }
        }
        process.environment = processEnvironment

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw LaunchError.executableNotFound
        }

        stdinPipe.fileHandleForWriting.write(requestPayload)
        stdinPipe.fileHandleForWriting.closeFile()

        let timeoutNanos = UInt64(timeoutSeconds) * 1_000_000_000
        let start = Date()

        return try await withThrowingTaskGroup(of: ProcessRunResult.self) { group in
            group.addTask {
                process.waitUntilExit()
                let stdout = String(data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let stderr = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let durationMs = Int(Date().timeIntervalSince(start) * 1000)
                return ProcessRunResult(
                    executablePath: executablePath,
                    arguments: command.arguments,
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
                    throw FormatterError.timeout(seconds: self.timeoutSeconds)
                }

                while !Task.isCancelled {
                    try await Task.sleep(nanoseconds: 50_000_000)
                }
                throw CancellationError()
            }

            defer { group.cancelAll() }
            guard let first = try await group.next() else {
                throw FormatterError.runtimeFailure(exitCode: -1, details: "No formatter result returned.")
            }

            return first
        }
    }

    private func parseResponse(stdout: String, originalTranscript: String) throws -> FormatterResponse {
        let nonEmptyLines = stdout
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard nonEmptyLines.count == 1,
              let responseData = nonEmptyLines[0].data(using: .utf8),
              let responseJSON = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any]
        else {
            throw FormatterError.malformedOutput
        }

        guard let markdownRaw = responseJSON["markdown"] as? String else {
            throw FormatterError.malformedOutput
        }

        let markdown = markdownRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !markdown.isEmpty else {
            throw FormatterError.malformedOutput
        }

        let debugTranscriptRaw = responseJSON["debug_transcript"] as? String
        let normalizedDebug = (debugTranscriptRaw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let debugTranscript = normalizedDebug.isEmpty && !originalTranscript.isEmpty ? originalTranscript : normalizedDebug

        if debugTranscript.isEmpty && !originalTranscript.isEmpty {
            throw FormatterError.malformedOutput
        }

        return FormatterResponse(
            markdown: markdown,
            debugTranscript: debugTranscript,
            meta: responseJSON["meta"] as? [String: Any]
        )
    }

    private func sanitizedDetails(from stderr: String) -> String {
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "No stderr output."
        }

        let knownSecrets = [
            environment["DSPY_API_KEY"] ?? "",
            environment["OPENAI_API_KEY"] ?? "",
        ]
        let redacted = SecretRedactor.redact(trimmed, knownSecrets: knownSecrets)

        if redacted.count <= 240 {
            return redacted
        }

        let index = redacted.index(redacted.startIndex, offsetBy: 240)
        return String(redacted[..<index]) + "..."
    }

    private func resolveExecutablePath(namedOrPathed value: String) -> String? {
        let fileManager = FileManager.default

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

        for component in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"] {
            let candidate = component + "/" + value
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }

        return nil
    }

    private func normalizeMeta(_ rawMeta: [String: Any]?) -> [String: String] {
        guard let rawMeta else {
            return [:]
        }
        var output: [String: String] = [:]
        for (key, value) in rawMeta {
            output[key] = String(describing: value)
        }
        return output
    }
}

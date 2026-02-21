import Foundation

enum TranscriptionEngineFactoryError: Error, LocalizedError {
    case unsupportedEngine(value: String, source: String)

    var errorDescription: String? {
        switch self {
        case let .unsupportedEngine(value, source):
            return """
            Transcription failed (runtime-failure): unsupported STT_ENGINE_DEFAULT '\(value)' from \(source).
            Supported values: whisperkit, sherpaOnnxParakeet.
            """
        }
    }
}

enum TranscriptionEngineFactory {
    static func make(
        engineOverride: TranscriptionEngineType? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        dotenvPath: URL? = nil
    ) throws -> TranscriptionEngine {
        let dotenv = parseDotEnv(dotenvPath: dotenvPath)
        let resolvedEnvironment = mergeEnvironment(dotenv: dotenv, process: environment)

        let engineType = try resolveEngineType(
            override: engineOverride,
            dotenv: dotenv,
            process: environment
        )

        switch engineType {
        case .whisperkit:
            return WhisperKitEngine(environment: resolvedEnvironment)
        case .sherpaOnnxParakeet:
            return SherpaOnnxEngine(environment: resolvedEnvironment)
        }
    }

    private static func resolveEngineType(
        override: TranscriptionEngineType?,
        dotenv: [String: String],
        process: [String: String]
    ) throws -> TranscriptionEngineType {
        if let override {
            return override
        }

        if let dotenvValue = dotenv["STT_ENGINE_DEFAULT"] {
            if let type = TranscriptionEngineType(configValue: dotenvValue) {
                return type
            }
            throw TranscriptionEngineFactoryError.unsupportedEngine(value: dotenvValue, source: ".env")
        }

        if let processValue = process["STT_ENGINE_DEFAULT"] {
            if let type = TranscriptionEngineType(configValue: processValue) {
                return type
            }
            throw TranscriptionEngineFactoryError.unsupportedEngine(value: processValue, source: "process environment")
        }

        return .defaultEngine
    }

    private static func mergeEnvironment(dotenv: [String: String], process: [String: String]) -> [String: String] {
        var merged = process
        for (key, value) in dotenv {
            merged[key] = value
        }
        return merged
    }

    private static func parseDotEnv(dotenvPath: URL?) -> [String: String] {
        let pathURL: URL
        if let dotenvPath {
            pathURL = dotenvPath
        } else {
            pathURL = RuntimeConfigResolver.resolveDotEnvPath()
        }

        guard let data = try? Data(contentsOf: pathURL),
              let content = String(data: data, encoding: .utf8) else {
            return [:]
        }

        var values: [String: String] = [:]
        for line in content.split(whereSeparator: \.isNewline) {
            let rawLine = String(line).trimmingCharacters(in: .whitespaces)
            if rawLine.isEmpty || rawLine.hasPrefix("#") {
                continue
            }

            let parts = rawLine.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else {
                continue
            }

            let key = String(parts[0]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else {
                continue
            }

            var value = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            values[key] = value
        }

        return values
    }
}

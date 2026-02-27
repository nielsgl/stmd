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
    private static let engineDefaultKey = "STT_ENGINE_DEFAULT"

    static func make(
        engineOverride: TranscriptionEngineType? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        dotenvPath: URL? = nil,
        runtimeOverrides: [String: String] = [:]
    ) throws -> TranscriptionEngine {
        let dotenv = parseDotEnv(dotenvPath: dotenvPath)
        let resolvedEnvironment = mergeEnvironment(
            dotenv: dotenv,
            process: environment,
            runtimeOverrides: runtimeOverrides
        )

        let engineType = try resolveEngineType(
            override: engineOverride,
            runtimeOverrides: runtimeOverrides,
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

    static func validateConfiguration(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        dotenvPath: URL? = nil,
        runtimeOverrides: [String: String] = [:]
    ) -> [String] {
        do {
            let engine = try make(
                environment: environment,
                dotenvPath: dotenvPath,
                runtimeOverrides: runtimeOverrides
            )
            if let validating = engine as? TranscriptionConfigurationValidating {
                return validating.validateConfiguration()
            }
            return []
        } catch {
            return [error.localizedDescription]
        }
    }

    private static func resolveEngineType(
        override: TranscriptionEngineType?,
        runtimeOverrides: [String: String],
        dotenv: [String: String],
        process: [String: String]
    ) throws -> TranscriptionEngineType {
        if let override {
            return override
        }

        if let runtimeValue = runtimeOverrides[engineDefaultKey] {
            if let type = TranscriptionEngineType(configValue: runtimeValue) {
                return type
            }
            throw TranscriptionEngineFactoryError.unsupportedEngine(value: runtimeValue, source: "runtime overrides")
        }

        if let dotenvValue = dotenv[engineDefaultKey] {
            if let type = TranscriptionEngineType(configValue: dotenvValue) {
                return type
            }
            throw TranscriptionEngineFactoryError.unsupportedEngine(value: dotenvValue, source: ".env")
        }

        if let processValue = process[engineDefaultKey] {
            if let type = TranscriptionEngineType(configValue: processValue) {
                return type
            }
            throw TranscriptionEngineFactoryError.unsupportedEngine(value: processValue, source: "process environment")
        }

        return .defaultEngine
    }

    private static func mergeEnvironment(
        dotenv: [String: String],
        process: [String: String],
        runtimeOverrides: [String: String]
    ) -> [String: String] {
        var merged = process
        for (key, value) in dotenv {
            merged[key] = value
        }
        for (key, value) in runtimeOverrides {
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

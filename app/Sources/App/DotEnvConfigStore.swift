import Foundation

struct DotEnvConfigStore {
    enum DotEnvStoreError: Error, LocalizedError {
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case let .writeFailed(path):
                return "Failed to persist .env configuration at \(path)."
            }
        }
    }

    let dotEnvPath: URL
    private let fileManager: FileManager

    init(
        dotEnvPath: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default,
        currentDirectoryPath: String = FileManager.default.currentDirectoryPath
    ) {
        self.dotEnvPath = dotEnvPath ?? RuntimeConfigResolver.resolveDotEnvPath(
            environment: environment,
            fileManager: fileManager,
            currentDirectoryPath: currentDirectoryPath
        )
        self.fileManager = fileManager
    }

    func loadValues(keys: [String]) -> [String: String] {
        let parsed = parseDotEnv()
        var values: [String: String] = [:]
        for key in keys {
            values[key] = parsed[key] ?? ""
        }
        return values
    }

    func parseDotEnv() -> [String: String] {
        guard let data = try? Data(contentsOf: dotEnvPath),
              let content = String(data: data, encoding: .utf8) else {
            return [:]
        }

        var values: [String: String] = [:]
        for line in content.split(whereSeparator: \.isNewline) {
            let rawLine = String(line).trimmingCharacters(in: .whitespaces)
            guard !rawLine.isEmpty, !rawLine.hasPrefix("#") else {
                continue
            }

            guard let key = assignmentKey(from: rawLine) else {
                continue
            }

            let parts = rawLine.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else {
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

    func update(values: [String: String]) throws {
        let existingContent = (try? String(contentsOf: dotEnvPath, encoding: .utf8)) ?? ""
        var lines = existingContent.split(
            separator: "\n",
            omittingEmptySubsequences: false
        ).map(String.init)

        var seenKeys = Set<String>()
        for index in lines.indices {
            guard let key = assignmentKey(from: lines[index]), let newValue = values[key] else {
                continue
            }
            lines[index] = "\(key)=\(serializedValue(newValue))"
            seenKeys.insert(key)
        }

        for key in values.keys.sorted() where !seenKeys.contains(key) {
            guard let value = values[key] else { continue }
            lines.append("\(key)=\(serializedValue(value))")
        }

        let merged = lines.joined(separator: "\n") + "\n"
        try writeAtomically(content: merged)
    }

    private func writeAtomically(content: String) throws {
        let parent = dotEnvPath.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
            let tempURL = parent.appendingPathComponent(".env.tmp.\(UUID().uuidString)")
            try content.write(to: tempURL, atomically: true, encoding: .utf8)

            if fileManager.fileExists(atPath: dotEnvPath.path) {
                _ = try fileManager.replaceItemAt(dotEnvPath, withItemAt: tempURL)
            } else {
                try fileManager.moveItem(at: tempURL, to: dotEnvPath)
            }
        } catch {
            throw DotEnvStoreError.writeFailed(dotEnvPath.path)
        }
    }

    private func assignmentKey(from line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.hasPrefix("#") else {
            return nil
        }

        let withoutExport: String
        if trimmed.hasPrefix("export ") {
            withoutExport = String(trimmed.dropFirst("export ".count))
        } else {
            withoutExport = trimmed
        }

        let parts = withoutExport.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard !parts.isEmpty else {
            return nil
        }

        let key = String(parts[0]).trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else {
            return nil
        }

        let pattern = "^[A-Za-z_][A-Za-z0-9_]*$"
        guard key.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }

        return key
    }

    private func serializedValue(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}

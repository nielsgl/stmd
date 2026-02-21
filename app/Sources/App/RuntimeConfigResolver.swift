import Foundation

enum RuntimeConfigResolver {
    static func resolveDotEnvPath(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default,
        currentDirectoryPath: String = FileManager.default.currentDirectoryPath
    ) -> URL {
        let candidates = candidateDotEnvPaths(environment: environment, currentDirectoryPath: currentDirectoryPath)

        for candidate in candidates where fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }

        return candidates.first ?? URL(fileURLWithPath: currentDirectoryPath).appendingPathComponent(".env")
    }

    private static func candidateDotEnvPaths(
        environment: [String: String],
        currentDirectoryPath: String
    ) -> [URL] {
        var candidates: [URL] = []

        if let explicitPath = environment["STMD_DOTENV_PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !explicitPath.isEmpty {
            candidates.append(URL(fileURLWithPath: explicitPath))
        }

        if let formatterRoot = environment["FORMATTER_PROJECT_ROOT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !formatterRoot.isEmpty {
            candidates.append(URL(fileURLWithPath: formatterRoot, isDirectory: true).appendingPathComponent(".env"))
        }

        if let sourceRoot = environment["SOURCE_ROOT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sourceRoot.isEmpty {
            let sourceURL = URL(fileURLWithPath: sourceRoot, isDirectory: true)
            candidates.append(sourceURL.appendingPathComponent(".env"))
            candidates.append(sourceURL.deletingLastPathComponent().appendingPathComponent(".env"))
        }

        if let projectDir = environment["PROJECT_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !projectDir.isEmpty {
            let projectURL = URL(fileURLWithPath: projectDir, isDirectory: true)
            candidates.append(projectURL.appendingPathComponent(".env"))
            candidates.append(projectURL.deletingLastPathComponent().appendingPathComponent(".env"))
        }

        let cwd = URL(fileURLWithPath: currentDirectoryPath, isDirectory: true)
        candidates.append(cwd.appendingPathComponent(".env"))
        candidates.append(cwd.deletingLastPathComponent().appendingPathComponent(".env"))

        var seen: Set<String> = []
        return candidates.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }
}

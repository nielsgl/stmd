import Foundation

actor ManagedSherpaRuntime {
    static let shared = ManagedSherpaRuntime()

    private var activeTask: Task<String, Error>?
    private var cachedCLIPath: String?

    func ensureCLIPath(environment: [String: String] = ProcessInfo.processInfo.environment) async throws -> String {
        let fileManager = FileManager.default
        let binDir = runtimeRoot(environment: environment).appendingPathComponent("bin", isDirectory: true)

        if let cachedCLIPath, fileManager.isExecutableFile(atPath: cachedCLIPath) {
            return cachedCLIPath
        }

        if let existing = findCLI(in: binDir.path, fileManager: fileManager) {
            cachedCLIPath = existing
            return existing
        }

        if let task = activeTask {
            return try await task.value
        }

        let task = Task<String, Error> {
            let url = runtimeURL(environment: environment)
            try fileManager.createDirectory(at: runtimeRoot(environment: environment), withIntermediateDirectories: true)
            let archiveURL = fileManager.temporaryDirectory.appendingPathComponent("dictatemd-sherpa-runtime.tar.bz2")

            if fileManager.fileExists(atPath: archiveURL.path) {
                try? fileManager.removeItem(at: archiveURL)
            }

            let (downloaded, _) = try await URLSession.shared.download(from: url)
            if fileManager.fileExists(atPath: archiveURL.path) {
                try? fileManager.removeItem(at: archiveURL)
            }
            try fileManager.moveItem(at: downloaded, to: archiveURL)

            let extractDir = fileManager.temporaryDirectory.appendingPathComponent("dictatemd-sherpa-runtime-extract", isDirectory: true)
            if fileManager.fileExists(atPath: extractDir.path) {
                try? fileManager.removeItem(at: extractDir)
            }
            try fileManager.createDirectory(at: extractDir, withIntermediateDirectories: true)

            try runTarExtract(archiveURL: archiveURL, destination: extractDir)

            let topEntries = (try? fileManager.contentsOfDirectory(at: extractDir, includingPropertiesForKeys: nil)) ?? []
            let sourceFolder: URL
            if topEntries.count == 1, topEntries[0].hasDirectoryPath {
                sourceFolder = topEntries[0]
            } else {
                sourceFolder = extractDir
            }

            let targetRoot = runtimeRoot(environment: environment)
            if fileManager.fileExists(atPath: targetRoot.path) {
                try? fileManager.removeItem(at: targetRoot)
            }
            try fileManager.moveItem(at: sourceFolder, to: targetRoot)

            try? fileManager.removeItem(at: archiveURL)
            try? fileManager.removeItem(at: extractDir)

            guard let cli = findCLI(in: targetRoot.appendingPathComponent("bin", isDirectory: true).path, fileManager: fileManager) else {
                throw TranscriptionError.cliMissing
            }
            return cli
        }

        activeTask = task
        defer { activeTask = nil }
        let cli = try await task.value
        cachedCLIPath = cli
        return cli
    }

    func clearTransientCache() {
        cachedCLIPath = nil
    }

    private func runtimeURL(environment: [String: String]) -> URL {
        if let configured = environment["STMD_SHERPA_RUNTIME_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !configured.isEmpty,
           let url = URL(string: configured) {
            return url
        }

        return URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.12.25/sherpa-onnx-v1.12.25-osx-universal2-shared-no-tts.tar.bz2")!
    }

    private func runtimeRoot(environment: [String: String]) -> URL {
        let fileManager = FileManager.default
        if let configured = environment["STMD_SHERPA_RUNTIME_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !configured.isEmpty {
            return URL(fileURLWithPath: configured, isDirectory: true)
        }

        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("DictateMD", isDirectory: true)
            .appendingPathComponent("SherpaRuntime", isDirectory: true)
    }

    private func findCLI(in binPath: String, fileManager: FileManager) -> String? {
        let candidates = [
            "sherpa-onnx-offline",
            "sherpa-onnx",
            "sherpa-onnx-offline-cli",
        ]

        for candidate in candidates {
            let path = URL(fileURLWithPath: binPath, isDirectory: true).appendingPathComponent(candidate).path
            if fileManager.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    private func runTarExtract(archiveURL: URL, destination: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-xjf", archiveURL.path, "-C", destination.path]

        let stderrPipe = Pipe()
        process.standardError = stderrPipe

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let stderr = String(data: data, encoding: .utf8) ?? ""
            throw TranscriptionError.runtimeFailure(exitCode: process.terminationStatus, details: stderr)
        }
    }
}

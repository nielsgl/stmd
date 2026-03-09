import CryptoKit
import Foundation

protocol ModelManaging {
    func listModels() throws -> [ModelCatalogEntry]
    func hasAnyModelsAvailable() throws -> Bool
    func downloadModel(id: String, progress: ((ModelDownloadProgress) -> Void)?) async throws
    func cancelDownload(id: String)
    func setCurrentModel(id: String) throws
    func getCurrentModel() throws -> String?
    func deleteModel(id: String) throws
    func recommendedModelID() throws -> String
    func localModelPath(for modelID: String) throws -> String?
    func lastDownloadDurationMs(for modelID: String) -> Int?
}

enum ModelManagerError: Error, LocalizedError {
    case modelNotFound(String)
    case invalidManifest(String)
    case downloadFailed(String)
    case checksumMismatch(expected: String, actual: String)
    case extractionFailed(String)

    var errorDescription: String? {
        switch self {
        case let .modelNotFound(modelID):
            return "Model '\(modelID)' was not found in manifest."
        case let .invalidManifest(reason):
            return "Model manifest is invalid: \(reason)"
        case let .downloadFailed(reason):
            return "Model download failed: \(reason)"
        case let .checksumMismatch(expected, actual):
            return "Checksum mismatch. Expected \(expected), got \(actual)."
        case let .extractionFailed(reason):
            return "Model extraction failed: \(reason)"
        }
    }
}

final class ModelManager: ModelManaging {
    private let fileManager: FileManager
    private let environment: [String: String]
    private let stateQueue = DispatchQueue(label: "dictatemd.model-manager.state")

    private var activeDownloadTask: Task<Void, Error>?
    private var activeDownloadModelID: String?
    private var lastDownloadDurationsMs: [String: Int] = [:]

    init(
        fileManager: FileManager = .default,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.fileManager = fileManager
        self.environment = environment
    }

    func listModels() throws -> [ModelCatalogEntry] {
        let catalog = try ModelCatalogLoader.loadManifest(environment: environment)
        return try catalog.models.map { model in
            guard let modelEngine = model.engineType,
                  let url = URL(string: model.downloadURL) else {
                throw ModelManagerError.invalidManifest("Invalid model entry for '\(model.id)'")
            }
            return ModelCatalogEntry(
                id: model.id,
                name: model.name,
                engineType: modelEngine,
                sizeMB: model.sizeMB,
                isRecommended: model.id == catalog.recommendedModelID,
                isDownloaded: fileManager.fileExists(atPath: modelsDirectory().appendingPathComponent(model.localFolderName, isDirectory: true).path),
                downloadURL: url,
                sha256: model.sha256,
                localFolderName: model.localFolderName
            )
        }
    }

    func hasAnyModelsAvailable() throws -> Bool {
        try listModels().contains { $0.isDownloaded }
    }

    func recommendedModelID() throws -> String {
        try ModelCatalogLoader.loadManifest(environment: environment).recommendedModelID
    }

    func downloadModel(id: String, progress: ((ModelDownloadProgress) -> Void)?) async throws {
        let start = Date()
        let catalog = try ModelCatalogLoader.loadManifest(environment: environment)
        guard let model = catalog.models.first(where: { $0.id == id }),
              let downloadURL = URL(string: model.downloadURL) else {
            throw ModelManagerError.modelNotFound(id)
        }

        try fileManager.createDirectory(at: modelsDirectory(), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: temporaryDirectory(), withIntermediateDirectories: true)

        let destinationFolder = modelsDirectory().appendingPathComponent(model.localFolderName, isDirectory: true)
        if fileManager.fileExists(atPath: destinationFolder.path) {
            stateQueue.sync {
                lastDownloadDurationsMs[id] = 0
            }
            progress?(ModelDownloadProgress(modelID: id, downloadedBytes: 0, totalBytes: 0, percentage: 100, speedMBps: 0, phase: .completed))
            return
        }

        let downloadFileName = downloadURL.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let archiveName = downloadFileName.isEmpty ? "\(id)-download.tar.gz" : "\(id)-\(downloadFileName)"
        let archiveURL = temporaryDirectory().appendingPathComponent(archiveName)
        if fileManager.fileExists(atPath: archiveURL.path) {
            try? fileManager.removeItem(at: archiveURL)
        }

        var task: Task<Void, Error>?
        stateQueue.sync {
            guard activeDownloadTask == nil else {
                return
            }
            let createdTask = Task<Void, Error> {
            let (downloaded, total, digest) = try await downloadArchive(
                from: downloadURL,
                to: archiveURL,
                modelID: id,
                progress: progress
            )

            let expected = model.sha256.lowercased()
            if !expected.isEmpty, digest.lowercased() != expected {
                throw ModelManagerError.checksumMismatch(expected: expected, actual: digest)
            }

            progress?(ModelDownloadProgress(modelID: id, downloadedBytes: downloaded, totalBytes: total, percentage: 100, speedMBps: 0, phase: .extracting))

            let stagingFolder = temporaryDirectory().appendingPathComponent("\(id)-extract", isDirectory: true)
            if fileManager.fileExists(atPath: stagingFolder.path) {
                try? fileManager.removeItem(at: stagingFolder)
            }
            try fileManager.createDirectory(at: stagingFolder, withIntermediateDirectories: true)

            do {
                try extractArchive(at: archiveURL, to: stagingFolder)
            } catch {
                throw ModelManagerError.extractionFailed(error.localizedDescription)
            }

            let extractedEntries = (try? fileManager.contentsOfDirectory(at: stagingFolder, includingPropertiesForKeys: nil)) ?? []
            let sourceFolder: URL
            if extractedEntries.count == 1,
               extractedEntries[0].hasDirectoryPath {
                sourceFolder = extractedEntries[0]
            } else {
                sourceFolder = stagingFolder
            }

            if fileManager.fileExists(atPath: destinationFolder.path) {
                try? fileManager.removeItem(at: destinationFolder)
            }
            try fileManager.moveItem(at: sourceFolder, to: destinationFolder)
            try? fileManager.removeItem(at: stagingFolder)
            try? fileManager.removeItem(at: archiveURL)

            stateQueue.sync {
                lastDownloadDurationsMs[id] = Int(Date().timeIntervalSince(start) * 1000)
            }

            progress?(ModelDownloadProgress(modelID: id, downloadedBytes: downloaded, totalBytes: total, percentage: 100, speedMBps: 0, phase: .completed))
            }
            activeDownloadTask = createdTask
            activeDownloadModelID = id
            task = createdTask
        }
        guard let task else {
            throw ModelManagerError.downloadFailed("another download is already in progress")
        }

        defer {
            stateQueue.sync {
                activeDownloadTask = nil
                activeDownloadModelID = nil
            }
        }

        do {
            try await task.value
        } catch is CancellationError {
            progress?(ModelDownloadProgress(modelID: id, downloadedBytes: 0, totalBytes: 0, percentage: 0, speedMBps: 0, phase: .canceled))
            throw ModelManagerError.downloadFailed("Download canceled")
        } catch {
            progress?(ModelDownloadProgress(modelID: id, downloadedBytes: 0, totalBytes: 0, percentage: 0, speedMBps: 0, phase: .failed))
            throw error
        }
    }

    func cancelDownload(id: String) {
        stateQueue.sync {
            if activeDownloadModelID == id {
                activeDownloadTask?.cancel()
                activeDownloadTask = nil
                activeDownloadModelID = nil
            }
        }
    }

    func setCurrentModel(id: String) throws {
        let entries = try listModels()
        guard entries.contains(where: { $0.id == id }) else {
            throw ModelManagerError.modelNotFound(id)
        }
        try id.data(using: .utf8)?.write(to: currentModelPath(), options: .atomic)
    }

    func getCurrentModel() throws -> String? {
        guard fileManager.fileExists(atPath: currentModelPath().path) else {
            return nil
        }
        let value = try String(contentsOf: currentModelPath(), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    func deleteModel(id: String) throws {
        let entries = try listModels()
        guard let entry = entries.first(where: { $0.id == id }) else {
            throw ModelManagerError.modelNotFound(id)
        }
        let folder = modelsDirectory().appendingPathComponent(entry.localFolderName, isDirectory: true)
        if fileManager.fileExists(atPath: folder.path) {
            try fileManager.removeItem(at: folder)
        }

        if try getCurrentModel() == id {
            try? fileManager.removeItem(at: currentModelPath())
        }
    }

    func localModelPath(for modelID: String) throws -> String? {
        let catalog = try ModelCatalogLoader.loadManifest(environment: environment)
        guard let entry = catalog.models.first(where: { $0.id == modelID }) else {
            return nil
        }

        let folder = modelsDirectory().appendingPathComponent(entry.localFolderName, isDirectory: true)
        guard fileManager.fileExists(atPath: folder.path) else {
            return nil
        }

        for candidate in [
            "model.nemo",
            "model.onnx",
            "encoder.onnx",
        ] {
            let file = folder.appendingPathComponent(candidate)
            if fileManager.fileExists(atPath: file.path) {
                return file.path
            }
        }

        return folder.path
    }

    func lastDownloadDurationMs(for modelID: String) -> Int? {
        stateQueue.sync {
            lastDownloadDurationsMs[modelID]
        }
    }

    private func modelsDirectory() -> URL {
        if let configured = environment["STMD_MODEL_CACHE_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !configured.isEmpty {
            return URL(fileURLWithPath: configured, isDirectory: true)
        }

        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("DictateMD", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }

    private func temporaryDirectory() -> URL {
        fileManager.temporaryDirectory.appendingPathComponent("dictatemd-models", isDirectory: true)
    }

    private func currentModelPath() -> URL {
        modelsDirectory().appendingPathComponent("current-model-id.txt")
    }

    private func extractArchive(at archiveURL: URL, to destinationFolder: URL) throws {
        let fileName = archiveURL.lastPathComponent.lowercased()

        if fileName.hasSuffix(".zip") {
            try runExtractionTool(executable: "/usr/bin/unzip", arguments: ["-oq", archiveURL.path, "-d", destinationFolder.path])
            return
        }

        if fileName.hasSuffix(".tar.gz") || fileName.hasSuffix(".tgz") {
            try runExtractionTool(executable: "/usr/bin/tar", arguments: ["-xzf", archiveURL.path, "-C", destinationFolder.path])
            return
        }

        if fileName.hasSuffix(".tar.bz2") || fileName.hasSuffix(".tbz2") {
            try runExtractionTool(executable: "/usr/bin/tar", arguments: ["-xjf", archiveURL.path, "-C", destinationFolder.path])
            return
        }

        throw ModelManagerError.extractionFailed("unsupported archive extension for \(archiveURL.lastPathComponent)")
    }

    private func downloadArchive(
        from downloadURL: URL,
        to archiveURL: URL,
        modelID: String,
        progress: ((ModelDownloadProgress) -> Void)?
    ) async throws -> (downloaded: Int64, total: Int64, digest: String) {
        if downloadURL.isFileURL {
            guard fileManager.fileExists(atPath: downloadURL.path) else {
                throw ModelManagerError.downloadFailed("local archive not found at \(downloadURL.path)")
            }

            let data = try Data(contentsOf: downloadURL)
            try data.write(to: archiveURL, options: .atomic)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let size = Int64(data.count)
            progress?(ModelDownloadProgress(
                modelID: modelID,
                downloadedBytes: size,
                totalBytes: size,
                percentage: 100,
                speedMBps: 0,
                phase: .downloading
            ))
            return (size, size, digest)
        }

        let (bytes, response) = try await URLSession.shared.bytes(from: downloadURL)
        let total = max(response.expectedContentLength, 0)
        let handle = try FileHandle(forWritingTo: archiveURL, createIfNeeded: true)
        defer {
            try? handle.close()
        }

        var hasher = SHA256()
        var downloaded: Int64 = 0
        let chunkSize = 64 * 1024
        var chunk = Data()
        let startedAt = Date()

        for try await byte in bytes {
            chunk.append(byte)
            if chunk.count >= chunkSize {
                try handle.write(contentsOf: chunk)
                hasher.update(data: chunk)
                downloaded += Int64(chunk.count)
                let elapsed = max(Date().timeIntervalSince(startedAt), 0.001)
                let speedMBps = (Double(downloaded) / 1_048_576.0) / elapsed
                let percentage = total > 0 ? (Double(downloaded) / Double(total) * 100.0) : 0
                progress?(ModelDownloadProgress(modelID: modelID, downloadedBytes: downloaded, totalBytes: total, percentage: percentage, speedMBps: speedMBps, phase: .downloading))
                chunk.removeAll(keepingCapacity: true)
            }

            try Task.checkCancellation()
        }

        if !chunk.isEmpty {
            try handle.write(contentsOf: chunk)
            hasher.update(data: chunk)
            downloaded += Int64(chunk.count)
        }

        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (downloaded, total, digest)
    }

    private func runExtractionTool(executable: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let stderr = String(data: data, encoding: .utf8) ?? ""
            throw ModelManagerError.extractionFailed(stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

private extension FileHandle {
    convenience init(forWritingTo url: URL, createIfNeeded: Bool) throws {
        if createIfNeeded, !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        try self.init(forWritingTo: url)
    }
}

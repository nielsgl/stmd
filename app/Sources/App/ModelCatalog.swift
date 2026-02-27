import Foundation

struct ModelCatalogEntry: Identifiable, Equatable {
    let id: String
    let name: String
    let engineType: TranscriptionEngineType
    let sizeMB: Int
    let isRecommended: Bool
    let isDownloaded: Bool
    let downloadURL: URL
    let sha256: String
    let localFolderName: String
}

struct ModelDownloadProgress {
    enum Phase: String {
        case downloading
        case extracting
        case completed
        case failed
        case canceled
    }

    let modelID: String
    let downloadedBytes: Int64
    let totalBytes: Int64
    let percentage: Double
    let speedMBps: Double
    let phase: Phase
}

struct ModelCatalog {
    let version: String
    let recommendedModelID: String
    let models: [ModelCatalogManifestEntry]

    struct ModelCatalogManifestEntry: Decodable {
        let id: String
        let name: String
        let engineTypeRaw: String
        let sizeMB: Int
        let downloadURL: String
        let sha256: String
        let localFolderName: String

        enum CodingKeys: String, CodingKey {
            case id
            case name
            case engineTypeRaw = "engine_type"
            case sizeMB = "size_mb"
            case downloadURL = "download_url"
            case sha256
            case localFolderName = "local_folder_name"
        }

        var engineType: TranscriptionEngineType? {
            TranscriptionEngineType(configValue: engineTypeRaw)
        }
    }
}

private struct ModelCatalogManifestRoot: Decodable {
    let version: String
    let recommendedModelID: String
    let models: [ModelCatalog.ModelCatalogManifestEntry]

    enum CodingKeys: String, CodingKey {
        case version
        case recommendedModelID = "recommended_model_id"
        case models
    }
}

enum ModelCatalogLoader {
    static func loadManifest(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> ModelCatalog {
        let data: Data
        if let manifestURL = try? resolveManifestURL(environment: environment),
           let loaded = try? Data(contentsOf: manifestURL) {
            data = loaded
        } else {
            data = Data(embeddedManifestJSON.utf8)
        }
        let decoder = JSONDecoder()
        let root = try decoder.decode(ModelCatalogManifestRoot.self, from: data)

        guard !root.recommendedModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ModelManagerError.invalidManifest("recommended_model_id is empty")
        }

        if root.models.isEmpty {
            throw ModelManagerError.invalidManifest("models[] is empty")
        }

        for entry in root.models {
            guard entry.engineType != nil else {
                throw ModelManagerError.invalidManifest("engine_type is invalid for model '\(entry.id)'")
            }
            guard URL(string: entry.downloadURL) != nil else {
                throw ModelManagerError.invalidManifest("download_url is invalid for model '\(entry.id)'")
            }
            guard !entry.localFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ModelManagerError.invalidManifest("local_folder_name is empty for model '\(entry.id)'")
            }
        }

        return ModelCatalog(
            version: root.version,
            recommendedModelID: root.recommendedModelID,
            models: root.models
        )
    }

    private static func resolveManifestURL(environment: [String: String]) throws -> URL {
        if let configured = environment["STMD_MODEL_MANIFEST_PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !configured.isEmpty {
            return URL(fileURLWithPath: configured)
        }

        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let direct = cwd.appendingPathComponent("docs/models/parakeet-manifest.json")
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }

        let parent = cwd.deletingLastPathComponent().appendingPathComponent("docs/models/parakeet-manifest.json")
        if FileManager.default.fileExists(atPath: parent.path) {
            return parent
        }

        throw ModelManagerError.invalidManifest("Could not resolve parakeet manifest. Set STMD_MODEL_MANIFEST_PATH.")
    }

    private static let embeddedManifestJSON = """
    {
      "version": "1.0",
      "recommended_model_id": "parakeet-v3-int8",
      "models": [
        {
          "id": "parakeet-v3-int8",
          "name": "Parakeet V3 int8",
          "engine_type": "sherpaOnnxParakeet",
          "size_mb": 1200,
          "download_url": "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8.tar.bz2",
          "sha256": "",
          "local_folder_name": "parakeet-v3-int8"
        }
      ]
    }
    """
}

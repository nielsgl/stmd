import AppKit
import AVFoundation
import Combine
import SwiftUI

private struct UITestLaunchOptions {
    let isEnabled: Bool
    let fixtureDirectory: URL?
    let userDefaultsSuiteName: String?
    let disableAutoDownload: Bool

    init(environment: [String: String]) {
        let modeValue = environment["STMD_UI_TEST_MODE"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let explicitEnabled = ["1", "true", "yes"].contains(modeValue)

        let fixturePath = environment["STMD_UI_TEST_FIXTURE_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fixtureDirectory = fixturePath.isEmpty ? nil : URL(fileURLWithPath: fixturePath, isDirectory: true)

        isEnabled = explicitEnabled
        self.fixtureDirectory = fixtureDirectory

        let suiteName = environment["STMD_UI_TEST_USERDEFAULTS_SUITE"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        userDefaultsSuiteName = suiteName.isEmpty ? nil : suiteName

        let disableAutoDownloadValue = environment["STMD_UI_TEST_DISABLE_AUTODOWNLOAD"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        disableAutoDownload = ["1", "true", "yes"].contains(disableAutoDownloadValue)
    }

    var userDefaults: UserDefaults? {
        guard let userDefaultsSuiteName else {
            return nil
        }
        return UserDefaults(suiteName: userDefaultsSuiteName)
    }

    func runtimeEnvironment(base: [String: String]) -> [String: String] {
        guard isEnabled else {
            return base
        }

        var merged = base

        if let fixtureDirectory {
            let manifestPath = fixtureDirectory.appendingPathComponent("parakeet-manifest.json").path
            merged["STMD_MODEL_MANIFEST_PATH"] = manifestPath
            merged["STMD_MODEL_CACHE_DIR"] = fixtureDirectory.appendingPathComponent("model-cache", isDirectory: true).path
            merged["STMD_DOTENV_PATH"] = fixtureDirectory.appendingPathComponent(".env").path
        }

        return merged
    }
}

@main
struct DictateMDApp: App {
    @StateObject private var coordinator = AppCoordinator()

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra("DictateMD", systemImage: "mic.fill") {
            MenuCommandsView(coordinator: coordinator)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppCoordinator: ObservableObject {
    let stateController: AppStateController

    @Published var hotkeyError: String?
    @Published private(set) var modelCatalog: [ModelCatalogEntry] = []
    @Published private(set) var modelDownloadProgress: ModelDownloadProgress?
    @Published private(set) var showOnboarding: Bool = false

    private let hotkeyManager: HotkeyManaging
    private let hudController: HUDPanelController
    private let audioRecorder: AudioRecording
    private var transcriptionEngine: TranscriptionEngine
    private let formatterEngine: FormatterEngine
    private let outputSink: SystemOutputSink
    private let settingsStore: AppSettingsStore
    private let modelManager: ModelManaging
    private let launchOptions: UITestLaunchOptions
    private let runtimeEnvironment: [String: String]
    private var settingsWindow: NSWindow?
    private var settings: AppSettings
    private var audioPlayer: AVAudioPlayer?
    private var cancellables = Set<AnyCancellable>()
    private var didStart = false

    init() {
        let processEnvironment = ProcessInfo.processInfo.environment
        launchOptions = UITestLaunchOptions(environment: processEnvironment)
        runtimeEnvironment = launchOptions.runtimeEnvironment(base: processEnvironment)

        let scopedUserDefaults = launchOptions.userDefaults ?? .standard
        settingsStore = AppSettingsStore(
            userDefaults: scopedUserDefaults,
            dotEnvStore: DotEnvConfigStore(environment: runtimeEnvironment)
        )
        settings = settingsStore.load()
        if launchOptions.isEnabled, launchOptions.disableAutoDownload {
            settings.autoDownloadRecommendedModelOnFirstRun = false
        }
        modelManager = ModelManager(environment: runtimeEnvironment)
        audioRecorder = AVAudioEngineRecorder()
        outputSink = SystemOutputSink(pasteMode: settings.pasteMode)
        let initialCatalog = (try? modelManager.listModels()) ?? []
        modelCatalog = initialCatalog
        showOnboarding = !initialCatalog.contains(where: { $0.isDownloaded })
        if settings.selectedModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let current = try? modelManager.getCurrentModel() {
                settings.selectedModelID = current
            }
        }

        do {
            let initialResolvedSherpaPath: String?
            if settings.sherpaOnnxModelPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let initialSelectedModelID = settings.selectedModelID.trimmingCharacters(in: .whitespacesAndNewlines)
                initialResolvedSherpaPath = initialSelectedModelID.isEmpty ? nil : (try? modelManager.localModelPath(for: initialSelectedModelID))
            } else {
                initialResolvedSherpaPath = settings.sherpaOnnxModelPath
            }
            transcriptionEngine = try TranscriptionEngineFactory.make(
                environment: runtimeEnvironment,
                dotenvPath: settingsStore.dotEnvPath,
                runtimeOverrides: settings.runtimeSTTOverrides(resolvedSherpaModelPath: initialResolvedSherpaPath)
            )
        } catch {
            let details = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            let message = details.isEmpty ? "Engine factory resolution failed." : details
            transcriptionEngine = FailingTranscriptionEngine(details: message)
        }
        formatterEngine = DSPySubprocessFormatter()
        stateController = AppStateController(
            audioRecorder: audioRecorder,
            transcriptionEngine: transcriptionEngine,
            formatterEngine: formatterEngine,
            outputSink: outputSink,
            runLoggingContext: RunLoggingContext(
                enabled: settings.artifactLoggingEnabled,
                configSnapshot: settings.runLoggingConfigSnapshot,
                pipelineMode: settings.pipelineMode,
                selectedModelID: settings.selectedModelID.isEmpty ? nil : settings.selectedModelID,
                downloadDurationMs: nil,
                cacheHit: nil,
                modelUnloadDelaySeconds: settings.modelUnloadTimeout.delaySeconds
            )
        )
        hotkeyManager = CarbonHotkeyManager()
        hudController = HUDPanelController()

        self.hotkeyManager.onToggleRequested = { [weak self] in
            Task { @MainActor [weak self] in
                self?.stateController.handleToggle()
            }
        }

        stateController.$hudState
            .sink { [weak self] state in
                self?.hudController.update(state: state) { [weak self] in
                    self?.stateController.dismissError()
                } openSystemSettings: { [weak self] in
                    self?.openPrivacySystemSettingsForCurrentError()
                }
            }
            .store(in: &cancellables)

        // Start hotkey registration at launch, independent from menu presentation.
        start()
    }

    func start() {
        guard !didStart else { return }
        didStart = true

        if launchOptions.isEnabled {
            hotkeyError = nil
        } else {
            do {
                try hotkeyManager.start()
                hotkeyError = nil
            } catch {
                let message = error.localizedDescription
                hotkeyError = message
                stateController.transitionToError(message)
            }
        }

        if showOnboarding {
            showSettingsWindow()
            if settings.autoDownloadRecommendedModelOnFirstRun {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    _ = await self.downloadRecommendedModel()
                }
            }
        }
    }

    var canPlayLastRecording: Bool {
        stateController.lastRecordingURL != nil
    }

    var activeTranscriptionEngineName: String {
        settings.sttEngineDefault.displayName
    }

    var pasteModeName: String {
        settings.pasteMode.displayName
    }

    var canCopyLastMarkdown: Bool {
        guard let markdown = stateController.lastMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !markdown.isEmpty
    }

    var canCopyLastTranscript: Bool {
        guard let transcript = stateController.lastTranscript?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !transcript.isEmpty
    }

    func playLastRecordingForDebug() {
        guard let recordingURL = stateController.lastRecordingURL else { return }

        do {
            audioPlayer = try AVAudioPlayer(contentsOf: recordingURL)
            audioPlayer?.prepareToPlay()
            audioPlayer?.play()
        } catch {
            stateController.transitionToError("Failed to play last recording: \(error.localizedDescription)")
        }
    }

    func copyLastMarkdown() {
        guard let markdown = stateController.lastMarkdown else { return }
        copyToClipboard(value: markdown, label: "markdown")
    }

    func copyLastTranscript() {
        guard let transcript = stateController.lastTranscript else { return }
        copyToClipboard(value: transcript, label: "transcript")
    }

    func showSettingsWindow() {
        let view = SettingsView(
            initialSettings: settings,
            dotEnvPath: settingsStore.dotEnvPath.path,
            initialModelCatalog: modelCatalog,
            initialModelProgress: modelDownloadProgress,
            showOnboarding: showOnboarding,
            onSave: { [weak self] updated in
                self?.applySettings(updated) ?? ["Settings coordinator is unavailable."]
            },
            onTestConfiguration: { [weak self] updated in
                self?.testConfiguration(updated) ?? ["Settings coordinator is unavailable."]
            },
            onRefreshModels: { [weak self] in
                self?.refreshModelCatalog() ?? []
            },
            onDownloadRecommendedModel: { [weak self] in
                await self?.downloadRecommendedModel() ?? "Settings coordinator is unavailable."
            },
            onDownloadModel: { [weak self] modelID in
                await self?.downloadModel(modelID) ?? "Settings coordinator is unavailable."
            },
            onDeleteModel: { [weak self] modelID in
                self?.deleteModel(modelID) ?? "Settings coordinator is unavailable."
            },
            onSelectModel: { [weak self] modelID in
                self?.selectModel(modelID) ?? "Settings coordinator is unavailable."
            },
            onCancelModelDownload: { [weak self] modelID in
                self?.cancelModelDownload(modelID)
            },
            onGetDownloadProgress: { [weak self] in
                self?.currentDownloadProgress()
            },
            onClose: { [weak self] in
                self?.settingsWindow?.orderOut(nil)
            }
        )

        let host = NSHostingView(rootView: view)
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 580, height: 520),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.center()
            window.title = "DictateMD Settings"
            // Keep one reusable settings window instance so menu actions can always re-open it.
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }

        settingsWindow?.contentView = host
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func copyToClipboard(value: String, label: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(value, forType: .string) else {
            stateController.transitionToError("Failed to copy last \(label) to clipboard.")
            return
        }
    }

    private func openPrivacySystemSettingsForCurrentError() {
        guard case let .error(context) = stateController.hudState else { return }

        let urlString: String
        switch context.kind {
        case .microphoneDenied:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        case .accessibilityDenied:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        default:
            return
        }

        guard let url = URL(string: urlString) else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    private func applySettings(_ updated: AppSettings) -> [String] {
        do {
            try settingsStore.save(updated)
            settings = updated
            outputSink.pasteMode = updated.pasteMode
            _ = refreshModelCatalog()
            try reloadTranscriptionEngine(using: settings)
            stateController.updateRunLoggingContext(makeRunLoggingContext(for: updated))
            hotkeyError = nil
            return TranscriptionEngineFactory.validateConfiguration(
                environment: runtimeEnvironment,
                dotenvPath: settingsStore.dotEnvPath,
                runtimeOverrides: makeRuntimeSTTOverrides(for: updated)
            )
        } catch {
            let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalized = message.isEmpty ? "Failed to apply settings." : message
            stateController.transitionToError(normalized)
            hotkeyError = normalized
            return [normalized]
        }
    }

    private func testConfiguration(_ updated: AppSettings) -> [String] {
        TranscriptionEngineFactory.validateConfiguration(
            environment: runtimeEnvironment,
            dotenvPath: settingsStore.dotEnvPath,
            runtimeOverrides: makeRuntimeSTTOverrides(for: updated)
        )
    }

    private func makeRunLoggingContext(for settings: AppSettings) -> RunLoggingContext {
        let selectedModelID = settings.selectedModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = selectedModelID.isEmpty ? nil : selectedModelID
        let cacheHit = (try? modelManager.localModelPath(for: selected ?? "")) != nil
        return RunLoggingContext(
            enabled: settings.artifactLoggingEnabled,
            configSnapshot: settings.runLoggingConfigSnapshot,
            pipelineMode: settings.pipelineMode,
            selectedModelID: selected,
            downloadDurationMs: selected.flatMap { modelManager.lastDownloadDurationMs(for: $0) },
            cacheHit: cacheHit,
            modelUnloadDelaySeconds: settings.modelUnloadTimeout.delaySeconds
        )
    }

    private func refreshModelCatalog() -> [ModelCatalogEntry] {
        do {
            let items = try modelManager.listModels()
            modelCatalog = items
            showOnboarding = !items.contains(where: { $0.isDownloaded })
            return items
        } catch {
            modelCatalog = []
            showOnboarding = true
            return []
        }
    }

    private func downloadRecommendedModel() async -> String {
        do {
            let recommended = try modelManager.recommendedModelID()
            return await downloadModel(recommended)
        } catch {
            return error.localizedDescription
        }
    }

    private func downloadModel(_ modelID: String) async -> String {
        do {
            try await modelManager.downloadModel(id: modelID) { [weak self] progress in
                Task { @MainActor in
                    self?.modelDownloadProgress = progress
                }
            }

            try? modelManager.setCurrentModel(id: modelID)
            settings.selectedModelID = modelID
            if settings.sttEngineDefault == .defaultEngine {
                settings.sttEngineDefault = .sherpaOnnxParakeet
            }
            try settingsStore.save(settings)
            _ = refreshModelCatalog()
            try reloadTranscriptionEngine(using: settings)
            stateController.updateRunLoggingContext(makeRunLoggingContext(for: settings))
            modelDownloadProgress = nil
            return "Model downloaded and selected: \(modelID)"
        } catch {
            return error.localizedDescription
        }
    }

    private func deleteModel(_ modelID: String) -> String {
        do {
            try modelManager.deleteModel(id: modelID)
            if settings.selectedModelID == modelID {
                settings.selectedModelID = ""
                try settingsStore.save(settings)
                try reloadTranscriptionEngine(using: settings)
            }
            _ = refreshModelCatalog()
            return "Model deleted: \(modelID)"
        } catch {
            return error.localizedDescription
        }
    }

    private func selectModel(_ modelID: String) -> String {
        do {
            try modelManager.setCurrentModel(id: modelID)
            settings.selectedModelID = modelID
            try settingsStore.save(settings)
            try reloadTranscriptionEngine(using: settings)
            stateController.updateRunLoggingContext(makeRunLoggingContext(for: settings))
            return "Selected model: \(modelID)"
        } catch {
            return error.localizedDescription
        }
    }

    private func cancelModelDownload(_ modelID: String) {
        modelManager.cancelDownload(id: modelID)
    }

    private func currentDownloadProgress() -> ModelDownloadProgress? {
        modelDownloadProgress
    }

    private func makeRuntimeSTTOverrides(for settings: AppSettings) -> [String: String] {
        let selectedModelID = settings.selectedModelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = selectedModelID.isEmpty ? nil : selectedModelID
        let resolvedSherpaPath = settings.sherpaOnnxModelPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (selected.flatMap { try? modelManager.localModelPath(for: $0) } ?? nil)
            : settings.sherpaOnnxModelPath
        return settings.runtimeSTTOverrides(resolvedSherpaModelPath: resolvedSherpaPath)
    }

    private func reloadTranscriptionEngine(using settings: AppSettings) throws {
        transcriptionEngine = try TranscriptionEngineFactory.make(
            environment: runtimeEnvironment,
            dotenvPath: settingsStore.dotEnvPath,
            runtimeOverrides: makeRuntimeSTTOverrides(for: settings)
        )
        stateController.updateTranscriptionEngine(transcriptionEngine)
    }
}

private struct FailingTranscriptionEngine: TranscriptionEngine {
    let details: String

    func transcribe(audioURL: URL) async throws -> String {
        throw TranscriptionError.runtimeFailure(exitCode: -1, details: details)
    }
}

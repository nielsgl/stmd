import AppKit
import AVFoundation
import Combine
import SwiftUI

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

    private let hotkeyManager: HotkeyManaging
    private let hudController: HUDPanelController
    private let audioRecorder: AudioRecording
    private var transcriptionEngine: TranscriptionEngine
    private let formatterEngine: FormatterEngine
    private let outputSink: SystemOutputSink
    private let settingsStore: AppSettingsStore
    private var settingsWindow: NSWindow?
    private var settings: AppSettings
    private var audioPlayer: AVAudioPlayer?
    private var cancellables = Set<AnyCancellable>()
    private var didStart = false

    init() {
        settingsStore = AppSettingsStore()
        settings = settingsStore.load()
        audioRecorder = AVAudioEngineRecorder()
        outputSink = SystemOutputSink(pasteMode: settings.pasteMode)

        do {
            transcriptionEngine = try TranscriptionEngineFactory.make(dotenvPath: settingsStore.dotEnvPath)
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
            outputSink: outputSink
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

        do {
            try hotkeyManager.start()
            hotkeyError = nil
        } catch {
            let message = error.localizedDescription
            hotkeyError = message
            stateController.transitionToError(message)
        }
    }

    var canPlayLastRecording: Bool {
        stateController.lastRecordingURL != nil
    }

    var activeTranscriptionEngineName: String {
        String(describing: type(of: transcriptionEngine))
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
            onSave: { [weak self] updated in
                self?.applySettings(updated) ?? "Settings coordinator is unavailable."
            },
            onClose: { [weak self] in
                self?.settingsWindow?.close()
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

    private func applySettings(_ updated: AppSettings) -> String? {
        do {
            try settingsStore.save(updated)
            settings = updated
            outputSink.pasteMode = updated.pasteMode
            transcriptionEngine = try TranscriptionEngineFactory.make(dotenvPath: settingsStore.dotEnvPath)
            stateController.updateTranscriptionEngine(transcriptionEngine)
            hotkeyError = nil
            return nil
        } catch {
            let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalized = message.isEmpty ? "Failed to apply settings." : message
            stateController.transitionToError(normalized)
            hotkeyError = normalized
            return normalized
        }
    }
}

private struct FailingTranscriptionEngine: TranscriptionEngine {
    let details: String

    func transcribe(audioURL: URL) async throws -> String {
        throw TranscriptionError.runtimeFailure(exitCode: -1, details: details)
    }
}

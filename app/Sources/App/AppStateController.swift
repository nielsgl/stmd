import AVFoundation
import Combine
import Foundation

@MainActor
final class AppStateController: ObservableObject {
    @Published private(set) var hudState: HUDState = .idle
    @Published private(set) var lastRecordingURL: URL?
    @Published private(set) var lastTranscript: String?
    @Published private(set) var lastMarkdown: String?

    private var stageTask: Task<Void, Never>?
    private var doneResetTask: Task<Void, Never>?
    private var errorTimeoutTask: Task<Void, Never>?
    private var transcribingStateTask: Task<Void, Never>?
    private let audioRecorder: AudioRecording
    private var transcriptionEngine: TranscriptionEngine
    private let formatterEngine: FormatterEngine
    private let outputSink: OutputSink
    private var isAwaitingMicrophonePermission = false

    init(
        audioRecorder: AudioRecording,
        transcriptionEngine: TranscriptionEngine,
        formatterEngine: FormatterEngine,
        outputSink: OutputSink
    ) {
        self.audioRecorder = audioRecorder
        self.transcriptionEngine = transcriptionEngine
        self.formatterEngine = formatterEngine
        self.outputSink = outputSink

        audioRecorder.onLevelUpdate = { [weak self] level in
            Task { @MainActor [weak self] in
                guard let self, case .recording = self.hudState else { return }
                self.transition(to: .recording(level: level))
            }
        }
    }

    func handleToggle() {
        switch hudState {
        case .idle:
            startRecording()
        case .recording:
            stopRecordingAndContinue()
        default:
            // Ignore toggle while pipeline is progressing in placeholder mode.
            break
        }
    }

    func transitionToError(_ message: String, kind: HUDErrorKind = .generic) {
        cancelAllTasks()
        transition(
            to: .error(
                HUDErrorContext(
                    kind: kind,
                    message: message,
                    recoverable: true,
                    timestamp: Date()
                )
            )
        )
        errorTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled else { return }
            self?.dismissError()
        }
    }

    func dismissError() {
        errorTimeoutTask?.cancel()
        errorTimeoutTask = nil
        transition(to: .idle)
    }

    func updateTranscriptionEngine(_ engine: TranscriptionEngine) {
        transcriptionEngine = engine
    }

    private func startRecording() {
        guard !isAwaitingMicrophonePermission else {
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startRecorderSession()
        case .notDetermined:
            requestMicrophonePermissionAndStart()
        case .denied, .restricted:
            transitionToError(AudioRecorderError.microphoneDenied.localizedDescription, kind: .microphoneDenied)
        @unknown default:
            transitionToError(AudioRecorderError.microphoneDenied.localizedDescription, kind: .microphoneDenied)
        }
    }

    private func stopRecordingAndContinue() {
        do {
            let recordingURL = try audioRecorder.stop()
            lastRecordingURL = recordingURL
            runPipeline(recordingURL: recordingURL)
        } catch let recorderError as AudioRecorderError {
            handleRecorderError(recorderError)
        } catch {
            transitionToError(error.localizedDescription)
        }
    }

    private func handleRecorderError(_ error: AudioRecorderError) {
        switch error {
        case .microphoneDenied, .microphonePermissionUndetermined:
            transitionToError(error.localizedDescription, kind: .microphoneDenied)
        default:
            transitionToError(error.localizedDescription)
        }
    }

    private func startRecorderSession() {
        do {
            try audioRecorder.start()
            transition(to: .recording(level: 0))
        } catch let recorderError as AudioRecorderError {
            handleRecorderError(recorderError)
        } catch {
            transitionToError(error.localizedDescription)
        }
    }

    private func requestMicrophonePermissionAndStart() {
        isAwaitingMicrophonePermission = true

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isAwaitingMicrophonePermission = false }

            let granted = await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { allowed in
                    continuation.resume(returning: allowed)
                }
            }

            guard !Task.isCancelled else { return }

            if granted {
                self.startRecorderSession()
            } else {
                self.transitionToError(
                    AudioRecorderError.microphoneDenied.localizedDescription,
                    kind: .microphoneDenied
                )
            }
        }
    }

    private func runPipeline(recordingURL: URL) {
        cancelPipelineTasks()
        let shouldShowModelPreparationState = (transcriptionEngine as? TranscriptionEngineStatusHinting)?
            .shouldShowModelPreparationState ?? false

        transition(to: shouldShowModelPreparationState ? .preparingModel : .transcribing)

        if shouldShowModelPreparationState {
            transcribingStateTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                guard let self, self.hudState == .preparingModel else { return }
                self.transition(to: .transcribing)
            }
        }

        stageTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let transcript: String
            let markdownToDeliver: String

            do {
                transcript = try await transcriptionEngine.transcribe(audioURL: recordingURL)
                guard !Task.isCancelled else { return }
                self.lastTranscript = transcript
            } catch let transcriptionError as TranscriptionError {
                guard !Task.isCancelled else { return }
                self.handleTranscriptionError(transcriptionError)
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.transitionToError(error.localizedDescription, kind: .transcriptionRuntimeFailure)
                return
            }

            self.transition(to: .formatting)

            do {
                let formatterOutput = try await self.formatterEngine.format(transcript: transcript)
                guard !Task.isCancelled else { return }
                markdownToDeliver = formatterOutput.markdown
                self.lastMarkdown = markdownToDeliver
                self.lastTranscript = formatterOutput.debugTranscript
                self.transition(to: .delivering)
            } catch {
                guard !Task.isCancelled else { return }
                self.transition(to: .deliveringFallback)
                markdownToDeliver = self.fallbackMarkdown(from: transcript)
                self.lastMarkdown = markdownToDeliver
                await self.sleepThenTransition(to: .delivering, delay: 450_000_000)
            }

            let deliveryResult = await self.outputSink.deliver(markdown: markdownToDeliver)
            guard !Task.isCancelled else { return }

            if !deliveryResult.clipboardWritten {
                self.transitionToError(deliveryResult.errorMessage ?? "Failed to deliver markdown to clipboard.")
                return
            }

            let doneInfo: String?
            if !deliveryResult.accessibilityTrusted {
                doneInfo = "Clipboard ready. Auto-paste requires Accessibility permission."
            } else if !deliveryResult.pasteAttempted {
                doneInfo = "Clipboard ready (paste mode: clipboard only)."
            } else if deliveryResult.pasteAttempted && !deliveryResult.pasteSucceeded {
                doneInfo = "Clipboard ready. Auto-paste attempt was not completed in the target app."
            } else {
                doneInfo = nil
            }

            await self.sleepThenTransition(to: .done(info: doneInfo), delay: 600_000_000)

            self.scheduleDoneReset()
        }
    }

    private func fallbackMarkdown(from transcript: String) -> String {
        let normalized = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let content = normalized.isEmpty ? transcript : normalized
        return """
        ```text
        \(content)
        ```
        """
    }

    private func handleTranscriptionError(_ error: TranscriptionError) {
        switch error {
        case .cliMissing:
            transitionToError(error.localizedDescription, kind: .transcriptionCLIMissing)
        case .modelMissing:
            transitionToError(error.localizedDescription, kind: .transcriptionModelMissing)
        case .timeout:
            transitionToError(error.localizedDescription, kind: .transcriptionTimeout)
        case .malformedOutput:
            transitionToError(error.localizedDescription, kind: .transcriptionMalformedOutput)
        case .runtimeFailure:
            transitionToError(error.localizedDescription, kind: .transcriptionRuntimeFailure)
        }
    }

    private func scheduleDoneReset() {
        doneResetTask?.cancel()
        doneResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.transition(to: .idle)
        }
    }

    private func sleepThenTransition(to nextState: HUDState, delay: UInt64) async {
        try? await Task.sleep(nanoseconds: delay)
        guard !Task.isCancelled else { return }
        transition(to: nextState)
    }

    private func transition(to state: HUDState) {
        hudState = state
    }

    private func cancelPipelineTasks() {
        stageTask?.cancel()
        stageTask = nil
        transcribingStateTask?.cancel()
        transcribingStateTask = nil
        doneResetTask?.cancel()
        doneResetTask = nil
    }

    private func cancelAllTasks() {
        cancelPipelineTasks()
        errorTimeoutTask?.cancel()
        errorTimeoutTask = nil
    }
}

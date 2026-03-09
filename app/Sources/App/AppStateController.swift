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
    private var modelUnloadTask: Task<Void, Never>?
    private let audioRecorder: AudioRecording
    private var transcriptionEngine: TranscriptionEngine
    private let formatterEngine: FormatterEngine
    private let outputSink: OutputSink
    private let runArtifactWriter: RunArtifactWriter
    private var runLoggingContext: RunLoggingContext
    private var isAwaitingMicrophonePermission = false
    private var recordingStartedAt: Date?
    private var recordingDurationMs: Int?
    private var modelPreparationDisplayMs: Int = 0

    init(
        audioRecorder: AudioRecording,
        transcriptionEngine: TranscriptionEngine,
        formatterEngine: FormatterEngine,
        outputSink: OutputSink,
        runArtifactWriter: RunArtifactWriter = RunArtifactWriter(),
        runLoggingContext: RunLoggingContext = RunLoggingContext(
            enabled: true,
            configSnapshot: [:],
            pipelineMode: .default,
            selectedModelID: nil,
            downloadDurationMs: nil,
            cacheHit: nil,
            modelUnloadDelaySeconds: nil
        )
    ) {
        self.audioRecorder = audioRecorder
        self.transcriptionEngine = transcriptionEngine
        self.formatterEngine = formatterEngine
        self.outputSink = outputSink
        self.runArtifactWriter = runArtifactWriter
        self.runLoggingContext = runLoggingContext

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
        modelUnloadTask?.cancel()
        modelUnloadTask = nil
        transcriptionEngine = engine
    }

    func updateRunLoggingContext(_ context: RunLoggingContext) {
        runLoggingContext = context
        if context.modelUnloadDelaySeconds == nil {
            modelUnloadTask?.cancel()
            modelUnloadTask = nil
        }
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
            if let recordingStartedAt {
                recordingDurationMs = Int(Date().timeIntervalSince(recordingStartedAt) * 1000)
            }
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
        modelUnloadTask?.cancel()
        modelUnloadTask = nil
        do {
            try audioRecorder.start()
            recordingStartedAt = Date()
            recordingDurationMs = nil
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
        let runID = UUID().uuidString
        let runStartedAt = Date()
        let shouldShowModelPreparationState = (transcriptionEngine as? TranscriptionEngineStatusHinting)?
            .shouldShowModelPreparationState ?? false

        modelPreparationDisplayMs = 0
        transition(to: shouldShowModelPreparationState ? .preparingModel : .transcribing)

        let modelPreparationStartedAt = Date()
        if shouldShowModelPreparationState {
            transcribingStateTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                guard let self, self.hudState == .preparingModel else { return }
                self.modelPreparationDisplayMs = Int(Date().timeIntervalSince(modelPreparationStartedAt) * 1000)
                self.transition(to: .transcribing)
            }
        }

        stageTask = Task { @MainActor [weak self] in
            guard let self else { return }

            let isoFormatter = ISO8601DateFormatter()
            var transcriptArtifact: [String: Any] = [
                "run_id": runID,
                "recording_file": recordingURL.lastPathComponent,
                "recording_path": recordingURL.path,
                "timestamp": isoFormatter.string(from: runStartedAt),
                "config_snapshot": runLoggingContext.configSnapshot,
                "pipeline_mode": runLoggingContext.pipelineMode.rawValue,
                "selected_model_id": runLoggingContext.selectedModelID ?? "",
            ]
            var formatterArtifact: [String: Any] = [
                "run_id": runID,
                "recording_file": recordingURL.lastPathComponent,
                "timestamp": isoFormatter.string(from: runStartedAt),
                "config_snapshot": runLoggingContext.configSnapshot,
                "pipeline_mode": runLoggingContext.pipelineMode.rawValue,
            ]
            var metrics: [String: Any] = [
                "run_id": runID,
                "recording_file": recordingURL.lastPathComponent,
                "recording_duration_ms": recordingDurationMs ?? -1,
                "download_duration_ms": runLoggingContext.downloadDurationMs ?? -1,
                "model_unload_delay_seconds": runLoggingContext.modelUnloadDelaySeconds ?? -1,
                "model_prepare_duration_ms": 0,
                "transcription_duration_ms": -1,
                "formatting_duration_ms": -1,
                "delivery_duration_ms": -1,
                "stop_to_done_duration_ms": -1,
                "cache_hit": runLoggingContext.cacheHit ?? false,
                "selected_model_id": runLoggingContext.selectedModelID ?? "",
                "pipeline_mode": runLoggingContext.pipelineMode.rawValue,
                "timestamp": isoFormatter.string(from: runStartedAt),
            ]

            let transcript: String
            let markdownToDeliver: String

            do {
                transcript = try await transcriptionEngine.transcribe(audioURL: recordingURL)
                guard !Task.isCancelled else { return }
                self.lastTranscript = transcript

                if let diagnostics = (transcriptionEngine as? TranscriptionDiagnosticsProviding)?.lastDiagnostics {
                    metrics["transcription_duration_ms"] = diagnostics.durationMs
                    transcriptArtifact["engine"] = diagnostics.engineIdentifier
                    transcriptArtifact["executable_path"] = diagnostics.executablePath ?? ""
                    transcriptArtifact["arguments"] = diagnostics.arguments
                    transcriptArtifact["stdout"] = diagnostics.rawStdout
                    transcriptArtifact["stderr"] = diagnostics.rawStderr
                    transcriptArtifact["duration_ms"] = diagnostics.durationMs
                    transcriptArtifact["transcript_preview"] = diagnostics.transcriptPreview
                }

                transcriptArtifact["transcript"] = transcript
            } catch let transcriptionError as TranscriptionError {
                guard !Task.isCancelled else { return }
                if let diagnostics = (transcriptionEngine as? TranscriptionDiagnosticsProviding)?.lastDiagnostics {
                    metrics["transcription_duration_ms"] = diagnostics.durationMs
                    transcriptArtifact["engine"] = diagnostics.engineIdentifier
                    transcriptArtifact["executable_path"] = diagnostics.executablePath ?? ""
                    transcriptArtifact["arguments"] = diagnostics.arguments
                    transcriptArtifact["stdout"] = diagnostics.rawStdout
                    transcriptArtifact["stderr"] = diagnostics.rawStderr
                    transcriptArtifact["duration_ms"] = diagnostics.durationMs
                    transcriptArtifact["transcript_preview"] = diagnostics.transcriptPreview
                }
                transcriptArtifact["error"] = transcriptionError.localizedDescription
                metrics["status"] = "transcription_error"
                metrics["completed_at"] = isoFormatter.string(from: Date())
                metrics["model_prepare_duration_ms"] = modelPreparationDisplayMs
                self.writeArtifactsIfEnabled(
                    recordingURL: recordingURL,
                    transcriptArtifact: transcriptArtifact,
                    formatterArtifact: formatterArtifact,
                    metrics: metrics
                )
                self.handleTranscriptionError(transcriptionError)
                return
            } catch {
                guard !Task.isCancelled else { return }
                if let diagnostics = (transcriptionEngine as? TranscriptionDiagnosticsProviding)?.lastDiagnostics {
                    metrics["transcription_duration_ms"] = diagnostics.durationMs
                    transcriptArtifact["engine"] = diagnostics.engineIdentifier
                    transcriptArtifact["executable_path"] = diagnostics.executablePath ?? ""
                    transcriptArtifact["arguments"] = diagnostics.arguments
                    transcriptArtifact["stdout"] = diagnostics.rawStdout
                    transcriptArtifact["stderr"] = diagnostics.rawStderr
                    transcriptArtifact["duration_ms"] = diagnostics.durationMs
                    transcriptArtifact["transcript_preview"] = diagnostics.transcriptPreview
                }
                transcriptArtifact["error"] = error.localizedDescription
                metrics["status"] = "transcription_error"
                metrics["completed_at"] = isoFormatter.string(from: Date())
                metrics["model_prepare_duration_ms"] = modelPreparationDisplayMs
                self.writeArtifactsIfEnabled(
                    recordingURL: recordingURL,
                    transcriptArtifact: transcriptArtifact,
                    formatterArtifact: formatterArtifact,
                    metrics: metrics
                )
                self.transitionToError(error.localizedDescription, kind: .transcriptionRuntimeFailure)
                return
            }

            metrics["model_prepare_duration_ms"] = modelPreparationDisplayMs
            formatterArtifact["transcript"] = transcript

            if runLoggingContext.pipelineMode == .transcribeOnly {
                markdownToDeliver = transcript
                self.lastMarkdown = markdownToDeliver
                self.lastTranscript = transcript
                formatterArtifact["skipped"] = true
                formatterArtifact["reason"] = "pipeline_mode_transcribe_only"
                metrics["formatting_duration_ms"] = 0
                self.transition(to: .delivering)
            } else {
                self.transition(to: .formatting)
                do {
                    let formatterOutput = try await self.formatterEngine.format(transcript: transcript)
                    guard !Task.isCancelled else { return }
                    markdownToDeliver = formatterOutput.markdown
                    self.lastMarkdown = markdownToDeliver
                    self.lastTranscript = formatterOutput.debugTranscript
                    self.transition(to: .delivering)

                    formatterArtifact["markdown"] = formatterOutput.markdown
                    formatterArtifact["debug_transcript"] = formatterOutput.debugTranscript

                    if let diagnostics = (self.formatterEngine as? FormatterDiagnosticsProviding)?.lastDiagnostics {
                        metrics["formatting_duration_ms"] = diagnostics.durationMs
                        formatterArtifact["executable_path"] = diagnostics.executablePath ?? ""
                        formatterArtifact["arguments"] = diagnostics.arguments
                        formatterArtifact["stdout"] = diagnostics.rawStdout
                        formatterArtifact["stderr"] = diagnostics.rawStderr
                        formatterArtifact["duration_ms"] = diagnostics.durationMs
                        formatterArtifact["meta"] = diagnostics.meta
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    self.transition(to: .deliveringFallback)
                    markdownToDeliver = self.fallbackMarkdown(from: transcript)
                    self.lastMarkdown = markdownToDeliver
                    formatterArtifact["markdown"] = markdownToDeliver
                    formatterArtifact["error"] = error.localizedDescription
                    formatterArtifact["fallback"] = true

                    if let diagnostics = (self.formatterEngine as? FormatterDiagnosticsProviding)?.lastDiagnostics {
                        metrics["formatting_duration_ms"] = diagnostics.durationMs
                        formatterArtifact["executable_path"] = diagnostics.executablePath ?? ""
                        formatterArtifact["arguments"] = diagnostics.arguments
                        formatterArtifact["stdout"] = diagnostics.rawStdout
                        formatterArtifact["stderr"] = diagnostics.rawStderr
                        formatterArtifact["meta"] = diagnostics.meta
                    }

                    await self.sleepThenTransition(to: .delivering, delay: 450_000_000)
                }
            }

            let deliveryStartedAt = Date()
            let deliveryResult = await self.outputSink.deliver(markdown: markdownToDeliver)
            guard !Task.isCancelled else { return }
            metrics["delivery_duration_ms"] = Int(Date().timeIntervalSince(deliveryStartedAt) * 1000)

            if !deliveryResult.clipboardWritten {
                metrics["status"] = "delivery_error"
                metrics["completed_at"] = isoFormatter.string(from: Date())
                self.writeArtifactsIfEnabled(
                    recordingURL: recordingURL,
                    transcriptArtifact: transcriptArtifact,
                    formatterArtifact: formatterArtifact,
                    metrics: metrics
                )
                self.transitionToError(deliveryResult.errorMessage ?? "Failed to deliver markdown to clipboard.")
                return
            }

            let doneInfo: String?
            if !deliveryResult.pasteAttempted {
                doneInfo = "Clipboard ready (paste mode: clipboard only)."
            } else if !deliveryResult.accessibilityTrusted {
                doneInfo = "Clipboard ready. Auto-paste requires Accessibility permission."
            } else if deliveryResult.pasteAttempted && !deliveryResult.pasteSucceeded {
                doneInfo = "Clipboard ready. Auto-paste attempt was not completed in the target app."
            } else {
                doneInfo = nil
            }

            await self.sleepThenTransition(to: .done(info: doneInfo), delay: 600_000_000)

            let completedAt = Date()
            metrics["status"] = "ok"
            metrics["stop_to_done_duration_ms"] = Int(completedAt.timeIntervalSince(runStartedAt) * 1000)
            metrics["completed_at"] = isoFormatter.string(from: completedAt)
            metrics["delivery"] = [
                "clipboard_written": deliveryResult.clipboardWritten,
                "accessibility_trusted": deliveryResult.accessibilityTrusted,
                "paste_attempted": deliveryResult.pasteAttempted,
                "paste_succeeded": deliveryResult.pasteSucceeded,
                "error_message": deliveryResult.errorMessage ?? "",
            ]

            self.writeArtifactsIfEnabled(
                recordingURL: recordingURL,
                transcriptArtifact: transcriptArtifact,
                formatterArtifact: formatterArtifact,
                metrics: metrics
            )

            self.scheduleModelUnloadIfConfigured()
            self.scheduleDoneReset()
        }
    }

    private func scheduleModelUnloadIfConfigured() {
        modelUnloadTask?.cancel()
        guard let delaySeconds = runLoggingContext.modelUnloadDelaySeconds else {
            return
        }

        modelUnloadTask = Task { @MainActor [weak self] in
            guard let self else { return }

            if delaySeconds > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delaySeconds) * 1_000_000_000)
                guard !Task.isCancelled else { return }
            }

            if let unloadable = self.transcriptionEngine as? TranscriptionModelUnloadControlling {
                await unloadable.unloadModel()
            }
            self.modelUnloadTask = nil
        }
    }

    private func writeArtifactsIfEnabled(
        recordingURL: URL,
        transcriptArtifact: [String: Any],
        formatterArtifact: [String: Any],
        metrics: [String: Any]
    ) {
        guard runLoggingContext.enabled else {
            return
        }

        runArtifactWriter.writeArtifacts(
            recordingURL: recordingURL,
            transcriptPayload: transcriptArtifact,
            formatterPayload: formatterArtifact,
            metricsPayload: metrics
        )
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
        modelUnloadTask?.cancel()
        modelUnloadTask = nil
    }
}

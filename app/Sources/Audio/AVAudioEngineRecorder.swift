import AVFoundation
import Foundation
import OSLog

final class AVAudioEngineRecorder: AudioRecording {
    var onLevelUpdate: ((Float) -> Void)?
    private(set) var lastRecordingURL: URL?

    private let logger = Logger(subsystem: "com.niels.stmd.DictateMD", category: "AudioRecorder")
    private let lock = NSLock()
    private var recorder: AVAudioRecorder?
    private var meterTimer: DispatchSourceTimer?
    private var recordingURL: URL?
    private var isRecording = false

    func start() throws {
        try ensureMicrophonePermission()

        lock.lock()
        if isRecording {
            lock.unlock()
            throw AudioRecorderError.alreadyRecording
        }
        lock.unlock()

        let outputURL = makeOutputURL()
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let recorder: AVAudioRecorder

        do {
            recorder = try AVAudioRecorder(url: outputURL, settings: settings)
        } catch {
            throw AudioRecorderError.fileCreationFailed
        }

        recorder.isMeteringEnabled = true
        recorder.prepareToRecord()
        guard recorder.record() else {
            throw AudioRecorderError.fileCreationFailed
        }

        lock.lock()
        self.recorder = recorder
        self.recordingURL = outputURL
        self.isRecording = true
        lock.unlock()

        startMetering()

        DispatchQueue.main.async { [weak self] in
            self?.onLevelUpdate?(0)
        }
    }

    func stop() throws -> URL {
        lock.lock()
        let currentlyRecording = isRecording
        lock.unlock()

        guard currentlyRecording else {
            throw AudioRecorderError.notRecording
        }

        let finalURL: URL?
        lock.lock()
        recorder?.stop()
        recorder = nil
        meterTimer?.cancel()
        meterTimer = nil
        finalURL = recordingURL
        lastRecordingURL = recordingURL
        recordingURL = nil
        isRecording = false
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            self?.onLevelUpdate?(0)
        }

        guard let finalURL else {
            throw AudioRecorderError.fileCreationFailed
        }

        return finalURL
    }

    private func startMetering() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now(), repeating: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            self?.emitLevelFromRecorder()
        }

        lock.lock()
        meterTimer?.cancel()
        meterTimer = timer
        lock.unlock()

        timer.resume()
    }

    private func emitLevelFromRecorder() {
        lock.lock()
        guard isRecording, let recorder else {
            lock.unlock()
            return
        }
        lock.unlock()

        recorder.updateMeters()
        let averagePower = recorder.averagePower(forChannel: 0)
        let normalized = normalizeMeterPower(averagePower)

        DispatchQueue.main.async { [weak self] in
            self?.onLevelUpdate?(normalized)
        }
    }

    private func normalizeMeterPower(_ decibels: Float) -> Float {
        // AVAudioRecorder meter range is typically [-160, 0]. Clamp to a practical speech range
        // so normal speaking produces visible HUD activity.
        let minDb: Float = -55
        let clampedDb = max(minDb, min(0, decibels))
        let linear = (clampedDb - minDb) / abs(minDb)
        return min(1.0, max(0.0, linear))
    }

    private func ensureMicrophonePermission() throws {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return
        case .denied, .restricted:
            throw AudioRecorderError.microphoneDenied
        case .notDetermined:
            throw AudioRecorderError.microphonePermissionUndetermined
        @unknown default:
            throw AudioRecorderError.microphoneDenied
        }
    }

    private func makeOutputURL() -> URL {
        let timestamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let filename = "dictatemd-recording-\(timestamp).wav"
        let baseDirectory = resolveBaseRecordingDirectory()

        do {
            try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            let fullURL = baseDirectory.appendingPathComponent(filename)
            logger.debug("Recorder output path: \(fullURL.path, privacy: .public)")
            return fullURL
        } catch {
            let fallbackURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            logger.error("Failed to create recording directory; falling back to tmp. Error: \(error.localizedDescription, privacy: .public)")
            logger.debug("Recorder output path: \(fallbackURL.path, privacy: .public)")
            return fallbackURL
        }
    }

    private func resolveBaseRecordingDirectory() -> URL {
        let environment = ProcessInfo.processInfo.environment

        if let explicitPath = environment["STMD_RECORDINGS_DIR"], !explicitPath.isEmpty {
            return URL(fileURLWithPath: explicitPath, isDirectory: true)
        }

        if let sourceRoot = environment["SOURCE_ROOT"], !sourceRoot.isEmpty {
            return URL(fileURLWithPath: sourceRoot, isDirectory: true).deletingLastPathComponent().appendingPathComponent("recordings", isDirectory: true)
        }

        if let projectDir = environment["PROJECT_DIR"], !projectDir.isEmpty {
            // PROJECT_DIR points to <repo>/app in Xcode-run sessions.
            return URL(fileURLWithPath: projectDir, isDirectory: true).deletingLastPathComponent().appendingPathComponent("recordings", isDirectory: true)
        }

        let candidateCWD = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let candidateRecordingDir = candidateCWD.appendingPathComponent("recordings", isDirectory: true)

        if candidateCWD.path != "/" {
            let docsPath = candidateCWD.appendingPathComponent("docs", isDirectory: true).path
            let appPath = candidateCWD.appendingPathComponent("app", isDirectory: true).path

            if FileManager.default.fileExists(atPath: docsPath), FileManager.default.fileExists(atPath: appPath) {
                return candidateRecordingDir
            }
        }

        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("DictateMD", isDirectory: true)
            .appendingPathComponent("recordings", isDirectory: true)
    }
}

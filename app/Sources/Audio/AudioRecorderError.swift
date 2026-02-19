import Foundation

enum AudioRecorderError: Error, LocalizedError {
    case alreadyRecording
    case notRecording
    case microphoneDenied
    case microphonePermissionUndetermined
    case inputNodeUnavailable
    case fileCreationFailed
    case converterCreationFailed

    var errorDescription: String? {
        switch self {
        case .alreadyRecording:
            return "Recording is already in progress."
        case .notRecording:
            return "No active recording session."
        case .microphoneDenied:
            return "Microphone access is denied. Enable it in System Settings > Privacy & Security > Microphone."
        case .microphonePermissionUndetermined:
            return "Microphone permission has not been requested yet."
        case .inputNodeUnavailable:
            return "No microphone input device is available."
        case .fileCreationFailed:
            return "Unable to create WAV output file."
        case .converterCreationFailed:
            return "Unable to configure audio format conversion to 16kHz mono PCM16 WAV."
        }
    }
}

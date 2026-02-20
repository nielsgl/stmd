import Foundation

enum HUDState: Equatable {
    case idle
    case recording(level: Float)
    case preparingModel
    case transcribing
    case formatting
    case delivering
    case deliveringFallback
    case done
    case error(HUDErrorContext)

    var title: String {
        switch self {
        case .idle:
            return "Idle"
        case .recording:
            return "Recording"
        case .preparingModel:
            return "Preparing Model"
        case .transcribing:
            return "Transcribing"
        case .formatting:
            return "Formatting"
        case .delivering:
            return "Delivering"
        case .deliveringFallback:
            return "Delivering Fallback"
        case .done:
            return "Done"
        case let .error(context):
            let prefix = context.recoverable ? "Recoverable Error" : "Error"
            return "\(prefix): \(context.kind.displayCode)"
        }
    }

    var subtitle: String {
        switch self {
        case .idle:
            return "Press Option+Space to start"
        case let .recording(level):
            return "Press Option+Space to stop (\(Int(level * 100))%)"
        case .preparingModel:
            return "Checking model cache and downloading if needed"
        case .transcribing:
            return "Running speech recognition"
        case .formatting:
            return "Running DSPy formatter subprocess"
        case .delivering:
            return "Placeholder state for WI-005"
        case .deliveringFallback:
            return "Preparing transcript fallback"
        case .done:
            return "Workflow complete"
        case let .error(context):
            return context.message
        }
    }
}

struct HUDErrorContext: Equatable {
    let kind: HUDErrorKind
    let message: String
    let recoverable: Bool
    let timestamp: Date
}

enum HUDErrorKind: Equatable {
    case generic
    case microphoneDenied
    case transcriptionCLIMissing
    case transcriptionModelMissing
    case transcriptionTimeout
    case transcriptionMalformedOutput
    case transcriptionRuntimeFailure

    var displayCode: String {
        switch self {
        case .generic:
            return "generic"
        case .microphoneDenied:
            return "microphone-denied"
        case .transcriptionCLIMissing:
            return "cli-missing"
        case .transcriptionModelMissing:
            return "model-missing"
        case .transcriptionTimeout:
            return "timeout"
        case .transcriptionMalformedOutput:
            return "malformed-output"
        case .transcriptionRuntimeFailure:
            return "runtime-failure"
        }
    }
}

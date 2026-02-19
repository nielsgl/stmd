import Foundation

enum HUDState: Equatable {
    case idle
    case recording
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
            return context.recoverable ? "Recoverable Error" : "Error"
        }
    }

    var subtitle: String {
        switch self {
        case .idle:
            return "Press Option+Space to start"
        case .recording:
            return "Press Option+Space to stop"
        case .transcribing:
            return "Placeholder state for WI-003"
        case .formatting:
            return "Placeholder state for WI-004"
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
    let message: String
    let recoverable: Bool
    let timestamp: Date
}

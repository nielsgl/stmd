import Foundation

enum TranscriptionError: Error {
    case cliMissing
    case modelMissing(expectedPath: String)
    case timeout(seconds: Int)
    case malformedOutput
    case runtimeFailure(exitCode: Int32, details: String)

    var code: String {
        switch self {
        case .cliMissing:
            return "cli-missing"
        case .modelMissing:
            return "model-missing"
        case .timeout:
            return "timeout"
        case .malformedOutput:
            return "malformed-output"
        case .runtimeFailure:
            return "runtime-failure"
        }
    }
}

extension TranscriptionError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .cliMissing:
            return "Transcription failed (cli-missing): configured transcription CLI was not found."
        case let .modelMissing(expectedPath):
            return "Transcription failed (model-missing): model file not found at \(expectedPath)."
        case let .timeout(seconds):
            return "Transcription failed (timeout): process exceeded \(seconds)s."
        case .malformedOutput:
            return "Transcription failed (malformed-output): CLI output was empty or invalid."
        case let .runtimeFailure(exitCode, details):
            return "Transcription failed (runtime-failure): exit \(exitCode). \(details)"
        }
    }
}

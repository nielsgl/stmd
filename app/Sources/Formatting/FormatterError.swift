import Foundation

enum FormatterError: Error, LocalizedError {
    case cliMissing
    case timeout(seconds: Int)
    case malformedOutput
    case runtimeFailure(exitCode: Int32, details: String)

    var errorDescription: String? {
        switch self {
        case .cliMissing:
            return "Formatting failed (cli-missing): formatter command could not be launched."
        case let .timeout(seconds):
            return "Formatting failed (timeout): formatter exceeded \(seconds)s."
        case .malformedOutput:
            return "Formatting failed (malformed-output): formatter returned invalid JSONL."
        case let .runtimeFailure(exitCode, details):
            return "Formatting failed (runtime-failure): exit code \(exitCode). \(details)"
        }
    }
}

import Foundation

protocol AudioRecording: AnyObject {
    var onLevelUpdate: ((Float) -> Void)? { get set }
    var lastRecordingURL: URL? { get }

    func start() throws
    func stop() throws -> URL
}

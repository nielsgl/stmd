import Combine
import Foundation

@MainActor
final class AppStateController: ObservableObject {
    @Published private(set) var hudState: HUDState = .idle

    private var stageTask: Task<Void, Never>?
    private var doneResetTask: Task<Void, Never>?
    private var errorTimeoutTask: Task<Void, Never>?
    private var useFallbackPathForNextRun = true

    func handleToggle() {
        switch hudState {
        case .idle:
            transition(to: .recording)
        case .recording:
            runPlaceholderPipeline()
        default:
            // Ignore toggle while pipeline is progressing in placeholder mode.
            break
        }
    }

    func transitionToError(_ message: String) {
        cancelAllTasks()
        transition(to: .error(HUDErrorContext(message: message, recoverable: true, timestamp: Date())))
        errorTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.dismissError()
        }
    }

    func dismissError() {
        errorTimeoutTask?.cancel()
        errorTimeoutTask = nil
        transition(to: .idle)
    }

    private func runPlaceholderPipeline() {
        cancelPipelineTasks()
        transition(to: .transcribing)
        let shouldVisitFallback = useFallbackPathForNextRun
        useFallbackPathForNextRun.toggle()

        stageTask = Task { @MainActor [weak self] in
            await self?.sleepThenTransition(to: .formatting, delay: 700_000_000)
            if shouldVisitFallback {
                await self?.sleepThenTransition(to: .deliveringFallback, delay: 500_000_000)
            }
            await self?.sleepThenTransition(to: .delivering, delay: 700_000_000)
            await self?.sleepThenTransition(to: .done, delay: 600_000_000)
            self?.scheduleDoneReset()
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
        doneResetTask?.cancel()
        doneResetTask = nil
    }

    private func cancelAllTasks() {
        cancelPipelineTasks()
        errorTimeoutTask?.cancel()
        errorTimeoutTask = nil
    }
}

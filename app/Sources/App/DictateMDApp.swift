import AppKit
import Combine
import SwiftUI

@main
struct DictateMDApp: App {
    @StateObject private var coordinator = AppCoordinator()

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra("DictateMD", systemImage: "mic.fill") {
            MenuCommandsView(coordinator: coordinator)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppCoordinator: ObservableObject {
    let stateController = AppStateController()

    @Published var hotkeyError: String?

    private let hotkeyManager: HotkeyManaging
    private let hudController: HUDPanelController
    private var cancellables = Set<AnyCancellable>()
    private var didStart = false

    init() {
        hotkeyManager = CarbonHotkeyManager()
        hudController = HUDPanelController()

        self.hotkeyManager.onToggleRequested = { [weak self] in
            Task { @MainActor [weak self] in
                self?.stateController.handleToggle()
            }
        }

        stateController.$hudState
            .sink { [weak self] state in
                self?.hudController.update(state: state) { [weak self] in
                    self?.stateController.dismissError()
                }
            }
            .store(in: &cancellables)

        // Start hotkey registration at launch, independent from menu presentation.
        start()
    }

    func start() {
        guard !didStart else { return }
        didStart = true

        do {
            try hotkeyManager.start()
            hotkeyError = nil
        } catch {
            let message = error.localizedDescription
            hotkeyError = message
            stateController.transitionToError(message)
        }
    }
}

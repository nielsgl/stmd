import AppKit
import SwiftUI

struct MenuCommandsView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        VStack(alignment: .leading) {
            Text("State: \(coordinator.stateController.hudState.title)")
            Text("Engine: \(coordinator.activeTranscriptionEngineName)")
            Text("Hotkey: Option+Space")
            Text("Paste mode: \(coordinator.pasteModeName)")
            if let hotkeyError = coordinator.hotkeyError {
                Text("Hotkey issue: \(hotkeyError)")
            }

            Divider()

            Button("Toggle Recording (Option+Space)") {
                coordinator.stateController.handleToggle()
            }

            Button("Simulate Error") {
                coordinator.stateController.transitionToError("Simulated WI-001 error")
            }

            Button("Reset To Idle") {
                coordinator.stateController.dismissError()
            }

            Divider()

            Button("Settings…") {
                coordinator.showSettingsWindow()
            }

            Divider()

            Button("Play Last Recording (Debug)") {
                coordinator.playLastRecordingForDebug()
            }
            .disabled(!coordinator.canPlayLastRecording)

            Divider()

            Button("Copy Last Markdown") {
                coordinator.copyLastMarkdown()
            }
            .disabled(!coordinator.canCopyLastMarkdown)

            Button("Copy Last Transcript") {
                coordinator.copyLastTranscript()
            }
            .disabled(!coordinator.canCopyLastTranscript)

            Divider()

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(8)
    }
}

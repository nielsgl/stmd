import AppKit
import SwiftUI

enum MenuTestID {
    static let root = "stmd.menu.root"
    static let toggleRecording = "stmd.menu.toggleRecording"
    static let simulateError = "stmd.menu.simulateError"
    static let resetToIdle = "stmd.menu.resetToIdle"
    static let openSettings = "stmd.menu.openSettings"
    static let playLastRecording = "stmd.menu.playLastRecording"
    static let copyLastMarkdown = "stmd.menu.copyLastMarkdown"
    static let copyLastTranscript = "stmd.menu.copyLastTranscript"
    static let quit = "stmd.menu.quit"
}

struct MenuCommandsView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            statusCard

            sectionLabel("Actions")
            menuAction(
                title: "Toggle Recording",
                subtitle: "Option+Space",
                icon: "waveform.badge.mic",
                accessibilityIdentifier: MenuTestID.toggleRecording
            ) {
                coordinator.stateController.handleToggle()
            }
            menuAction(
                title: "Simulate Error",
                subtitle: "Debug",
                icon: "exclamationmark.triangle",
                accessibilityIdentifier: MenuTestID.simulateError
            ) {
                coordinator.stateController.transitionToError("Simulated WI-001 error")
            }
            menuAction(
                title: "Reset To Idle",
                subtitle: "Recover",
                icon: "arrow.counterclockwise",
                accessibilityIdentifier: MenuTestID.resetToIdle
            ) {
                coordinator.stateController.dismissError()
            }

            sectionLabel("Settings")
            menuAction(
                title: "Open Settings",
                subtitle: "Configure models and pipeline",
                icon: "slider.horizontal.3",
                accessibilityIdentifier: MenuTestID.openSettings
            ) {
                coordinator.showSettingsWindow()
            }

            sectionLabel("History")
            menuAction(
                title: "Play Last Recording",
                subtitle: "Debug playback",
                icon: "play.circle",
                enabled: coordinator.canPlayLastRecording,
                accessibilityIdentifier: MenuTestID.playLastRecording
            ) {
                coordinator.playLastRecordingForDebug()
            }
            menuAction(
                title: "Copy Last Markdown",
                subtitle: "Clipboard",
                icon: "doc.richtext",
                enabled: coordinator.canCopyLastMarkdown,
                accessibilityIdentifier: MenuTestID.copyLastMarkdown
            ) {
                coordinator.copyLastMarkdown()
            }
            menuAction(
                title: "Copy Last Transcript",
                subtitle: "Clipboard",
                icon: "doc.text",
                enabled: coordinator.canCopyLastTranscript,
                accessibilityIdentifier: MenuTestID.copyLastTranscript
            ) {
                coordinator.copyLastTranscript()
            }

            sectionLabel("App")
            menuAction(
                title: "Quit DictateMD",
                subtitle: "⌘Q",
                icon: "power",
                accessibilityIdentifier: MenuTestID.quit
            ) {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 360)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.08, green: 0.1, blue: 0.13),
                            Color(red: 0.05, green: 0.06, blue: 0.1),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .accessibilityIdentifier(MenuTestID.root)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.cyan)
                Text(coordinator.stateController.hudState.title)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
            }

            HStack(spacing: 8) {
                statusChip(label: coordinator.activeTranscriptionEngineName, icon: "cpu")
                statusChip(label: "Option+Space", icon: "keyboard")
            }

            statusChip(label: coordinator.pasteModeName, icon: "doc.on.clipboard")

            if let hotkeyError = coordinator.hotkeyError {
                Text(hotkeyError)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.orange)
                    .padding(.top, 2)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.16, green: 0.2, blue: 0.28),
                            Color(red: 0.11, green: 0.14, blue: 0.2),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        )
    }

    private func statusChip(label: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.cyan.opacity(0.9))
            Text(label)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(.black.opacity(0.25))
        )
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .kerning(1.0)
            .foregroundStyle(.secondary)
            .padding(.top, 2)
    }

    private func menuAction(
        title: String,
        subtitle: String,
        icon: String,
        enabled: Bool = true,
        accessibilityIdentifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 18)
                    .foregroundStyle(enabled ? .cyan.opacity(0.95) : .secondary.opacity(0.7))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(enabled ? .white.opacity(0.04) : .white.opacity(0.015))
            )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.6)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

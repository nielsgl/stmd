import SwiftUI
import AppKit

struct HUDContentView: View {
    let state: HUDState
    let dismissError: () -> Void
    let openSystemSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(state.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Text(stateTagText)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.1))
                    .clipShape(Capsule())
            }

            if let errorMessage {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Details")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Text(state.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if case let .recording(level) = state {
                WaveformMeterView(level: max(0, min(1, level)))
            }

            if case .error = state {
                HStack {
                    if shouldShowSettingsAction {
                        Button("Open System Settings") {
                            openSystemSettings()
                        }
                        .buttonStyle(.bordered)
                    }

                    Button("Dismiss") {
                        dismissError()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Copy Details") {
                        copyErrorDetails()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(14)
        .frame(width: 440, alignment: .leading)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.2), lineWidth: 1)
        }
        .padding(8)
    }

    private var shouldShowSettingsAction: Bool {
        guard case let .error(context) = state else {
            return false
        }

        return context.kind == .microphoneDenied || context.kind == .accessibilityDenied
    }

    private var errorMessage: String? {
        guard case let .error(context) = state else {
            return nil
        }
        return context.message
    }

    private var stateTagText: String {
        switch state {
        case .recording:
            return "LIVE"
        case .error:
            return "ERROR"
        case .done:
            return "DONE"
        default:
            return "ACTIVE"
        }
    }

    private func copyErrorDetails() {
        guard case let .error(context) = state else {
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(context.message, forType: .string)
    }
}

private struct WaveformMeterView: View {
    let level: Float

    private var meterColor: Color {
        let clamped = max(0.0, min(1.0, Double(level)))
        // Hue 0.33 ~= green, hue 0.0 ~= red.
        return Color(hue: 0.33 - (0.33 * clamped), saturation: 0.9, brightness: 0.95)
    }

    var body: some View {
        VStack(spacing: 8) {
            TimelineView(.animation(minimumInterval: 0.08)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate
                HStack(alignment: .center, spacing: 3) {
                    ForEach(0..<18, id: \.self) { index in
                        Capsule(style: .continuous)
                            .fill(meterColor.gradient)
                            .frame(width: 5, height: barHeight(index: index, phase: phase))
                    }
                }
                .frame(height: 36, alignment: .center)
            }

            ProgressView(value: Double(level))
                .tint(meterColor)
                .progressViewStyle(.linear)
        }
    }

    private func barHeight(index: Int, phase: TimeInterval) -> CGFloat {
        let baseHeight: CGFloat = 5
        let amplitude = max(0.1, CGFloat(level)) * 26
        let wave = abs(sin((phase * 8.0) + (Double(index) * 0.45)))
        let jitter = abs(cos((phase * 3.1) + (Double(index) * 0.9))) * 0.2
        return baseHeight + (amplitude * CGFloat(wave + jitter))
    }
}

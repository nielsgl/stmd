import SwiftUI

struct HUDContentView: View {
    let state: HUDState
    let dismissError: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(state.title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(state.subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if case .error = state {
                Button("Dismiss") {
                    dismissError()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.2), lineWidth: 1)
        }
        .padding(8)
    }
}

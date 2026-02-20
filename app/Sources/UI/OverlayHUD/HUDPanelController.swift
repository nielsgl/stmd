import AppKit
import SwiftUI

@MainActor
final class HUDPanelController {
    private let panel: NSPanel

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 260),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )

        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = false
    }

    func update(
        state: HUDState,
        dismissError: @escaping () -> Void,
        openSystemSettings: @escaping () -> Void
    ) {
        let root = HUDContentView(
            state: state,
            dismissError: dismissError,
            openSystemSettings: openSystemSettings
        )
        panel.contentView = NSHostingView(rootView: root)

        if state == .idle {
            panel.orderOut(nil)
            return
        }

        placeBottomCenter()
        panel.orderFrontRegardless()
    }

    private func placeBottomCenter() {
        guard let screen = NSScreen.main else { return }
        let frame = panel.frame
        let visible = screen.visibleFrame
        let x = visible.midX - frame.width / 2
        let y = visible.minY + 72
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

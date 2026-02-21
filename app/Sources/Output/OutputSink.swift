import AppKit
import ApplicationServices

struct OutputDeliveryResult {
    let clipboardWritten: Bool
    let pasteAttempted: Bool
    let pasteSucceeded: Bool
    let accessibilityTrusted: Bool
    let errorMessage: String?
}

protocol OutputSink {
    func deliver(markdown: String) async -> OutputDeliveryResult
}

protocol ClipboardWriting {
    @discardableResult
    func writeString(_ value: String) -> Bool
}

protocol AccessibilityTrustChecking {
    func isTrusted() -> Bool
}

protocol KeystrokePasting {
    func pasteCommandV() -> Bool
}

struct SystemClipboardWriter: ClipboardWriting {
    @discardableResult
    func writeString(_ value: String) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(value, forType: .string)
    }
}

struct SystemAccessibilityTrustChecker: AccessibilityTrustChecking {
    func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }
}

struct CGEventKeystrokePaster: KeystrokePasting {
    func pasteCommandV() -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            return false
        }

        let keyCodeForV: CGKeyCode = 9
        guard
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCodeForV, keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCodeForV, keyDown: false)
        else {
            return false
        }

        keyDown.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)

        keyUp.flags = .maskCommand
        keyUp.post(tap: .cghidEventTap)

        return true
    }
}

final class SystemOutputSink: OutputSink {
    var pasteMode: PasteMode

    private let clipboardWriter: ClipboardWriting
    private let accessibilityChecker: AccessibilityTrustChecking
    private let paster: KeystrokePasting

    init(
        pasteMode: PasteMode = .defaultMode,
        clipboardWriter: ClipboardWriting = SystemClipboardWriter(),
        accessibilityChecker: AccessibilityTrustChecking = SystemAccessibilityTrustChecker(),
        paster: KeystrokePasting = CGEventKeystrokePaster()
    ) {
        self.pasteMode = pasteMode
        self.clipboardWriter = clipboardWriter
        self.accessibilityChecker = accessibilityChecker
        self.paster = paster
    }

    func deliver(markdown: String) async -> OutputDeliveryResult {
        guard clipboardWriter.writeString(markdown) else {
            return OutputDeliveryResult(
                clipboardWritten: false,
                pasteAttempted: false,
                pasteSucceeded: false,
                accessibilityTrusted: accessibilityChecker.isTrusted(),
                errorMessage: "Failed to write markdown to clipboard."
            )
        }

        if pasteMode == .clipboardOnly {
            return OutputDeliveryResult(
                clipboardWritten: true,
                pasteAttempted: false,
                pasteSucceeded: false,
                accessibilityTrusted: accessibilityChecker.isTrusted(),
                errorMessage: nil
            )
        }

        let accessibilityTrusted = accessibilityChecker.isTrusted()
        guard accessibilityTrusted else {
            return OutputDeliveryResult(
                clipboardWritten: true,
                pasteAttempted: false,
                pasteSucceeded: false,
                accessibilityTrusted: false,
                errorMessage: "Accessibility permission is required for auto-paste."
            )
        }

        let pasteSucceeded = paster.pasteCommandV()
        return OutputDeliveryResult(
            clipboardWritten: true,
            pasteAttempted: true,
            pasteSucceeded: pasteSucceeded,
            accessibilityTrusted: true,
            errorMessage: pasteSucceeded ? nil : "Auto-paste could not be triggered in the active app."
        )
    }
}

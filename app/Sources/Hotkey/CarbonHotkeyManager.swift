import Carbon
import Foundation

final class CarbonHotkeyManager: HotkeyManaging {
    var onToggleRequested: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let hotKeyID = EventHotKeyID(signature: FourCharCode("STMD"), id: 1)

    func start() throws {
        try installHandlerIfNeeded()
        try registerHotkeyIfNeeded()
    }

    func stop() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }

        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }

        HotkeyHandlerRegistry.shared.manager = nil
    }

    deinit {
        stop()
    }

    private func installHandlerIfNeeded() throws {
        guard eventHandlerRef == nil else { return }

        HotkeyHandlerRegistry.shared.manager = self

        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, _ in
                guard let eventRef else {
                    return noErr
                }

                var hotKeyID = EventHotKeyID()
                let result = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )

                guard result == noErr else {
                    return noErr
                }

                HotkeyHandlerRegistry.shared.handle(hotKeyID: hotKeyID)
                return noErr
            },
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )

        guard status == noErr else {
            throw CarbonHotkeyError.handlerInstallFailed(status)
        }
    }

    private func registerHotkeyIfNeeded() throws {
        guard hotKeyRef == nil else { return }

        let status = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        guard status == noErr else {
            throw CarbonHotkeyError.registrationFailed(status)
        }
    }

    fileprivate func handleHotKeyID(_ incomingID: EventHotKeyID) {
        guard incomingID.signature == hotKeyID.signature, incomingID.id == hotKeyID.id else {
            return
        }

        onToggleRequested?()
    }
}

private final class HotkeyHandlerRegistry {
    static let shared = HotkeyHandlerRegistry()

    weak var manager: CarbonHotkeyManager?

    private init() {}

    func handle(hotKeyID: EventHotKeyID) {
        manager?.handleHotKeyID(hotKeyID)
    }
}

enum CarbonHotkeyError: Error, LocalizedError {
    case handlerInstallFailed(OSStatus)
    case registrationFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case let .handlerInstallFailed(status):
            return "Failed to install hotkey handler (OSStatus: \(status))."
        case let .registrationFailed(status):
            return "Failed to register Option+Space hotkey (OSStatus: \(status))."
        }
    }
}

private func FourCharCode(_ string: String) -> OSType {
    precondition(string.utf16.count == 4)
    return string.utf16.reduce(0) { ($0 << 8) + OSType($1) }
}

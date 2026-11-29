import Carbon.HIToolbox
import Foundation

private final class HotKeyHandlerBox: @unchecked Sendable {
    let trigger: @MainActor () -> Void

    init(trigger: @escaping @MainActor () -> Void) {
        self.trigger = trigger
    }
}

@MainActor
final class GlobalHotKeyManager {
    private nonisolated(unsafe) var hotKeyRef: EventHotKeyRef?
    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    private let callbackBox: HotKeyHandlerBox

    private var isTestHost: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    init(onTrigger: @escaping @MainActor () -> Void) {
        self.callbackBox = HotKeyHandlerBox(trigger: onTrigger)
    }

    func setEnabled(_ enabled: Bool) {
        guard !isTestHost else { return }
        if enabled {
            registerIfNeeded()
        } else {
            unregister()
        }
    }

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func registerIfNeeded() {
        guard hotKeyRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(callbackBox).toOpaque()
        var handler: EventHandlerRef?
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.hotKeyEventCallback,
            1,
            &eventType,
            userData,
            &handler
        )
        guard installStatus == noErr else { return }
        eventHandlerRef = handler

        var newHotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: 0x4753_4D53, id: 1) // "GSMS"
        let registerStatus = RegisterEventHotKey(
            UInt32(kVK_ANSI_M),
            UInt32(cmdKey | shiftKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &newHotKeyRef
        )
        if registerStatus == noErr {
            hotKeyRef = newHotKeyRef
        } else {
            unregister()
        }
    }

    private static let hotKeyEventCallback: EventHandlerUPP = { _, _, userData in
        guard let userData else { return OSStatus(eventNotHandledErr) }
        let box = Unmanaged<HotKeyHandlerBox>.fromOpaque(userData).takeUnretainedValue()
        Task { @MainActor in
            box.trigger()
        }
        return noErr
    }
}

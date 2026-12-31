import Carbon.HIToolbox
import Foundation
import Observation

private final class HotKeyHandlerBox: @unchecked Sendable {
    let trigger: @MainActor () -> Void

    init(trigger: @escaping @MainActor () -> Void) {
        self.trigger = trigger
    }
}

/// Tells Settings whether the global shortcut is in use by another app.
@MainActor
@Observable
final class HotKeyRegistrationStatus {
    static let shared = HotKeyRegistrationStatus()
    var isRegistrationFailed = false
    /// While Settings records a shortcut, the current one is released so pressing it can be recorded.
    var isRecording = false
}

@MainActor
final class GlobalHotKeyManager {
    private nonisolated(unsafe) var hotKeyRef: EventHotKeyRef?
    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    private let callbackBox: HotKeyHandlerBox
    private let defaults: UserDefaults
    private var registeredShortcut: HotKeyShortcut?

    private var isTestHost: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// Reads the shortcut from `defaults`, which is where `AppPreferences` stores it in the app.
    init(onTrigger: @escaping @MainActor () -> Void, defaults: UserDefaults = .standard) {
        self.callbackBox = HotKeyHandlerBox(trigger: onTrigger)
        self.defaults = defaults
    }

    /// Registers the stored shortcut when `enabled` is true and unregisters it otherwise.
    /// Calling it again after the shortcut changed re-registers with the new combination.
    func setEnabled(_ enabled: Bool) {
        guard !isTestHost else { return }
        let isActive = enabled && !HotKeyRegistrationStatus.shared.isRecording
        let target = isActive ? AppPreferences.storedGlobalHotKey(defaults: defaults).shortcut : nil
        if target == registeredShortcut {
            return
        }
        unregister()
        if let target {
            register(target)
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
        registeredShortcut = nil
    }

    private func register(_ shortcut: HotKeyShortcut) {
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
        guard installStatus == noErr else {
            HotKeyRegistrationStatus.shared.isRegistrationFailed = true
            return
        }
        eventHandlerRef = handler

        var newHotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: 0x4753_4D53, id: 1) // "GSMS"
        let registerStatus = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &newHotKeyRef
        )
        if registerStatus == noErr {
            hotKeyRef = newHotKeyRef
            registeredShortcut = shortcut
            HotKeyRegistrationStatus.shared.isRegistrationFailed = false
        } else {
            // Carbon reports a conflict with a shortcut another app has registered as an error.
            unregister()
            HotKeyRegistrationStatus.shared.isRegistrationFailed = true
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

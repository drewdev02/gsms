import AppKit
import SwiftUI

/// Records the global show/hide shortcut. Click, press a combination; Esc cancels and Delete clears.
struct HotKeyRecorderView: View {
    let preferences: AppPreferences
    @State private var isRecording = false
    @State private var rejectionMessage: String?

    private let escapeKeyCode: UInt16 = 53
    private let deleteKeyCodes: Set<UInt16> = [51, 117]

    var body: some View {
        LabeledContent("Shortcut") {
            VStack(alignment: .trailing, spacing: 4) {
                Button {
                    rejectionMessage = nil
                    isRecording = true
                } label: {
                    Text(buttonTitle)
                        .monospacedDigit()
                        .frame(minWidth: 120)
                }
                .background(KeyCaptureView(isActive: isRecording, onKeyDown: handleKeyDown))
                .accessibilityLabel("Global shortcut")
                .accessibilityValue(accessibilityValue)
                .accessibilityHint("Activate, then press the new shortcut. Escape cancels. Delete clears it.")
                .help("Click, then press the new shortcut. Esc cancels; Delete clears it.")

                if let rejectionMessage {
                    Text(rejectionMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if HotKeyRegistrationStatus.shared.isRegistrationFailed {
                    Label(
                        "Another app is already using this shortcut. Choose a different one.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: isRecording) { _, recording in setRecording(recording) }
        .onDisappear { setRecording(false) }
    }

    private func setRecording(_ recording: Bool) {
        HotKeyRegistrationStatus.shared.isRecording = recording
        preferences.onAccessoryPreferencesChanged?()
    }

    private var buttonTitle: String {
        if isRecording { return "Type shortcut…" }
        return preferences.globalHotKeyShortcut?.displayString ?? "None"
    }

    private var accessibilityValue: String {
        if isRecording { return "Recording" }
        return preferences.globalHotKeyShortcut?.displayString ?? "None"
    }

    private func handleKeyDown(_ event: NSEvent) {
        let keyCode = event.keyCode
        if keyCode == escapeKeyCode {
            isRecording = false
            return
        }
        if deleteKeyCodes.contains(keyCode) {
            preferences.globalHotKeyShortcut = nil
            isRecording = false
            return
        }
        guard let shortcut = Self.shortcut(from: event) else {
            rejectionMessage = "That key can't be used in a shortcut."
            return
        }
        guard shortcut.hasRequiredModifier else {
            rejectionMessage = "Include ⌘, ⌃ or ⌥ in the shortcut."
            return
        }
        preferences.globalHotKeyShortcut = shortcut
        rejectionMessage = nil
        isRecording = false
    }

    static func shortcut(from event: NSEvent) -> HotKeyShortcut? {
        let keyCode = UInt32(event.keyCode)
        let label: String
        if let special = HotKeyShortcut.label(forSpecialKeyCode: keyCode) {
            label = special
        } else if let printed = event.charactersIgnoringModifiers?.uppercased(),
            printed.count == 1,
            let character = printed.first,
            character.isLetter || character.isNumber || character.isPunctuation || character.isSymbol
        {
            label = printed
        } else {
            return nil
        }
        return HotKeyShortcut(
            keyCode: keyCode,
            modifiers: carbonModifiers(from: event.modifierFlags),
            keyLabel: label
        )
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= HotKeyShortcut.Modifier.command }
        if flags.contains(.shift) { modifiers |= HotKeyShortcut.Modifier.shift }
        if flags.contains(.option) { modifiers |= HotKeyShortcut.Modifier.option }
        if flags.contains(.control) { modifiers |= HotKeyShortcut.Modifier.control }
        return modifiers
    }
}

/// Takes keyboard focus while recording so the next key press reaches the recorder, including ⌘ combinations.
private struct KeyCaptureView: NSViewRepresentable {
    let isActive: Bool
    let onKeyDown: (NSEvent) -> Void

    func makeNSView(context: Context) -> CaptureNSView {
        CaptureNSView()
    }

    func updateNSView(_ nsView: CaptureNSView, context: Context) {
        nsView.onKeyDown = onKeyDown
        nsView.isCapturing = isActive
        guard let window = nsView.window else { return }
        if isActive, window.firstResponder !== nsView {
            window.makeFirstResponder(nsView)
        } else if !isActive, window.firstResponder === nsView {
            window.makeFirstResponder(nil)
        }
    }
}

private final class CaptureNSView: NSView {
    var onKeyDown: ((NSEvent) -> Void)?
    var isCapturing = false

    override var acceptsFirstResponder: Bool { isCapturing }

    override func keyDown(with event: NSEvent) {
        guard isCapturing else {
            super.keyDown(with: event)
            return
        }
        onKeyDown?(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // While recording, ⌘-combinations belong to the recorder rather than the menu bar.
        guard isCapturing, window?.firstResponder === self else { return false }
        onKeyDown?(event)
        return true
    }
}

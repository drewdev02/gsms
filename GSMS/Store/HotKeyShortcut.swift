import Foundation

/// The global shortcut that shows or hides the main window.
struct HotKeyShortcut: Codable, Equatable, Sendable {
    /// Carbon virtual key code (`kVK_ANSI_*`).
    let keyCode: UInt32
    /// Carbon modifier mask built from `Modifier` values.
    let modifiers: UInt32
    /// The key as printed on the keyboard, used for display.
    let keyLabel: String

    /// Carbon modifier bits, matching `cmdKey`, `shiftKey`, `optionKey` and `controlKey`.
    enum Modifier {
        static let command: UInt32 = 1 << 8
        static let shift: UInt32 = 1 << 9
        static let option: UInt32 = 1 << 11
        static let control: UInt32 = 1 << 12
        /// Modifiers that a global shortcut must include, so plain typing can't trigger it.
        static let required: UInt32 = command | option | control
    }

    static let defaultShortcut = HotKeyShortcut(
        keyCode: 46,  // kVK_ANSI_M
        modifiers: Modifier.command | Modifier.shift,
        keyLabel: "M"
    )

    /// Whether the shortcut includes at least one of ⌘, ⌃ or ⌥.
    var hasRequiredModifier: Bool {
        modifiers & Modifier.required != 0
    }

    /// Modifier symbols in macOS menu order followed by the key, such as "⇧⌘M".
    var displayString: String {
        var symbols = ""
        if modifiers & Modifier.control != 0 { symbols += "⌃" }
        if modifiers & Modifier.option != 0 { symbols += "⌥" }
        if modifiers & Modifier.shift != 0 { symbols += "⇧" }
        if modifiers & Modifier.command != 0 { symbols += "⌘" }
        return symbols + keyLabel
    }

    /// Key names for keys that don't print a character, keyed by Carbon key code.
    private static let specialKeyLabels: [UInt32: String] = [
        36: "Return", 48: "Tab", 49: "Space",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]

    static func label(forSpecialKeyCode keyCode: UInt32) -> String? {
        specialKeyLabels[keyCode]
    }
}

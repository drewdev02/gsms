import Foundation
import Testing
@testable import GSMS

struct HotKeyPreferencesTests {
    private static func makeDefaults() -> UserDefaults {
        let suite = "com.gsms.tests.hotkey.\(UUID().uuidString)"
        return UserDefaults(suiteName: suite)!
    }

    @Test func shortcutDisplaysModifierSymbolsInMenuOrder() {
        #expect(HotKeyShortcut.defaultShortcut.displayString == "⇧⌘M")
        let all = HotKeyShortcut(
            keyCode: 40,
            modifiers: HotKeyShortcut.Modifier.control | HotKeyShortcut.Modifier.option
                | HotKeyShortcut.Modifier.shift | HotKeyShortcut.Modifier.command,
            keyLabel: "K"
        )
        #expect(all.displayString == "⌃⌥⇧⌘K")
    }

    @Test func shortcutNeedsCommandControlOrOption() {
        let shiftOnly = HotKeyShortcut(keyCode: 0, modifiers: HotKeyShortcut.Modifier.shift, keyLabel: "A")
        let withOption = HotKeyShortcut(keyCode: 0, modifiers: HotKeyShortcut.Modifier.option, keyLabel: "A")
        #expect(!shiftOnly.hasRequiredModifier)
        #expect(withOption.hasRequiredModifier)
        #expect(HotKeyShortcut.defaultShortcut.hasRequiredModifier)
    }

    @Test @MainActor func hotKeyIsOffByDefaultWithTheDefaultCombination() {
        let prefs = AppPreferences(defaults: Self.makeDefaults())
        #expect(!prefs.globalHotKeyEnabled)
        #expect(prefs.globalHotKeyShortcut == .defaultShortcut)
        #expect(!prefs.showMenuBarItem)
        #expect(!prefs.hasAnsweredMenuBarPrompt)
    }

    @Test @MainActor func recordedShortcutAndClearedStateSurviveReload() {
        let defaults = Self.makeDefaults()
        let prefs = AppPreferences(defaults: defaults)
        let custom = HotKeyShortcut(keyCode: 40, modifiers: HotKeyShortcut.Modifier.control, keyLabel: "K")
        prefs.globalHotKeyEnabled = true
        prefs.globalHotKeyShortcut = custom

        let reloaded = AppPreferences(defaults: defaults)
        #expect(reloaded.globalHotKeyEnabled)
        #expect(reloaded.globalHotKeyShortcut == custom)

        reloaded.globalHotKeyShortcut = nil
        let cleared = AppPreferences(defaults: defaults)
        #expect(cleared.globalHotKeyShortcut == nil)
    }

    @Test @MainActor func explicitlyStoredValuesWinOverNewDefaults() {
        let defaults = Self.makeDefaults()
        defaults.set(true, forKey: "gsms.pref.globalHotKeyEnabled")
        defaults.set(true, forKey: "gsms.pref.showMenuBarItem")
        let prefs = AppPreferences(defaults: defaults)
        #expect(prefs.globalHotKeyEnabled)
        #expect(prefs.showMenuBarItem)
    }

    @Test @MainActor func storedHotKeyReadsWithoutAPreferencesInstance() {
        let defaults = Self.makeDefaults()
        #expect(AppPreferences.storedGlobalHotKey(defaults: defaults).enabled == false)
        #expect(AppPreferences.storedGlobalHotKey(defaults: defaults).shortcut == .defaultShortcut)

        let prefs = AppPreferences(defaults: defaults)
        prefs.globalHotKeyEnabled = true
        let stored = AppPreferences.storedGlobalHotKey(defaults: defaults)
        #expect(stored.enabled)
        #expect(stored.shortcut == .defaultShortcut)
    }

    @Test @MainActor func fontScaleIsClampedBetween85And200Percent() {
        #expect(AppPreferences.clampFontScale(0.5) == 0.85)
        #expect(AppPreferences.clampFontScale(1.45) == 1.45)
        #expect(AppPreferences.clampFontScale(3.0) == 2.0)

        let prefs = AppPreferences(defaults: Self.makeDefaults())
        prefs.fontScale = 2.6
        #expect(prefs.fontScale == 2.0)
    }

    @Test @MainActor func resetRestoresNewDefaultsWithoutTouchingMessageSettings() {
        let prefs = AppPreferences(defaults: Self.makeDefaults())
        prefs.showMenuBarItem = true
        prefs.hasAnsweredMenuBarPrompt = true
        prefs.globalHotKeyEnabled = true
        prefs.globalHotKeyShortcut = nil

        prefs.resetToDefaults()
        #expect(!prefs.showMenuBarItem)
        #expect(!prefs.hasAnsweredMenuBarPrompt)
        #expect(!prefs.globalHotKeyEnabled)
        #expect(prefs.globalHotKeyShortcut == .defaultShortcut)
    }
}

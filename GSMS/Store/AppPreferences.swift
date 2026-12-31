import Foundation
import Observation
import SwiftUI

enum AppearanceMode: String, CaseIterable, Codable, Sendable {
    case system
    case light
    case dark

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum MessageDensity: String, CaseIterable, Codable, Sendable {
    case comfortable
    case compact

    var title: String {
        switch self {
        case .comfortable: "Comfortable"
        case .compact: "Compact"
        }
    }
}

@MainActor
@Observable
final class AppPreferences {
    private enum Key {
        static let appearanceMode = "gsms.pref.appearanceMode"
        static let messageDensity = "gsms.pref.messageDensity"
        static let fontScale = "gsms.pref.fontScale"
        static let showLinkPreviews = "gsms.pref.showLinkPreviews"
        static let autoCopyOTP = "gsms.pref.autoCopyOTP"
        static let autoCopyOTPWhileFrontmost = "gsms.pref.autoCopyOTPWhileFrontmost"
        static let otpClipboardClearDelaySeconds = "gsms.pref.otpClearDelaySeconds"
        static let showMenuBarItem = "gsms.pref.showMenuBarItem"
        static let menuBarPromptAnswered = "gsms.pref.menuBarPromptAnswered"
        static let globalHotKeyEnabled = "gsms.pref.globalHotKeyEnabled"
        static let globalHotKeyShortcut = "gsms.pref.globalHotKeyShortcut"
        static let hideWindowOnClose = "gsms.pref.hideWindowOnClose"
        static let soundOnNotification = "gsms.pref.soundOnNotification"
    }

    static let fontScaleRange: ClosedRange<Double> = 0.85...2.0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var onAccessoryPreferencesChanged: (@MainActor () -> Void)?

    var appearanceMode: AppearanceMode {
        didSet { defaults.set(appearanceMode.rawValue, forKey: Key.appearanceMode) }
    }

    var messageDensity: MessageDensity {
        didSet { defaults.set(messageDensity.rawValue, forKey: Key.messageDensity) }
    }

    var fontScale: Double {
        didSet {
            let clamped = Self.clampFontScale(fontScale)
            if clamped != fontScale {
                fontScale = clamped
                return
            }
            defaults.set(clamped, forKey: Key.fontScale)
        }
    }

    var showLinkPreviews: Bool {
        didSet { defaults.set(showLinkPreviews, forKey: Key.showLinkPreviews) }
    }

    var autoCopyOTP: Bool {
        didSet { defaults.set(autoCopyOTP, forKey: Key.autoCopyOTP) }
    }

    var autoCopyOTPWhileFrontmost: Bool {
        didSet { defaults.set(autoCopyOTPWhileFrontmost, forKey: Key.autoCopyOTPWhileFrontmost) }
    }

    var otpClipboardClearDelaySeconds: Int {
        didSet { defaults.set(otpClipboardClearDelaySeconds, forKey: Key.otpClipboardClearDelaySeconds) }
    }

    var showMenuBarItem: Bool {
        didSet {
            defaults.set(showMenuBarItem, forKey: Key.showMenuBarItem)
            onAccessoryPreferencesChanged?()
        }
    }

    /// Whether the "Keep GSMS in the menu bar?" offer has been answered, so it is shown only once.
    var hasAnsweredMenuBarPrompt: Bool {
        didSet { defaults.set(hasAnsweredMenuBarPrompt, forKey: Key.menuBarPromptAnswered) }
    }

    var globalHotKeyEnabled: Bool {
        didSet {
            defaults.set(globalHotKeyEnabled, forKey: Key.globalHotKeyEnabled)
            onAccessoryPreferencesChanged?()
        }
    }

    /// The shortcut for the global window toggle. `nil` means the user cleared it.
    var globalHotKeyShortcut: HotKeyShortcut? {
        didSet {
            defaults.set(Self.encode(globalHotKeyShortcut), forKey: Key.globalHotKeyShortcut)
            onAccessoryPreferencesChanged?()
        }
    }

    var hideWindowOnClose: Bool {
        didSet { defaults.set(hideWindowOnClose, forKey: Key.hideWindowOnClose) }
    }

    var soundOnNotification: Bool {
        didSet { defaults.set(soundOnNotification, forKey: Key.soundOnNotification) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let rawAppearance = defaults.string(forKey: Key.appearanceMode) ?? ""
        self.appearanceMode = AppearanceMode(rawValue: rawAppearance) ?? .system

        let rawDensity = defaults.string(forKey: Key.messageDensity) ?? ""
        self.messageDensity = MessageDensity(rawValue: rawDensity) ?? .comfortable

        let storedScale = defaults.object(forKey: Key.fontScale) as? Double ?? 1.0
        self.fontScale = Self.clampFontScale(storedScale)

        self.showLinkPreviews = defaults.object(forKey: Key.showLinkPreviews) as? Bool ?? true
        self.autoCopyOTP = defaults.object(forKey: Key.autoCopyOTP) as? Bool ?? true
        self.autoCopyOTPWhileFrontmost = defaults.object(forKey: Key.autoCopyOTPWhileFrontmost) as? Bool ?? false
        self.otpClipboardClearDelaySeconds = defaults.object(forKey: Key.otpClipboardClearDelaySeconds) as? Int ?? 180
        self.showMenuBarItem = defaults.object(forKey: Key.showMenuBarItem) as? Bool ?? false
        self.hasAnsweredMenuBarPrompt = defaults.object(forKey: Key.menuBarPromptAnswered) as? Bool ?? false
        self.globalHotKeyEnabled = defaults.object(forKey: Key.globalHotKeyEnabled) as? Bool ?? false
        self.globalHotKeyShortcut = Self.decode(defaults.data(forKey: Key.globalHotKeyShortcut))
        self.hideWindowOnClose = defaults.object(forKey: Key.hideWindowOnClose) as? Bool ?? true
        self.soundOnNotification = defaults.object(forKey: Key.soundOnNotification) as? Bool ?? true
    }

    func resetToDefaults() {
        appearanceMode = .system
        messageDensity = .comfortable
        fontScale = 1.0
        showLinkPreviews = true
        autoCopyOTP = true
        autoCopyOTPWhileFrontmost = false
        otpClipboardClearDelaySeconds = 180
        showMenuBarItem = false
        hasAnsweredMenuBarPrompt = false
        globalHotKeyEnabled = false
        globalHotKeyShortcut = .defaultShortcut
        hideWindowOnClose = true
        soundOnNotification = true
    }

    static func clampFontScale(_ value: Double) -> Double {
        min(max(value, fontScaleRange.lowerBound), fontScaleRange.upperBound)
    }

    /// The stored hot key settings, for code that runs without an `AppPreferences` instance.
    static func storedGlobalHotKey(defaults: UserDefaults) -> (enabled: Bool, shortcut: HotKeyShortcut?) {
        let enabled = defaults.object(forKey: Key.globalHotKeyEnabled) as? Bool ?? false
        return (enabled, decode(defaults.data(forKey: Key.globalHotKeyShortcut)))
    }

    /// Missing data means the default shortcut; empty data means the user cleared it.
    private static func decode(_ data: Data?) -> HotKeyShortcut? {
        guard let data else { return .defaultShortcut }
        if data.isEmpty { return nil }
        return (try? JSONDecoder().decode(HotKeyShortcut.self, from: data)) ?? .defaultShortcut
    }

    private static func encode(_ shortcut: HotKeyShortcut?) -> Data {
        guard let shortcut else { return Data() }
        return (try? JSONEncoder().encode(shortcut)) ?? Data()
    }
}

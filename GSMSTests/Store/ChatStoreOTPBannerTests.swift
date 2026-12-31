import Foundation
import GSMSData
import GSMSDomain
import Testing
@testable import GSMS

@MainActor
private final class CopyRecordingPasteboard: PasteboardWriting {
    private(set) var copiedStrings: [String] = []
    private(set) var currentString: String?

    func setString(_ value: String) {
        copiedStrings.append(value)
        currentString = value
    }

    func clearIfCurrentMatches(_ expected: String) {
        if currentString == expected {
            currentString = nil
        }
    }
}

@MainActor
struct ChatStoreOTPBannerTests {
    private static func makePreferences(autoCopy: Bool) -> AppPreferences {
        let suite = "com.gsms.tests.otpbanner.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let prefs = AppPreferences(defaults: defaults)
        prefs.autoCopyOTP = autoCopy
        prefs.autoCopyOTPWhileFrontmost = false
        prefs.otpClipboardClearDelaySeconds = 0
        return prefs
    }

    @Test @MainActor func detectedCodeWithoutCopyingShowsAnUncopiedBanner() {
        let pasteboard = CopyRecordingPasteboard()
        let store = ChatStore(
            backend: FakeBackend(initiallyPaired: true),
            preferences: Self.makePreferences(autoCopy: false),
            pasteboard: pasteboard
        )

        store.handleDetectedOTP(OTPDetection(code: "135790", confidence: .high), isFrontmost: false)

        #expect(pasteboard.copiedStrings.isEmpty)
        #expect(store.otpBanner == OTPBanner(code: "135790", isCopied: false))
        #expect(store.otpBannerVisible)
        #expect(store.latestOTP?.code == "135790")
    }

    @Test @MainActor func copyingFromAnUncopiedBannerMarksItCopied() {
        let pasteboard = CopyRecordingPasteboard()
        let store = ChatStore(
            backend: FakeBackend(initiallyPaired: true),
            preferences: Self.makePreferences(autoCopy: false),
            pasteboard: pasteboard
        )
        store.handleDetectedOTP(OTPDetection(code: "246802", confidence: .high), isFrontmost: false)

        store.copyOTPToPasteboard("246802")

        #expect(pasteboard.currentString == "246802")
        #expect(store.otpBanner == OTPBanner(code: "246802", isCopied: true))
    }

    @Test @MainActor func autoCopiedCodeShowsACopiedBanner() {
        let pasteboard = CopyRecordingPasteboard()
        let store = ChatStore(
            backend: FakeBackend(initiallyPaired: true),
            preferences: Self.makePreferences(autoCopy: true),
            pasteboard: pasteboard
        )

        store.handleDetectedOTP(OTPDetection(code: "112233", confidence: .high), isFrontmost: false)

        #expect(pasteboard.currentString == "112233")
        #expect(store.otpBanner == OTPBanner(code: "112233", isCopied: true))
    }

    @Test @MainActor func dismissingAnUncopiedBannerHidesIt() {
        let store = ChatStore(
            backend: FakeBackend(initiallyPaired: true),
            preferences: Self.makePreferences(autoCopy: false),
            pasteboard: CopyRecordingPasteboard()
        )
        store.handleDetectedOTP(OTPDetection(code: "445566", confidence: .high), isFrontmost: false)

        store.dismissOTPBanner()

        #expect(store.otpBanner == nil)
        #expect(!store.otpBannerVisible)
        #expect(store.latestOTP == nil)
    }

    @Test @MainActor func anUncopiedBannerHidesItselfAfterItsDelay() async throws {
        let pasteboard = CopyRecordingPasteboard()
        let store = ChatStore(
            backend: FakeBackend(initiallyPaired: true),
            preferences: Self.makePreferences(autoCopy: false),
            pasteboard: pasteboard
        )
        store.uncopiedOTPHideDelay = .milliseconds(25)

        store.handleDetectedOTP(OTPDetection(code: "778899", confidence: .high), isFrontmost: false)
        #expect(store.otpBannerVisible)
        try await Task.sleep(for: .milliseconds(90))

        #expect(store.otpBanner == nil)
        #expect(pasteboard.copiedStrings.isEmpty)
    }
}

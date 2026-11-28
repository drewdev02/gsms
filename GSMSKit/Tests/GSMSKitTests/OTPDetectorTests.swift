import Foundation
import Testing
@testable import GSMSDomain

struct OTPDetectorTests {
    @Test func extractsVerificationCodesAcrossEnglishSpanishAndGoogleFormats() {
        let bank = OTPDetector.detect(in: "Your Bank verification code is 482910.")
        #expect(bank?.code == "482910")
        #expect(bank?.confidence == .high)

        let spanish = OTPDetector.detect(in: "Tu código de verificación es: 839201. No lo compartas.")
        #expect(spanish?.code == "839201")

        let google = OTPDetector.detect(in: "G-591024 is your Google verification code.")
        #expect(google?.code == "591024")

        let alpha = OTPDetector.detect(in: "Use OTP code AB49C2 to sign in")
        #expect(alpha?.code == "AB49C2")

        let smsPin = OTPDetector.detect(in: "Tu clave temporal SMS es 4729")
        #expect(smsPin?.code == "4729")

        let shortPrompt = OTPDetector.detect(in: "Your code is 482910")
        #expect(shortPrompt?.code == "482910")
    }

    @Test func rejectsPhoneNumbersPricesDatesTimesAndLongOrderIDs() {
        #expect(OTPDetector.detect(in: "Zip code 90210") == nil)
        #expect(OTPDetector.detect(in: "+1 (555) 123-4567") == nil)
        #expect(OTPDetector.detect(in: "Call us at 555-123-4567") == nil)
        #expect(OTPDetector.detect(in: "Total paid: $1299.00 on 2026-11-27") == nil)
        #expect(OTPDetector.detect(in: "Meet at 14:30 room 102") == nil)
        #expect(OTPDetector.detect(in: "Order #9910421839 shipped") == nil)
        #expect(OTPDetector.detect(in: "") == nil)
        #expect(OTPDetector.detect(in: "See you at 5pm for coffee?") == nil)
    }
}

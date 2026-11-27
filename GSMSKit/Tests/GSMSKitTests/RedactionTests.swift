import Foundation
import Testing
@testable import GSMSDomain

struct RedactionTests {
    @Test func scrubsCookiesAndPhoneNumbers() {
        let raw = "SAPISID=secret123; __Secure-1PAPISID=tok999; authorization: SAPISIDHASH 123_abcd from +15551234567"
        let clean = Redaction.scrub(raw)
        #expect(!clean.contains("secret123"))
        #expect(!clean.contains("tok999"))
        #expect(!clean.contains("123_abcd"))
        #expect(!clean.contains("15551234567"))
    }

    @Test func scrubsBearerTokens() {
        let raw = "Authorization: Bearer ya29.a0AfB_secret_token_here"
        let clean = Redaction.scrub(raw)
        #expect(!clean.contains("ya29.a0AfB_secret_token_here"))
        #expect(clean.contains("Bearer [REDACTED]"))
    }
}

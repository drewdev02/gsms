import Foundation
import Testing
@testable import GSMSData
import GSMSDomain

struct CookieFilterTests {
    @Test func requiresSapisidOr1PapisidAndGoogleDomain() {
        let incomplete = [
            SessionCookie(
                name: "SID",
                value: "abc",
                domain: ".google.com",
                path: "/",
                isSecure: true,
                expiresAt: nil
            ),
        ]
        let filteredIncomplete = CookieFilter.extractGoogleAuthCookies(from: incomplete)
        #expect(!CookieFilter.hasMinimumGaiaCookies(filteredIncomplete))

        let valid = incomplete + [
            SessionCookie(
                name: "__Secure-1PAPISID",
                value: "xyz",
                domain: ".google.com",
                path: "/",
                isSecure: true,
                expiresAt: nil
            ),
        ]
        let filteredValid = CookieFilter.extractGoogleAuthCookies(from: valid)
        #expect(CookieFilter.hasMinimumGaiaCookies(filteredValid))
        #expect(filteredValid["__Secure-1PAPISID"] == "xyz")
    }

    @Test func ignoresNonGoogleDomainsAndExpiredCookies() {
        let expired = SessionCookie(
            name: "SAPISID",
            value: "old",
            domain: ".google.com",
            path: "/",
            isSecure: true,
            expiresAt: Date.distantPast
        )
        let foreign = SessionCookie(
            name: "__Secure-1PAPISID",
            value: "spoof",
            domain: ".evil.com",
            path: "/",
            isSecure: true,
            expiresAt: nil
        )
        let extracted = CookieFilter.extractGoogleAuthCookies(from: [expired, foreign], now: Date())
        #expect(extracted.isEmpty)
    }
}

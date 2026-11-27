import Foundation
import Testing
@testable import GSMSData
import GSMSDomain

@MainActor
private final class FakeSignInWebData: SignInWebData {
    var stored: [HTTPCookie] = []
    var cleared = false

    func cookies() async -> [HTTPCookie] { stored }
    func removeAll() async {
        cleared = true
        stored = []
    }
}

struct WebViewSignInTests {
    @Test func allowsGoogleHostsAndBlocksCustomSchemes() {
        #expect(WebViewSignIn.isGoogleSignInHost("accounts.google.com"))
        #expect(WebViewSignIn.isGoogleSignInHost("messages.google.com"))
        #expect(!WebViewSignIn.isGoogleSignInHost("example.com"))

        let external = URL(string: "https://example.com/help")!
        #expect(!WebViewSignIn.staysInView(external, linkClick: true))
        #expect(WebViewSignIn.staysInView(external, linkClick: false))
        #expect(WebViewSignIn.opensInBrowser(external))

        let fileURL = URL(string: "file:///etc/passwd")!
        #expect(!WebViewSignIn.staysInView(fileURL, linkClick: false))
        #expect(!WebViewSignIn.opensInBrowser(fileURL))
    }

    @Test @MainActor func captureCookiesRequiresHandOffAndMinimumCookies() async throws {
        let data = FakeSignInWebData()
        let signIn = WebViewSignIn(data: data)

        await #expect(throws: SignInBrowserError.notPresented) {
            try await signIn.captureGoogleCookies()
        }

        try await signIn.start()
        #expect(signIn.presented)

        await #expect(throws: SignInBrowserError.notAuthenticated) {
            try await signIn.captureGoogleCookies()
        }

        data.stored = [
            HTTPCookie(properties: [
                .name: "SID",
                .value: "sid-val",
                .domain: ".google.com",
                .path: "/",
                .secure: true,
            ])!,
            HTTPCookie(properties: [
                .name: "__Secure-1PAPISID",
                .value: "papisid-val",
                .domain: ".google.com",
                .path: "/",
                .secure: true,
            ])!,
        ]
        signIn.markHandOffReached()

        let captured = try await signIn.captureGoogleCookies()
        #expect(captured.count == 2)
        await signIn.forget()
        #expect(data.cleared)
        #expect(!signIn.presented)
    }
}

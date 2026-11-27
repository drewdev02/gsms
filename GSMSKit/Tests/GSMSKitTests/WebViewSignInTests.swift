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
    @Test @MainActor func startURLTargetsAccountChooserAndWebConfigEndpoint() {
        let url = WebViewSignIn.startURL
        #expect(url.host() == "accounts.google.com")
        #expect(url.path() == "/AccountChooser")
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let continueValue = components?.queryItems?.first(where: { $0.name == "continue" })?.value
        #expect(continueValue == "https://messages.google.com/web/config")
    }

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

    @Test @MainActor func captureCookiesRequiresCommittedHandOffAndFiltersThirdPartyCookies() async throws {
        let data = FakeSignInWebData()
        let signIn = WebViewSignIn(data: data)

        await #expect(throws: SignInBrowserError.notPresented) {
            try await signIn.captureGoogleCookies(bypassHandOffCheck: false)
        }

        try await signIn.start()
        #expect(signIn.presented)

        data.stored = [
            HTTPCookie(properties: [
                .name: "SID", .value: "sid-val", .domain: ".google.com", .path: "/", .secure: true,
            ])!,
            HTTPCookie(properties: [
                .name: "__Secure-1PAPISID", .value: "papisid-val", .domain: ".google.com", .path: "/", .secure: true,
            ])!,
            HTTPCookie(properties: [
                .name: "SAML_IDP", .value: "idp-secret", .domain: ".okta.com", .path: "/", .secure: true,
            ])!,
        ]

        // Premature bypass check without full cookies should NOT mutate handingOff permanently.
        data.stored = Array(data.stored.dropFirst())
        await #expect(throws: SignInBrowserError.notAuthenticated) {
            try await signIn.captureGoogleCookies(bypassHandOffCheck: true)
        }
        #expect(!signIn.handingOff)

        // Restoring full cookies while still on accounts.google.com must stay blocked until commit or bypass.
        data.stored.insert(
            HTTPCookie(properties: [
                .name: "SID", .value: "sid-val", .domain: ".google.com", .path: "/", .secure: true,
            ])!,
            at: 0
        )
        signIn.handleCommittedHost("accounts.google.com")
        #expect(!signIn.handingOff)
        await #expect(throws: SignInBrowserError.notAuthenticated) {
            try await signIn.captureGoogleCookies(bypassHandOffCheck: false)
        }

        // Committing messages.google.com enables hand-off; committing accounts.google.com resets it.
        signIn.handleCommittedHost("messages.google.com")
        #expect(signIn.handingOff)
        signIn.handleCommittedHost("accounts.google.com")
        #expect(!signIn.handingOff)
        signIn.handleCommittedHost("messages.google.com")

        let captured = try await signIn.captureGoogleCookies(bypassHandOffCheck: false)
        #expect(captured.count == 2)
        #expect(!captured.contains { $0.domain.contains("okta.com") })

        await signIn.forget()
        #expect(data.cleared)
        #expect(!signIn.presented)
    }

    @Test @MainActor func silentRenewalReturnsCookiesWithoutPresentingWhenHandOffCommits() async throws {
        let data = FakeSignInWebData()
        data.stored = [
            HTTPCookie(properties: [
                .name: "SID", .value: "sid-val", .domain: ".google.com", .path: "/", .secure: true,
            ])!,
            HTTPCookie(properties: [
                .name: "__Secure-1PAPISID", .value: "pap-val", .domain: ".google.com", .path: "/", .secure: true,
            ])!,
        ]
        let signIn = WebViewSignIn(data: data)

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(25))
            signIn.handleCommittedHost("messages.google.com")
        }

        let renewed = try await signIn.renewGoogleCookies(
            timeout: .milliseconds(300),
            pollInterval: .milliseconds(10)
        )
        #expect(renewed.count == 2)
        #expect(!signIn.presented)
        #expect(signIn.webView == nil)
    }

    @Test @MainActor func silentRenewalTimesOutWhenInteractiveSignInRequired() async {
        let data = FakeSignInWebData()
        let signIn = WebViewSignIn(data: data)

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(15))
            signIn.handleCommittedHost("accounts.google.com")
        }

        await #expect(throws: SignInBrowserError.notAuthenticated) {
            try await signIn.renewGoogleCookies(
                timeout: .milliseconds(60),
                pollInterval: .milliseconds(10)
            )
        }
        #expect(!signIn.presented)
        #expect(signIn.webView == nil)
    }
}

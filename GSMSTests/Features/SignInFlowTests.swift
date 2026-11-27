import Foundation
import GSMSData
import GSMSDomain
import Testing
@testable import GSMS

@MainActor
private final class MockSignInBrowser: SignInBrowser {
    var presented = false
    var forgot = false
    var cookiesToReturn: [SessionCookie] = []
    var captureError: Error?

    func start() async throws {
        presented = true
    }

    func close() {
        presented = false
    }

    func captureGoogleCookies() async throws -> [SessionCookie] {
        if let captureError { throw captureError }
        return cookiesToReturn
    }

    func forget() async {
        forgot = true
        close()
    }
}

private actor MockPairingBackend: MessagesBackend {
    nonisolated let events: AsyncStream<ChatEvent>
    private let continuation: AsyncStream<ChatEvent>.Continuation
    var paired = false
    var capturedCookies: [SessionCookie] = []
    var emojiToReturn = "🦊"
    var qrToReturn = "https://messages.google.com/web/pair?stub"
    var unpaired = false

    init() {
        var cont: AsyncStream<ChatEvent>.Continuation!
        self.events = AsyncStream { cont = $0 }
        self.continuation = cont
    }

    var isPaired: Bool { paired }

    func connect() async throws {}
    func disconnect() async {}
    func reconnect() async throws {}
    func listConversations(count: Int) async throws -> [Conversation] { [] }

    func startGaiaPairing(cookies: [SessionCookie], deviceIndex: Int?) async throws -> String {
        capturedCookies = cookies
        return emojiToReturn
    }

    func finishGaiaPairing() async throws -> String {
        paired = true
        return "phone/1"
    }

    func cancelGaiaPairing() async throws {}

    func startQRPairing() async throws -> String {
        qrToReturn
    }

    func unpair() async throws {
        unpaired = true
        paired = false
    }
}

struct SignInFlowTests {
    @Test @MainActor func googleSignInStartsGaiaPairingAndFinishesWithEmoji() async throws {
        let browser = MockSignInBrowser()
        browser.cookiesToReturn = [
            SessionCookie(
                name: "SID",
                value: "s1",
                domain: ".google.com",
                path: "/",
                isSecure: true,
                expiresAt: nil
            ),
            SessionCookie(
                name: "__Secure-1PAPISID",
                value: "p1",
                domain: ".google.com",
                path: "/",
                isSecure: true,
                expiresAt: nil
            ),
        ]
        let backend = MockPairingBackend()
        var pairedPhone: String?
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { phoneID in
            pairedPhone = phoneID
        }

        await flow.startGoogleSignIn()
        #expect(flow.phase == .pairingEmoji(emoji: "🦊", deviceIndex: 0))
        #expect(!browser.presented)
        #expect(await backend.capturedCookies.count == 2)

        await flow.finishEmojiConfirmation()
        #expect(flow.phase == .connected(phoneID: "phone/1"))
        #expect(pairedPhone == "phone/1")
    }

    @Test @MainActor func cancelClosesBrowserAndResetsToIdle() async throws {
        let browser = MockSignInBrowser()
        browser.captureError = SignInBrowserError.notAuthenticated
        let backend = MockPairingBackend()
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        flow.beginGoogleSignInSession()
        try await Task.sleep(for: .milliseconds(25))
        #expect(browser.presented)
        #expect(flow.phase == .waitingForAuth)

        await flow.cancel()
        #expect(!browser.presented)
        #expect(flow.phase == .idle)
    }

    @Test @MainActor func manualConfirmSurfacesErrorWhenCookiesIncomplete() async {
        let browser = MockSignInBrowser()
        browser.captureError = SignInBrowserError.notAuthenticated
        let backend = MockPairingBackend()
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        await flow.confirmSignInNow()
        #expect(flow.errorMessage != nil)
    }

    @Test @MainActor func signOutUnpairsAndClearsBrowserData() async throws {
        let browser = MockSignInBrowser()
        let backend = MockPairingBackend()
        let flow = SignInFlow(browser: browser, backend: backend, pollInterval: .milliseconds(5)) { _ in }

        try await flow.signOut()
        #expect(browser.forgot)
        #expect(await backend.unpaired)
        #expect(flow.phase == .idle)
    }
}
